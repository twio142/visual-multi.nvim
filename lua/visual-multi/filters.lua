-- Searching inside an area, region filters, Goto Regex, the operators, Reselect Last, :VMSearch.

local api = vim.api
local util = require('visual-multi.util')
local regions = require('visual-multi.regions')
local session = require('visual-multi.session')
local search = require('visual-multi.search')

local M = {}

local function line(row)
  return api.nvim_buf_get_lines(0, row - 1, row, false)[1] or ''
end

--- The Visual area of the primary: { mode, srow, scol, erow, ecol (exclusive) },
--- with display columns { svcol, evcol } (inclusive) for blockwise.
local function visual_area()
  local mode = util.visual_mode()
  local v, c = vim.fn.getpos('v'), vim.fn.getpos('.')
  local a, b = { v[2], v[3] - 1 }, { c[2], c[3] - 1 }
  if util.before(b, a) then
    a, b = b, a
  end
  local area = { mode = mode, srow = a[1], scol = a[2], erow = b[1], ecol = b[2] + regions.charlen(b[1], b[2]) }
  if mode == 'V' then
    area.scol, area.ecol = 0, #line(b[1])
  elseif mode == '\22' then
    local vs = vim.fn.virtcol({ v[2], v[3] })
    local cs = vim.fn.virtcol({ c[2], c[3] })
    area.svcol, area.evcol = math.min(vs, cs), math.max(vs, cs)
  end
  return area
end

--- Is match m (srow, scol, erow, ecol) inside area?
local function inside(area, m)
  if m.srow < area.srow or m.erow > area.erow then
    return false
  end
  if area.mode == '\22' then
    local s = vim.fn.virtcol({ m.srow, m.scol + 1 })
    local e = vim.fn.virtcol({ m.erow, math.max(m.ecol, 1) })
    return s >= area.svcol and e <= area.evcol
  end
  if m.srow == area.srow and m.scol < area.scol then
    return false
  end
  if m.erow == area.erow and m.ecol > area.ecol then
    return false
  end
  return true
end

--- Matches of `pat` (with the case setting of s) inside area.
local function matches_in(s, pat, area)
  local tmp = { patterns = { pat }, case = s and s.case or 'smart' }
  return vim.tbl_filter(function(m) return inside(area, m) end, search.matches(tmp, area.srow, area.erow))
end

--- Starts a session (if needed), adds `pat` and selects its matches inside `area`.
local function select_in(area, pat)
  local existed = session.get() ~= nil
  local s = session.get() or search.ensure()
  if not s then
    return
  end
  local found = matches_in(s, pat, area)
  if #found == 0 then
    util.exit_visual()
    if not existed then
      session.stop(s.buf)
    end
    return
  end
  search.add_pattern(s, pat)
  for _, m in ipairs(found) do
    search.record(m)
  end
  regions.select(found, #found)
end

--- \\/ in Visual mode: select every match of a pattern inside the selection.
function M.visual_regex(opts)
  if util.cascading() then
    return
  end
  local area = visual_area()
  search.ask_pattern(opts, 'Pattern: ', function(pat)
    select_in(area, pat)
    return true
  end)
end

--- \\f in Visual mode: select every match of @/ inside the selection.
function M.visual_find()
  if util.cascading() then
    return
  end
  local pat = vim.fn.getreg('/')
  if pat == '' then
    return util.warn('no search pattern')
  end
  select_in(visual_area(), pat)
end

--- Start byte of the character that ends at exclusive end `ecol` on `text`.
local function last_start(text, ecol)
  if ecol <= 0 then
    return 0
  end
  return ecol - 1 + vim.str_utf_start(text, ecol)
end

--- / in a session (v1's Slash Search, on g/): reads a pattern (opts.pattern); every cursor moves (every selection
--- extends) to the next match on its own line. Regions on lines without one stay where they
--- are. Sets the search register and history like /.
function M.slash_search(opts)
  if util.cascading() or not session.get() then
    return
  end
  search.ask_pattern(opts, '/', function(pat, state)
    vim.fn.setreg('/', pat)
    vim.fn.histadd('/', pat)
    local out = {}
    for _, r in ipairs(state.list) do
      local head, anchor
      if state.extend then
        local last = { r.erow, last_start(line(r.erow), r.ecol) }
        if r.backward then
          head, anchor = { r.srow, r.scol }, last
        else
          head, anchor = last, { r.srow, r.scol }
        end
      else
        head = { r.srow, r.scol }
      end
      local m = vim.fn.matchstrpos(line(head[1]), pat, head[2] + regions.charlen(head[1], head[2]))
      if m[2] < 0 then
        out[#out + 1] = r
      elseif not state.extend then
        out[#out + 1] = { srow = head[1], scol = m[2], erow = head[1], ecol = m[2] }
      else
        local new = { head[1], m[2] }
        local a, b = anchor, new
        local backward = util.before(new, anchor)
        if backward then
          a, b = new, anchor
        end
        out[#out + 1] = { srow = a[1], scol = a[2], erow = b[1], ecol = b[2] + regions.charlen(b[1], b[2]), backward = backward }
      end
    end
    regions.apply(out, state.index, false, state.extend)
    return true
  end)
end

--- Reads [count] characters; nil when cancelled.
local function read_chars(n)
  local out = ''
  for _ = 1, n do
    local ch = vim.fn.getcharstr()
    if ch == '\27' then
      return nil
    end
    out = out .. ch
  end
  return out
end

--- \\G: move each region to the next match of the typed characters on its line, and
--- remove the regions without one (remove = false keeps them; only used from Lua).
function M.goto_regex(remove, opts)
  if util.cascading() or not session.get() then
    return
  end
  local chars = opts and opts.pattern or read_chars(util.count(opts))
  if not chars then
    return
  end
  local list, index = regions.read()
  local extend = util.visual_mode() ~= nil
  local out, primary = {}, 1
  for i, r in ipairs(list) do
    local text = line(r.srow)
    local col = r.scol + 1
    local s = text:find(chars, col + 1, true)
    if s then
      local m = { srow = r.srow, scol = s - 1, erow = r.srow, ecol = s - 1 + #chars }
      if not extend then
        m.erow, m.ecol = m.srow, m.scol
      end
      out[#out + 1] = m
    elseif not remove then
      out[#out + 1] = r
    end
    if i == index then
      primary = #out
    end
  end
  table.sort(out, function(a, b) return util.before({ a.srow, a.scol }, { b.srow, b.scol }) end)
  regions.apply(out, math.max(primary, 1), true)
end

--- f / F / t / T in a session: every cursor moves (every selection extends) to the
--- [count]th `char` on its own line. Lines without a match keep their region, also
--- when the primary's line has none (native f would then move no cursor at all).
--- @param kind 'f'|'F'|'t'|'T'
function M.find_char(kind, opts)
  if util.cascading() or not session.get() then
    return
  end
  local ch = opts and opts.char or vim.fn.getcharstr()
  if ch == '\27' or ch == '' then
    return
  end
  local forward = kind == 'f' or kind == 't'
  local till = kind == 't' or kind == 'T'
  vim.fn.setcharsearch({ char = ch, forward = forward and 1 or 0, ['until'] = till and 1 or 0 })
  local count = util.count(opts)
  local list, index = regions.read()
  local extend = util.visual_mode() ~= nil
  local out = {}
  for _, r in ipairs(list) do
    local text = line(r.srow)
    local head, anchor
    if extend then
      local last = { r.erow, last_start(line(r.erow), r.ecol) }
      if r.backward then
        head, anchor = { r.srow, r.scol }, last
      else
        head, anchor = last, { r.srow, r.scol }
      end
      text = line(head[1])
    else
      head = { r.srow, r.scol }
    end
    -- Byte columns of every occurrence of ch on the head's line.
    local cols, from = {}, 1
    while true do
      local s = text:find(ch, from, true)
      if not s then
        break
      end
      cols[#cols + 1] = s - 1
      from = s + 1
    end
    local target
    if forward then
      local n = 0
      for _, col in ipairs(cols) do
        if col > head[2] + (till and #ch or 0) then
          n = n + 1
          if n == count then
            target = till and last_start(text, col) or col
            break
          end
        end
      end
    else
      local n = 0
      for i = #cols, 1, -1 do
        local col = cols[i]
        if col + (till and #ch or 0) < head[2] then
          n = n + 1
          if n == count then
            target = till and (col + #ch) or col
            break
          end
        end
      end
    end
    if not target then
      out[#out + 1] = r
    elseif not extend then
      out[#out + 1] = { srow = head[1], scol = target, erow = head[1], ecol = target }
    else
      local new = { head[1], target }
      local a, b = anchor, new
      local backward = util.before(new, anchor)
      if backward then
        a, b = new, anchor
      end
      out[#out + 1] = { srow = a[1], scol = a[2], erow = b[1], ecol = b[2] + regions.charlen(b[1], b[2]), backward = backward }
    end
  end
  regions.apply(out, index)
end

--- \\f in a session: keep the regions whose text matches a pattern. opts.type: 'match'
--- (default), 'nomatch', or 'expr' (a Vim expression with %t, %n, %i, %N, true to keep).
--- opts.list, opts.index and opts.extend give the regions instead of reading them (an Ex
--- command runs after typing `:` ended Visual mode).
function M.filter_regions(opts)
  if util.cascading() or not session.get() then
    return
  end
  opts = opts or {}
  local kind = opts.type or (opts.invert and 'nomatch') or 'match'
  local list, index = opts.list, opts.index
  if not list then
    list, index = regions.read()
  end
  local extend = opts.extend
  if extend == nil then
    extend = util.visual_mode() ~= nil
  end
  local prompt = kind == 'expr' and 'Keep regions where: ' or 'Filter regions: '
  search.ask_pattern(opts, prompt, function(pat)
    local keep, primary = {}, nil
    for i, r in ipairs(list) do
      local text = extend and r.text or line(r.srow)
      local hit
      if kind == 'expr' then
        local ok, v = pcall(vim.fn.eval, require('visual-multi.commands.text').expand(pat, text, i - 1, #list))
        hit = ok and v ~= 0 and v ~= false and v ~= ''
      else
        hit = (vim.fn.match(text, pat) >= 0) == (kind == 'match')
      end
      if hit then
        keep[#keep + 1] = r
        if i == index then
          primary = #keep
        end
      end
    end
    regions.apply(keep, primary or #keep, true, extend)
    return true
  end)
end

--- \\L
function M.one_per_line()
  if util.cascading() or not session.get() then
    return
  end
  local list, index = regions.read()
  local keep, seen, primary = {}, {}, 1
  for i, r in ipairs(list) do
    if not seen[r.srow] then
      seen[r.srow] = #keep + 1
      keep[#keep + 1] = r
    end
    if i == index then
      primary = seen[r.srow]
    end
  end
  regions.apply(keep, primary, true)
end

--- \\R: removes every n-th region ([count], default 2).
function M.remove_every_n_regions(opts)
  if util.cascading() or not session.get() then
    return
  end
  local n = (opts and opts.count) or (vim.v.count > 0 and vim.v.count or 2)
  local list = regions.read()
  local keep = {}
  for i, r in ipairs(list) do
    if n < 2 or i % n ~= 0 then
      keep[#keep + 1] = r
    end
  end
  regions.apply(keep, #keep, true)
end

--- \\m: merges overlapping regions.
function M.merge_regions()
  if util.cascading() or not session.get() then
    return
  end
  local list, index = regions.read()
  local out, primary = {}, 1
  for i, r in ipairs(list) do
    local last = out[#out]
    if last and util.before({ r.srow, r.scol }, { last.erow, last.ecol }) then
      if util.before({ last.erow, last.ecol }, { r.erow, r.ecol }) then
        last.erow, last.ecol = r.erow, r.ecol
      end
    else
      out[#out + 1] = { srow = r.srow, scol = r.scol, erow = r.erow, ecol = r.ecol, backward = r.backward }
    end
    if i == index then
      primary = #out
    end
  end
  regions.apply(out, primary, true)
end

--- s{textobj}: reshapes every region to the text object (native, at every cursor).
function M.select_operator(opts)
  if util.cascading() or not session.get() then
    return
  end
  local obj = opts and opts.textobj or regions.read_motion()
  if not obj then
    return
  end
  util.feed(util.visual_mode() and obj or ('v' .. obj))
end

--- The area of text object `obj` at the primary, leaving Visual mode.
local function object_area(obj)
  local list, index = regions.read()
  local r = list[index]
  util.exit_visual()
  api.nvim_win_set_cursor(0, { r.srow, r.scol })
  local ok = pcall(function()
    -- Without mappings: VM's own session keymaps would run otherwise.
    vim.cmd('normal! v' .. vim.keycode(obj))
  end)
  local area = ok and util.visual_mode() and visual_area() or nil
  util.exit_visual()
  return area, list, index
end

--- m{textobj}: selects every pattern match inside the text object at the primary.
function M.find_operator(opts)
  if util.cascading() then
    return
  end
  local s = session.get()
  if not s then
    return
  end
  local obj = opts and opts.textobj or regions.read_motion()
  if not obj then
    return
  end
  local list0, index0 = regions.read()
  if #s.patterns == 0 and list0[index0].text ~= '' then
    search.add_pattern(s, util.literal(list0[index0].text))
  end
  local area, list = object_area(obj)
  if not area or #s.patterns == 0 then
    return regions.select(regions.ranges(list0), index0)
  end
  local taken = search.starts(list)
  for _, m in ipairs(vim.tbl_filter(function(m) return inside(area, m) end, search.matches(s, area.srow, area.erow))) do
    if not taken[util.key({ m.srow, m.scol })] then
      list[#list + 1] = m
      search.record(m)
    end
  end
  table.sort(list, function(a, b) return util.before({ a.srow, a.scol }, { b.srow, b.scol }) end)
  regions.select(regions.ranges(list), #list)
end

--- \\gS: the last session's regions (outside a session), or the regions before the last
--- switch out of extend mode (in a cursor-mode session).
function M.reselect_last()
  if util.cascading() then
    return
  end
  local s = session.get()
  local ranges
  if s then
    if util.visual_mode() or not s.last_extend then
      return
    end
    ranges = s.last_extend
  else
    ranges = {}
    for _, m in ipairs(api.nvim_buf_get_extmarks(0, util.ns.last, 0, -1, { details = true })) do
      ranges[#ranges + 1] = { srow = m[2] + 1, scol = m[3], erow = m[4].end_row + 1, ecol = m[4].end_col }
    end
    if #ranges == 0 then
      return
    end
    s = search.ensure()
    if not s then
      return
    end
    local info = session.last[s.buf] or { extend = true, primary = #ranges }
    local primary = math.min(info.primary or #ranges, #ranges)
    if not info.extend then
      -- The last session ended in cursor mode: cursors come back as cursors.
      return regions.set_cursors(vim.tbl_map(function(r) return { r.srow, r.scol } end, ranges), primary)
    end
    return regions.select(ranges, primary)
  end
  regions.select(ranges, #ranges)
end

--- :[range]VMSearch[!] [pattern]
function M.vm_search(ev)
  require('visual-multi.commands.tools').with_regions(ev, function(s, list)
    M.vm_search_in(ev, s, list)
  end, true)
end

--- :VMSearch with the regions before `:` was typed (`s` nil without a session).
function M.vm_search_in(ev, s, list)
  local pat = ev.args ~= '' and ev.args or vim.fn.getreg('/')
  if pat == '' then
    return util.warn('no search pattern')
  end
  s = s or search.ensure()
  if not s then
    return
  end
  search.add_pattern(s, pat)
  local tmp = { patterns = { pat }, case = s.case }
  local found
  if ev.bang then
    local cur = api.nvim_win_get_cursor(0)
    local m = search.next_match(search.matches(tmp), cur, 1, search.starts(list))
    found = { m }
  else
    found = search.matches(tmp, ev.line1, ev.line2)
  end
  local taken = search.starts(list)
  local primary
  for _, m in ipairs(found) do
    if not taken[util.key({ m.srow, m.scol })] then
      list[#list + 1] = m
      search.record(m)
      primary = m
    end
  end
  if #list == 0 then
    return session.stop(s.buf)
  end
  table.sort(list, function(a, b) return util.before({ a.srow, a.scol }, { b.srow, b.scol }) end)
  local index = #list
  for i, r in ipairs(list) do
    if primary and util.same({ r.srow, r.scol }, { primary.srow, primary.scol }) then
      index = i
    end
  end
  regions.select(regions.ranges(list), index)
end

return M
