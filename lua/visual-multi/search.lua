-- Patterns, case setting, whole word, and the find / skip / remove / goto actions.

local api = vim.api
local util = require('visual-multi.util')
local regions = require('visual-multi.regions')
local session = require('visual-multi.session')

local M = {}

--- Adds a pattern to the session (newest first), unless it is already the newest.
function M.add_pattern(s, pat)
  for i, p in ipairs(s.patterns) do
    if p == pat then
      table.remove(s.patterns, i)
      break
    end
  end
  table.insert(s.patterns, 1, pat)
end

local function has_upper(pat)
  local plain = pat:gsub('\\.', '')
  return plain:find('%u') ~= nil
end

--- The joined session patterns with the case flag applied, or nil.
function M.pattern(s)
  if #s.patterns == 0 then
    return nil
  end
  local pat
  if #s.patterns == 1 then
    pat = s.patterns[1]
  else
    pat = table.concat(vim.tbl_map(function(p) return '\\%(' .. p .. '\\)' end, s.patterns), '\\|')
  end
  local flag
  if s.case == 'sensitive' then
    flag = '\\C'
  elseif s.case == 'ignore' then
    flag = '\\c'
  else
    flag = has_upper(pat) and '\\C' or '\\c'
  end
  return flag .. pat
end

--- Matches of the session patterns as ranges { srow, scol, erow, ecol }, in buffer order.
--- @param first? integer first line (default 1)
--- @param last? integer last line (default: last line)
function M.matches(s, first, last)
  local pat = M.pattern(s)
  if not pat then
    return {}
  end
  local buf = api.nvim_get_current_buf()
  local ok, found = pcall(vim.fn.matchbufline, buf, pat, first or 1, last or '$')
  if not ok then
    return {}
  end
  local out = {}
  for _, m in ipairs(found) do
    if m.text ~= '' then
      out[#out + 1] = { srow = m.lnum, scol = m.byteidx, erow = m.lnum, ecol = m.byteidx + #m.text }
    end
  end
  return out
end

--- Next match after (dir 1) or before (dir -1) position p that does not start at a taken position.
local function next_match(matches, p, dir, taken)
  local n = #matches
  if n == 0 then
    return nil
  end
  -- First index strictly after p (forward) or strictly before p (backward).
  local start
  if dir > 0 then
    start = n + 1
    for i, m in ipairs(matches) do
      if util.before(p, { m.srow, m.scol }) then
        start = i
        break
      end
    end
  else
    start = 0
    for i = n, 1, -1 do
      local m = matches[i]
      if util.before({ m.srow, m.scol }, p) then
        start = i
        break
      end
    end
  end
  for k = 0, n - 1 do
    local i = ((start - 1 + dir * k) % n) + 1
    local m = matches[i]
    if not taken[util.key({ m.srow, m.scol })] then
      return m
    end
  end
  return nil
end

local function starts(list)
  local t = {}
  for _, r in ipairs(list) do
    t[util.key({ r.srow, r.scol })] = true
  end
  return t
end

--- Remembers the order in which regions were added (for remove_last_region).
local function record(r)
  pcall(api.nvim_buf_set_extmark, 0, util.ns.order, r.srow - 1, r.scol, {})
end

--- Word under or after the cursor: { srow, scol, erow, ecol, text } or nil.
local function word_at_cursor()
  local cur = api.nvim_win_get_cursor(0)
  local line = api.nvim_get_current_line()
  local found = vim.fn.matchbufline(api.nvim_get_current_buf(), [[\k\+]], cur[1], cur[1])
  for _, m in ipairs(found) do
    if m.byteidx + #m.text > cur[2] then
      return { srow = cur[1], scol = m.byteidx, erow = cur[1], ecol = m.byteidx + #m.text, text = m.text }
    end
  end
  if line ~= '' and cur[2] < #line then
    local len = regions.charlen(cur[1], cur[2])
    return { srow = cur[1], scol = cur[2], erow = cur[1], ecol = cur[2] + len, text = line:sub(cur[2] + 1, cur[2] + len) }
  end
  return nil
end

--- Walks `count` matches in direction dir from the primary, as v1 does: a match that is
--- not a region yet is added, one that is already a region just becomes the primary.
--- `items` are the regions (with srow, scol); `new(m)` turns a match into a new item.
--- Returns the index of the new primary, or nil when there is no match at all.
local function walk_matches(s, items, index, count, dir, new)
  local matches = M.matches(s)
  local at = {}
  for i, r in ipairs(items) do
    at[util.key({ r.srow, r.scol })] = i
  end
  local p = { items[index].srow, items[index].scol }
  local primary
  for _ = 1, count do
    local m = next_match(matches, p, dir, {})
    if not m then
      break
    end
    local k = util.key({ m.srow, m.scol })
    if not at[k] then
      items[#items + 1] = new(m)
      record(m)
      at[k] = #items
    end
    primary = at[k]
    p = { m.srow, m.scol }
  end
  s.dir = dir
  return primary
end

--- Selects `list` plus up to `count` matches in direction dir from the primary.
--- Enters extend mode. Returns false when there was no match.
local function add_matches(s, list, index, count, dir)
  local primary = walk_matches(s, list, index, count, dir, function(m)
    return vim.tbl_extend('force', {}, m)
  end)
  if not primary then
    return false
  end
  regions.select(regions.ranges(list), primary)
  return true
end

--- Text of the region as a literal pattern.
local function literal_of(r)
  return util.literal(r.text)
end

--- n / N.
function M.find(dir, opts)
  if util.cascading() then
    return
  end
  local s = session.get()
  if not s then
    return
  end
  local list, index = regions.read()
  local count = util.count(opts)
  if util.visual_mode() then
    if #s.patterns == 0 then
      M.add_pattern(s, literal_of(list[index]))
    end
    add_matches(s, list, index, count, dir)
    return
  end
  -- Cursor mode: add cursors at the next matches.
  if #s.patterns == 0 then
    return
  end
  local items = vim.tbl_map(function(r) return { srow = r.srow, scol = r.scol } end, list)
  local primary = walk_matches(s, items, index, count, dir, function(m)
    return { srow = m.srow, scol = m.scol }
  end)
  if not primary then
    return
  end
  regions.set_cursors(vim.tbl_map(function(r) return { r.srow, r.scol } end, items), primary)
end

--- Starts (or reuses) the session; nil when not allowed.
local function ensure(opts)
  return session.start(api.nvim_get_current_buf(), opts)
end

--- <C-n> in Normal mode.
function M.find_under(opts)
  if util.cascading() then
    return
  end
  local s = session.get()
  if s then
    if util.visual_mode() then
      return M.find(1, opts)
    end
    -- Cursor mode: select the word under every cursor (native viw at each), no pattern.
    util.feed('viw')
    return
  end
  local w = word_at_cursor()
  if not w then
    return
  end
  s = ensure()
  if not s then
    return
  end
  local pat = util.literal(w.text)
  if w.text:match('^[%w_]') or vim.fn.match(w.text, [[^\k\+$]]) == 0 then
    pat = '\\<' .. pat .. '\\>'
  end
  M.add_pattern(s, pat)
  local list = { w }
  record(w)
  local count = util.count(opts)
  if count > 1 then
    add_matches(s, list, 1, count - 1, 1)
  else
    regions.select({ w }, 1)
  end
end

--- <C-n> in Visual mode.
function M.find_subword_under(opts)
  if util.cascading() then
    return
  end
  local s = session.get()
  if s then
    return M.find(1, opts)
  end
  local list, index = regions.read()
  s = ensure()
  if not s then
    return
  end
  local r = list[index]
  M.add_pattern(s, literal_of(r))
  record(r)
  session.after_change(s.buf)
end

--- \\a in Visual mode: the selection becomes a region.
function M.visual_add()
  if util.cascading() then
    return
  end
  if session.get() then
    return
  end
  local list, index = regions.read()
  local s = ensure()
  if not s then
    return
  end
  record(list[index])
  session.after_change(s.buf)
end

--- Selects every match of the session patterns, keeping the existing regions.
local function select_every(s, list, index)
  local taken = starts(list)
  for _, m in ipairs(M.matches(s)) do
    if not taken[util.key({ m.srow, m.scol })] then
      list[#list + 1] = m
      record(m)
    end
  end
  regions.select(regions.ranges(list), index)
end

--- \\A
function M.select_all(opts)
  if util.cascading() then
    return
  end
  local s = session.get()
  if s and #s.patterns > 0 then
    local list, index = regions.read()
    if not util.visual_mode() then
      -- From cursor mode: regions become the matches.
      list = {}
      index = 1
      local cur = api.nvim_win_get_cursor(0)
      for i, m in ipairs(M.matches(s)) do
        list[#list + 1] = m
        if not util.before(cur, { m.srow, m.scol }) then
          index = i
        end
      end
      if #list == 0 then
        return
      end
      return regions.select(list, index)
    end
    return select_every(s, list, index)
  end
  local w = word_at_cursor()
  if not w then
    return
  end
  s = s or ensure()
  if not s then
    return
  end
  local pat = util.literal(w.text)
  if vim.fn.match(w.text, [[^\k\+$]]) == 0 then
    pat = '\\<' .. pat .. '\\>'
  end
  M.add_pattern(s, pat)
  select_every(s, { w }, 1)
end

--- \\A in Visual mode outside a session.
function M.visual_all(opts)
  if util.cascading() then
    return
  end
  local list, index = regions.read()
  local s = ensure()
  if not s then
    return
  end
  M.add_pattern(s, literal_of(list[index]))
  select_every(s, { list[index] }, 1)
end

--- Asks for a pattern (opts.pattern skips the prompt) and calls fn(pattern, state), with the
--- regions and mode from before the prompt (see util.input). fn returns true when it
--- rebuilt the regions.
function M.ask_pattern(opts, prompt, fn)
  if opts and opts.pattern then
    local list, index = regions.read()
    return fn(opts.pattern, { list = list, index = index, extend = util.visual_mode() ~= nil, restore = function() end })
  end
  util.input({ prompt = prompt }, function(input, state)
    if input and input ~= '' then
      return fn(input, state)
    end
  end)
end

--- \\/ : select the next match of a pattern and add it to the session.
function M.start_regex_search(opts)
  if util.cascading() then
    return
  end
  M.ask_pattern(opts, 'Pattern: ', function(pat, state)
    local s = session.get()
    local list, index = state.list, state.index
    if not s then
      local cur = { list[index].srow, list[index].scol }
      s = ensure()
      if not s then
        return
      end
      M.add_pattern(s, pat)
      local m = next_match(M.matches(s), { cur[1], cur[2] - 1 }, 1, {})
      if not m then
        session.stop(s.buf)
        return true
      end
      record(m)
      regions.select({ m }, 1)
      return true
    end
    M.add_pattern(s, pat)
    local tmp = { patterns = { pat }, case = s.case }
    local m = next_match(M.matches(tmp), { list[index].srow, list[index].scol }, 1, starts(list))
    if not m then
      return
    end
    record(m)
    if state.extend then
      list[#list + 1] = m
      regions.select(regions.ranges(list), #list)
      return true
    end
    local positions = vim.tbl_map(function(r) return { r.srow, r.scol } end, list)
    positions[#positions + 1] = { m.srow, m.scol }
    regions.set_cursors(positions, #positions)
    return true
  end)
end

--- Applies a new region list in the current mode.
local function apply(list, primary)
  return regions.apply(list, primary)
end

M.next_match = next_match
M.record = record
M.starts = starts
M.ensure = ensure

--- q
function M.skip_region(opts)
  if util.cascading() or not session.get() then
    return
  end
  local s = session.get()
  local list, index = regions.read()
  local removed = table.remove(list, index)
  if #list == 0 then
    return session.stop()
  end
  if util.visual_mode() and #s.patterns > 0 then
    local m = next_match(M.matches(s), { removed.srow, removed.scol }, s.dir, starts(list))
    if m and not util.same({ m.srow, m.scol }, { removed.srow, removed.scol }) then
      list[#list + 1] = m
      record(m)
      return regions.select(regions.ranges(list), #list)
    end
  end
  apply(list, s.dir > 0 and index or index - 1)
end

--- Q
function M.remove_region()
  if util.cascading() or not session.get() then
    return
  end
  local list, index = regions.read()
  table.remove(list, index)
  local prev = index - 1
  if prev < 1 then
    prev = #list
  end
  apply(list, prev)
end

--- ] and [
function M.goto_region(dir, opts)
  if util.cascading() or not session.get() then
    return
  end
  local s = session.get()
  if s.parked_sel then
    for _ = 1, util.count(opts) do
      require('visual-multi.modes').sel_jump(s, dir)
    end
    return
  end
  local list, index = regions.read()
  local i = ((index - 1 + dir * util.count(opts)) % #list) + 1
  apply(list, i)
end

--- \\q
function M.remove_last_region()
  if util.cascading() or not session.get() then
    return
  end
  local list, index = regions.read()
  local by_start = {}
  for i, r in ipairs(list) do
    by_start[util.key({ r.srow, r.scol })] = i
  end
  local marks = api.nvim_buf_get_extmarks(0, util.ns.order, 0, -1, {})
  table.sort(marks, function(a, b) return a[1] > b[1] end) -- newest first
  for _, m in ipairs(marks) do
    api.nvim_buf_del_extmark(0, util.ns.order, m[1])
    local i = by_start[util.key({ m[2] + 1, m[3] })]
    if i then
      table.remove(list, i)
      if index > i then
        index = index - 1
      elseif index == i then
        index = i - 1
      end
      return apply(list, math.max(index, 1))
    end
  end
end

--- \\c
function M.case_setting()
  if util.cascading() then
    return
  end
  local s = session.get()
  if not s then
    return
  end
  local nxt = { smart = 'sensitive', sensitive = 'ignore', ignore = 'smart' }
  s.case = nxt[s.case] or 'smart'
  require('visual-multi.highlight').refresh(s.buf)
end

--- \\w
function M.toggle_whole_word()
  if util.cascading() then
    return
  end
  local s = session.get()
  if not s or #s.patterns == 0 then
    return
  end
  local p = s.patterns[1]
  local inner = p:match('^\\<(.*)\\>$')
  s.patterns[1] = inner or ('\\<' .. p .. '\\>')
  require('visual-multi.highlight').refresh(s.buf)
end

return M
