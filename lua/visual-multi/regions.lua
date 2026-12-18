-- Reading regions in either mode, and creating cursors or selections at every cursor.
--
-- A region is { srow, scol, erow, ecol, text = string, backward = bool, primary = bool }:
-- rows 1-based, columns 0-based bytes, end exclusive. In cursor mode the end equals the start.

local api = vim.api
local util = require('visual-multi.util')
local ns = util.ns

local M = {}

local function line(row)
  return api.nvim_buf_get_lines(0, row - 1, row, false)[1] or ''
end

--- Byte length of the character starting at `col` (0-based) in `row`, at least 1.
local function charlen(row, col)
  local l = line(row)
  if col >= #l then
    return 1
  end
  local s = l:sub(col + 1)
  local len = #vim.fn.strcharpart(s, 0, 1)
  return math.max(len, 1)
end
M.charlen = charlen

--- Start byte of the last character before exclusive end `col` in `row`.
local function last_char(row, col)
  local l = line(row)
  if col <= 0 then
    return 0
  end
  if col > #l then
    return math.max(#l - 1, 0)
  end
  return col - 1 + vim.str_utf_start(l, col)
end
M.last_char = last_char

local function text_of(r)
  local l = line(r.erow)
  local ecol = math.min(r.ecol, #l)
  local ok, lines = pcall(api.nvim_buf_get_text, 0, r.srow - 1, r.scol, r.erow - 1, ecol, {})
  local text = ok and table.concat(lines, '\n') or ''
  if r.ecol > #l and r.erow < api.nvim_buf_line_count(0) then
    text = text .. '\n'
  end
  return text
end
M.text_of = text_of

local function sort(list)
  table.sort(list, function(a, b)
    return util.before({ a.srow, a.scol }, { b.srow, b.scol })
  end)
  return list
end

--- Extra cursor positions (extmarks in nvim.multicursor), as { row, col, id }.
function M.extra_positions()
  local out = {}
  for _, m in ipairs(api.nvim_buf_get_extmarks(0, ns.cursors, 0, -1, {})) do
    out[#out + 1] = { m[2] + 1, m[3], m[1] }
  end
  return out
end

--- The primary's own Visual region.
local function primary_visual(vmode)
  local v, c = vim.fn.getpos('v'), vim.fn.getpos('.')
  local a, b = { v[2], v[3] - 1 }, { c[2], c[3] - 1 }
  local backward = util.before(b, a)
  if backward then
    a, b = b, a
  end
  local r
  if vmode == 'V' then
    r = { srow = a[1], scol = 0, erow = b[1], ecol = #line(b[1]) }
  else
    r = { srow = a[1], scol = a[2], erow = b[1], ecol = b[2] + charlen(b[1], b[2]) }
    if vmode == '\22' then
      -- Blockwise: report the primary's block as one region (columns of the block).
      local sv, ev = math.min(v[3], c[3]) - 1, math.max(v[3], c[3]) - 1
      r.scol, r.ecol = sv, ev + charlen(b[1], ev)
    end
  end
  r.backward = backward
  r.primary = true
  r.head = { c[2], c[3] - 1 }
  return r
end

--- Reads every region in buffer order.
--- @return table[] regions, integer index of the primary (1-based)
function M.read()
  local vmode = util.visual_mode()
  local list = {}
  local cur = api.nvim_win_get_cursor(0)
  if not vmode then
    local seen = { [util.key(cur)] = true }
    list[1] = { srow = cur[1], scol = cur[2], erow = cur[1], ecol = cur[2], primary = true }
    for _, p in ipairs(M.extra_positions()) do
      if not seen[util.key(p)] then
        seen[util.key(p)] = true
        list[#list + 1] = { srow = p[1], scol = p[2], erow = p[1], ecol = p[2] }
      end
    end
    for _, r in ipairs(list) do
      r.text = ''
      r.backward = false
    end
  else
    local prim = primary_visual(vmode)
    list[1] = prim
    local ranges = {}
    for _, m in ipairs(api.nvim_buf_get_extmarks(0, ns.visual, 0, -1, { details = true })) do
      local d = m[4]
      ranges[#ranges + 1] = { srow = m[2] + 1, scol = m[3], erow = (d.end_row or m[2]) + 1, ecol = d.end_col or m[3] }
    end
    sort(ranges)
    local heads = {}
    for _, m in ipairs(api.nvim_buf_get_extmarks(0, ns.heads, 0, -1, {})) do
      heads[#heads + 1] = { m[2] + 1, m[3] }
    end
    table.sort(heads, util.before)
    local primary_key = util.key({ prim.srow, prim.scol })
    for i, r in ipairs(ranges) do
      local h = heads[i]
      r.backward = h ~= nil and util.same(h, { r.srow, r.scol }) and not (r.erow == r.srow and r.ecol - r.scol <= charlen(r.srow, r.scol))
      r.head = h or { r.erow, last_char(r.erow, r.ecol) }
      -- A range identical to the primary's (a cursor at the primary) is the primary.
      if util.key({ r.srow, r.scol }) ~= primary_key then
        list[#list + 1] = r
      end
    end
    for _, r in ipairs(list) do
      r.text = text_of(r)
    end
  end
  sort(list)
  local index = 1
  for i, r in ipairs(list) do
    if r.primary then
      index = i
    end
  end
  return list, index
end

--- Number of regions.
function M.count()
  local list = M.read()
  return #list
end

--- Replaces all cursors: extra cursors at `positions` except the primary one. Leaves Visual mode.
--- @param positions table[] { row, col } in any order
--- @param primary integer index into positions
function M.set_cursors(positions, primary)
  require('visual-multi.log').trace('regions', ('set_cursors %s primary=%d'):format(vim.inspect(positions, { newline = '', indent = '' }), primary))
  util.exit_visual()
  local buf = api.nvim_get_current_buf()
  local session = require('visual-multi.session')
  session.busy(buf, function()
    api.nvim_buf_clear_namespace(0, ns.cursors, 0, -1)
    for i, p in ipairs(positions) do
      if i ~= primary then
        api.nvim_buf_set_extmark(0, ns.cursors, p[1] - 1, p[2], {})
      end
    end
    api.nvim_win_set_cursor(0, { positions[primary][1], positions[primary][2] })
  end)
  session.after_change(buf)
end

-- Per-cursor selection targets: an extmark from the start to the exclusive end of each
-- selection, so they follow edits. Native multicursor does not end the atom of the fed
-- select key, so it is replayed at every cursor with the next command, after the primary
-- ran that command (e.g. `c`, which shifts the text of the cursors after it).
local targets_ns = api.nvim_create_namespace('visual-multi.targets')
local backward_targets = {} -- [extmark id] = true

--- The target starting at the cursor, as { srow, scol, erow, ecol (inclusive), backward }.
local function target_here(cur)
  local marks = api.nvim_buf_get_extmarks(0, targets_ns, { cur[1] - 1, cur[2] }, { cur[1] - 1, cur[2] }, { details = true })
  local m = marks[1]
  if not m then
    return nil
  end
  local erow, ecol = m[4].end_row + 1, m[4].end_col
  if ecol <= 0 and erow > m[2] + 1 then
    erow = erow - 1
    ecol = math.max(#line(erow), 1)
  end
  local t = { srow = m[2] + 1, scol = m[3], erow = erow, ecol = last_char(erow, math.max(ecol, (erow == m[2] + 1 and m[3] or 0) + 1)), backward = backward_targets[m[1]] }
  if t.erow == t.srow and t.ecol < t.scol then
    t.ecol = t.scol
  end
  return t
end

local function select_here()
  local cur = api.nvim_win_get_cursor(0)
  local t = target_here(cur)
  local log = require('visual-multi.log')
  if not t then
    log.log('select', 'no target at %d:%d, cursor left as is', cur[1], cur[2])
    return
  end
  log.log('select', 'at %d:%d select to %d:%d%s', cur[1], cur[2], t.erow, t.ecol, t.backward and ' backward' or '')
  vim.cmd('normal! v')
  api.nvim_win_set_cursor(0, { t.erow, t.ecol })
  if t.backward then
    vim.cmd('normal! o')
  end
  if not util.cascading() then
    vim.schedule(function()
      require('visual-multi.session').after_change(api.nvim_get_current_buf())
    end)
  end
end

local plug = '<Plug>(visual-multi-select)'
local plug_installed = false

--- Replaces all regions with selections. Each range is { srow, scol, erow, ecol } (end exclusive),
--- optionally with backward = true. The primary ends on ranges[primary].
--- With a single range it completes immediately; otherwise it completes after pending keys run.
--- @param ranges table[]
--- @param primary integer
function M.select(ranges, primary)
  if not plug_installed then
    vim.keymap.set('n', plug, select_here, { desc = 'visual-multi: select at each cursor' })
    plug_installed = true
  end
  util.exit_visual()
  local buf = api.nvim_get_current_buf()
  local session = require('visual-multi.session')
  api.nvim_buf_clear_namespace(0, targets_ns, 0, -1)
  backward_targets = {}
  local seen = {}
  local list = {}
  local nlines = api.nvim_buf_line_count(0)
  for i, r in ipairs(ranges) do
    local k = util.key({ r.srow, r.scol })
    if not seen[k] then
      seen[k] = true
      -- Exclusive end inside the buffer: past the line's end means the start of the next line.
      local erow, ecol = r.erow, math.max(r.ecol, r.erow == r.srow and r.scol + 1 or 0)
      if ecol > #line(erow) then
        if erow < nlines then
          erow, ecol = erow + 1, 0
        else
          ecol = #line(erow)
        end
      end
      local id = api.nvim_buf_set_extmark(0, targets_ns, r.srow - 1, r.scol, { end_row = erow - 1, end_col = ecol, end_right_gravity = false })
      backward_targets[id] = r.backward or nil
      local t = target_here({ r.srow, r.scol })
      list[#list + 1] = { t, i == primary }
    end
  end
  session.busy(buf, function()
    api.nvim_buf_clear_namespace(0, ns.cursors, 0, -1)
    local prim
    for _, e in ipairs(list) do
      if e[2] then
        prim = e[1]
      else
        api.nvim_buf_set_extmark(0, ns.cursors, e[1].srow - 1, e[1].scol, {})
      end
    end
    prim = prim or list[1][1]
    api.nvim_win_set_cursor(0, { prim.srow, prim.scol })
  end)
  -- A single selection has no extra cursors; that must not read as "cursors gone".
  local s = session.get(buf)
  if s then
    s.had_cursors = #list > 1
  end
  require('visual-multi.log').trace('regions', ('select %d range(s), primary=%d: %s'):format(#list, primary, vim.inspect(vim.tbl_map(function(e) return { e[1].srow, e[1].scol, e[1].erow, e[1].ecol } end, list), { newline = '', indent = '' })))
  if #list == 1 then
    select_here()
  else
    -- The selection is made at every cursor after this returns: until then the regions
    -- are cursors in Normal mode, which must not be drawn.
    require('visual-multi.highlight').hold_redraw()
    util.feed(plug, true)
  end
end

--- Regions as plain ranges, for passing back to select().
function M.ranges(list)
  return vim.tbl_map(function(r)
    return { srow = r.srow, scol = r.scol, erow = r.erow, ecol = r.ecol, backward = r.backward }
  end, list)
end

--- Replaces the regions with `list` in the current mode (selections in extend mode,
--- cursors at the starts in cursor mode). An empty list ends the session.
--- @param list table[] regions or ranges, in buffer order
--- @param primary integer
--- @param command? boolean the list is the result of a command: reselect_first applies
--- @param extend? boolean selections (true) or cursors (false); default: the current mode
function M.apply(list, primary, command, extend)
  local session = require('visual-multi.session')
  if #list == 0 then
    return session.stop()
  end
  if command and require('visual-multi.config').options.reselect_first then
    primary = 1
  end
  primary = math.max(1, math.min(primary, #list))
  if extend == nil then
    extend = util.visual_mode() ~= nil
  end
  if extend then
    M.select(M.ranges(list), primary)
  else
    M.set_cursors(vim.tbl_map(function(r) return { r.srow, r.scol } end, list), primary)
  end
end

--- Reads a text object or motion typed by the user: [count] then one key, or two keys
--- for i/a objects and for motions that take a character. nil when cancelled with <Esc>.
function M.read_motion()
  local keys = ''
  while true do
    local ch = vim.fn.getcharstr()
    if ch == '\27' then
      return nil
    end
    keys = keys .. ch
    if not ch:match('^%d$') or (ch == '0' and not keys:match('%d.$')) then
      if ch:match('^[iafFtTgz%[%]\'`]$') then
        local ch2 = vim.fn.getcharstr()
        if ch2 == '\27' then
          return nil
        end
        keys = keys .. ch2
      end
      return keys
    end
  end
end

return M
