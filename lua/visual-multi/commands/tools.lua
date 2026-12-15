-- :VMSort, :VMQfix, :VMFilterRegions, :VMFilterLines, :VMRegionsToBuffer, :VMMassTranspose.
--
-- An Ex command typed in a session is replayed at every cursor: it runs at the primary
-- first, then at each extra cursor with v:cascading set. Typing `:` in extend mode ends
-- Visual mode, but every run still sees its own cursor's selection in the '< and '> marks.
-- So in extend mode each run adds its selection, and the command acts once the replays
-- are done (scheduled from the primary's run).

local api = vim.api
local util = require('visual-multi.util')
local session = require('visual-multi.session')
local regions = require('visual-multi.regions')

local M = {}

local scratch_ns = api.nvim_create_namespace('visual-multi.scratch')

local function line(buf, row)
  return api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ''
end

--- The selection of the cursor this run is at, from the '< and '> marks.
local function marked_selection(primary)
  local a, b = vim.fn.getpos("'<"), vim.fn.getpos("'>")
  local srow, scol, erow = a[2], a[3] - 1, b[2]
  local l = line(0, erow)
  local ecol
  if vim.fn.visualmode() == 'V' then
    scol, ecol = 0, #l
  elseif b[3] - 1 >= #l then
    ecol = #l + 1 -- the selection takes the newline
  else
    ecol = b[3] - 1 + regions.charlen(erow, b[3] - 1)
  end
  -- Leaving Visual mode for `:` puts the cursor at the start and the marks are ordered, so
  -- the direction comes from gv, which selects again with the head where it was.
  local head
  session.busy(api.nvim_get_current_buf(), function()
    vim.cmd('normal! gv')
    head = api.nvim_win_get_cursor(0)
    util.exit_visual()
  end)
  local backward = head[1] == srow and head[2] == scol and not (srow == erow and ecol - scol <= regions.charlen(srow, scol))
  return { srow = srow, scol = scol, erow = erow, ecol = ecol, backward = backward, primary = primary }
end

--- `:` in extend mode (session map): the command line without the '<,'> Vim inserts in
--- Visual mode, as in v1.
function M.command_line(opts)
  if opts and opts.expr then
    return ':<C-u>'
  end
  util.feed(':<C-u>')
end

local pending -- { buf, ranges } while an Ex command typed in extend mode is replayed

--- Calls fn(s, list, index, extend) with the session and its regions as they were before `:`
--- was typed. Returns at once while cascading. Without a session it warns, or with
--- `optional` calls fn(nil, {}, 1, false).
function M.with_regions(ev, fn, optional)
  local buf = api.nvim_get_current_buf()
  if util.cascading() then
    if pending and pending.buf == buf then
      table.insert(pending.ranges, marked_selection(false))
    end
    return
  end
  local s = session.get()
  if not s then
    if optional then
      return fn(nil, {}, 1, false)
    end
    return util.warn('no session in this buffer')
  end
  if util.visual_mode() then
    local list, index = regions.read()
    return fn(s, list, index, true)
  end
  if not s.ex_visual then
    local list, index = regions.read()
    return fn(s, list, index, false)
  end
  s.ex_visual = nil
  local p = { buf = buf, ranges = { marked_selection(true) } }
  pending = p
  -- Done once the replays are over. Keys already typed after the command (a mapping, a
  -- macro) run before that: the atom's CmdAtom too comes only after them.
  vim.schedule(function()
    if pending ~= p then
      return
    end
    pending = nil
    if session.get(buf) ~= s or api.nvim_get_current_buf() ~= buf then
      return
    end
    local list, seen = {}, {}
    for _, r in ipairs(p.ranges) do
      local k = util.key({ r.srow, r.scol })
      if not seen[k] then
        seen[k] = true
        r.text = regions.text_of(r)
        list[#list + 1] = r
      end
    end
    table.sort(list, function(x, y) return util.before({ x.srow, x.scol }, { y.srow, y.scol }) end)
    local index = 1
    for i, r in ipairs(list) do
      if r.primary then
        index = i
      end
    end
    fn(s, list, index, true)
  end)
end

--- :VMSort [expr]
local function sort(ev, s, list, index, extend)
  if not extend then
    return util.warn('VMSort needs extend mode')
  end
  local texts = vim.tbl_map(function(r) return r.text end, list)
  local ok, sorted = pcall(function()
    if ev.args ~= '' then
      return vim.fn.sort(texts, vim.fn.eval(ev.args))
    end
    return vim.fn.sort(texts)
  end)
  if not ok then
    return util.error(tostring(sorted))
  end
  require('visual-multi.commands.text').write_texts(list, index, sorted, true)
end

--- :VMQfix[!]: the lines with regions, or with ! every region's position and text.
--- Ends the session, like v1.
local function qfix(ev, s, list, index, extend)
  local buf = s.buf
  local items, seen = {}, {}
  for _, r in ipairs(list) do
    if ev.bang then
      local text = r.text ~= '' and r.text or line(buf, r.srow)
      items[#items + 1] = { bufnr = buf, lnum = r.srow, col = r.scol + 1, text = text, valid = 1 }
    elseif not seen[r.srow] then
      seen[r.srow] = true
      items[#items + 1] = { bufnr = buf, lnum = r.srow, col = 1, text = line(buf, r.srow), valid = 1 }
    end
  end
  session.stop(buf)
  vim.fn.setqflist(items)
  vim.cmd('copen')
  vim.cmd('cc')
end

--- :VMFilterRegions[!] [pattern]: keeps the regions matching (!: not matching).
--- Without a pattern it asks for one.
local function filter_regions(ev, s, list, index, extend)
  require('visual-multi.filters').filter_regions({
    pattern = ev.args ~= '' and ev.args or nil,
    type = ev.bang and 'nomatch' or 'match',
    list = list,
    index = index,
    extend = extend,
  })
end

--- :VMMassTranspose: every region gets the next distinct text (with two, they swap).
local function mass_transpose(ev, s, list, index, extend)
  if not extend or #list < 2 then
    return util.warn('VMMassTranspose needs two or more selections')
  end
  local distinct, pos = {}, {}
  for _, r in ipairs(list) do
    if not pos[r.text] then
      distinct[#distinct + 1] = r.text
      pos[r.text] = #distinct
    end
  end
  if #distinct < 2 then
    return util.warn('the regions have the same text')
  end
  local texts = vim.tbl_map(function(r) return distinct[pos[r.text] % #distinct + 1] end, list)
  require('visual-multi.commands.text').write_texts(list, index, texts, true)
end

-- Scratch buffers ----------------------------------------------------------------------------

--- Opens a scratch buffer below with `lines`; `write(lines)` runs on :write and returns
--- true when it wrote the edits back (the scratch window then closes), or a function to
--- call once back in the original window.
local function scratch(name, lines, write)
  local origin = api.nvim_get_current_win()
  vim.cmd('botright new')
  local buf = api.nvim_get_current_buf()
  vim.bo[buf].buftype = 'acwrite'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  pcall(api.nvim_buf_set_name, buf, ('visual-multi://%s/%d'):format(name, buf))
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modified = false
  vim.wo.statusline = '%#WarningMsg#' .. name .. ' (:w writes back)'
  api.nvim_create_autocmd('BufWriteCmd', {
    buffer = buf,
    callback = function()
      local ok, done = pcall(write, api.nvim_buf_get_lines(buf, 0, -1, false))
      if not ok then
        return util.error(tostring(done))
      end
      if not done then
        return
      end
      vim.bo[buf].modified = false
      vim.schedule(function()
        if api.nvim_win_is_valid(origin) then
          api.nvim_set_current_win(origin)
        end
        for _, w in ipairs(vim.fn.win_findbuf(buf)) do
          pcall(api.nvim_win_close, w, true)
        end
        if type(done) == 'function' then
          done()
        end
      end)
    end,
  })
end

--- Marks each range in buf with an extmark from its start to its end, so the ranges
--- follow edits made in buf while the scratch buffer is open.
local function mark(buf, ranges)
  return vim.tbl_map(function(r)
    return api.nvim_buf_set_extmark(buf, scratch_ns, r.srow - 1, r.scol, {
      end_row = r.erow - 1,
      end_col = r.ecol,
      right_gravity = false,
      end_right_gravity = true,
    })
  end, ranges)
end

local function marked(buf, id)
  local m = api.nvim_buf_get_extmark_by_id(buf, scratch_ns, id, { details = true })
  if not m[1] then
    return nil
  end
  return { srow = m[1] + 1, scol = m[2], erow = m[3].end_row + 1, ecol = m[3].end_col }
end

--- :VMFilterLines: the lines with regions in a scratch buffer; :write puts them back.
local function filter_lines(ev, s, list, index, extend)
  local buf = s.buf
  local rows, seen = {}, {}
  for _, r in ipairs(list) do
    if not seen[r.srow] then
      seen[r.srow] = true
      rows[#rows + 1] = { srow = r.srow, scol = 0, erow = r.srow, ecol = #line(buf, r.srow) }
    end
  end
  local lines = vim.tbl_map(function(r) return line(buf, r.srow) end, rows)
  local ids = mark(buf, rows)
  session.stop(buf)
  scratch('VM Filtered Lines', lines, function(new)
    if not api.nvim_buf_is_valid(buf) then
      return util.warn('the original buffer is gone')
    end
    if #new ~= #ids then
      return util.warn(("the number of lines changed (%d, was %d): not written"):format(#new, #ids))
    end
    for i = #ids, 1, -1 do
      local r = marked(buf, ids[i])
      if r then
        api.nvim_buf_set_lines(buf, r.srow - 1, r.srow, false, { new[i] })
      end
    end
    api.nvim_buf_clear_namespace(buf, scratch_ns, 0, -1)
    return true
  end)
end

--- :VMRegionsToBuffer: the text of every selection on a line of a scratch buffer; :write
--- puts them back and selects them again.
local function regions_to_buffer(ev, s, list, index, extend)
  if not extend then
    return util.warn('VMRegionsToBuffer needs extend mode')
  end
  for _, r in ipairs(list) do
    if r.text:find('\n') then
      return util.warn('VMRegionsToBuffer needs selections within one line')
    end
  end
  local buf = s.buf
  local lines = vim.tbl_map(function(r) return r.text end, list)
  local ids = mark(buf, list)
  session.stop(buf)
  scratch('VM Filtered Regions', lines, function(new)
    if not api.nvim_buf_is_valid(buf) then
      return util.warn('the original buffer is gone')
    end
    if #new ~= #ids then
      return util.warn(("the number of lines changed (%d, was %d): not written"):format(#new, #ids))
    end
    for i = #ids, 1, -1 do
      local r = marked(buf, ids[i])
      if r then
        api.nvim_buf_set_text(buf, r.srow - 1, r.scol, r.erow - 1, r.ecol, { new[i] })
      end
    end
    return function()
      local ranges = {}
      for _, id in ipairs(ids) do
        local r = marked(buf, id)
        if r and not (r.srow == r.erow and r.scol == r.ecol) then
          ranges[#ranges + 1] = r
        end
      end
      api.nvim_buf_clear_namespace(buf, scratch_ns, 0, -1)
      if api.nvim_get_current_buf() == buf and #ranges > 0 and require('visual-multi.search').ensure() then
        regions.select(ranges, #ranges)
      end
    end
  end)
end

for name, fn in pairs({
  sort = sort,
  qfix = qfix,
  filter_regions = filter_regions,
  mass_transpose = mass_transpose,
  filter_lines = filter_lines,
  regions_to_buffer = regions_to_buffer,
}) do
  M[name] = function(ev)
    M.with_regions(ev, function(s, list, index, extend)
      fn(ev, s, list, index, extend)
    end)
  end
end

return M
