-- Commands that compute new text for every region at once: case conversions, transpose,
-- rotate, duplicate, numbers, transform, move left/right, replace pattern, split, shrink, enlarge.
-- Each reads every region once, writes with nvim_buf_set_text (one undo block), then
-- rebuilds the selections or cursors.

local api = vim.api
local util = require('visual-multi.util')
local session = require('visual-multi.session')
local regions = require('visual-multi.regions')

local M = {}

local function line(row)
  return api.nvim_buf_get_lines(0, row - 1, row, false)[1] or ''
end

--- Nothing to do while cascading or outside a session.
local function skip()
  return util.cascading() or not session.get()
end

--- A range whose end is past its line's end includes the newline: (erow + 1, 0).
local function normalize(r)
  local l = line(r.erow)
  if r.ecol > #l then
    if r.erow < api.nvim_buf_line_count(0) then
      return { srow = r.srow, scol = r.scol, erow = r.erow + 1, ecol = 0 }
    end
    return { srow = r.srow, scol = r.scol, erow = r.erow, ecol = #l }
  end
  return { srow = r.srow, scol = r.scol, erow = r.erow, ecol = r.ecol }
end

--- Position after `text` inserted at (row, col).
function M.end_of(row, col, text)
  local lines = vim.split(text, '\n', { plain = true })
  if #lines == 1 then
    return row, col + #text
  end
  return row + #lines - 1, #lines[#lines]
end

--- Replaces ranges with texts. `edits` are { srow, scol, erow, ecol, text } in buffer order,
--- not overlapping. Returns the new range of every text, in the same order.
function M.replace(edits)
  local out = {}
  local drow, dcol_row, dcol = 0, -1, 0
  local buf = api.nvim_get_current_buf()
  session.busy(buf, function()
    for i, e in ipairs(edits) do
      local srow = e.srow + drow
      local scol = e.scol + (e.srow == dcol_row and dcol or 0)
      local erow = e.erow + drow
      local ecol = e.ecol + (e.erow == dcol_row and dcol or 0)
      api.nvim_buf_set_text(0, srow - 1, scol, erow - 1, ecol, vim.split(e.text, '\n', { plain = true }))
      local nerow, necol = M.end_of(srow, scol, e.text)
      out[i] = { srow = srow, scol = scol, erow = nerow, ecol = necol }
      drow = nerow - e.erow
      dcol_row = e.erow
      dcol = necol - e.ecol
    end
  end)
  return out
end

--- Rebuilds the regions after an edit: selections in extend mode, cursors otherwise.
--- @param extend? boolean default: the current mode
local function reselect(ranges, index, cursors, extend)
  if extend == nil then
    extend = util.visual_mode() ~= nil
  end
  if extend then
    regions.select(ranges, index)
  else
    regions.set_cursors(cursors or vim.tbl_map(function(r) return { r.srow, r.scol } end, ranges), index)
  end
end

--- Replaces the text of every selection in `list` with fn(region, i, n) (nil keeps it),
--- then selects the new texts.
local function rewrite(list, index, fn)
  local edits = {}
  for i, r in ipairs(list) do
    local e = normalize(r)
    e.text = fn(r, i, #list) or r.text
    edits[i] = e
  end
  reselect(M.replace(edits), index, nil, true)
end

--- rewrite() on the current selections. Extend mode only.
local function each_selection(fn)
  if skip() or not util.visual_mode() then
    return
  end
  local list, index = regions.read()
  rewrite(list, index, fn)
end

-- Case conversions ------------------------------------------------------------------------

local function first_upper(w)
  return vim.fn.toupper(vim.fn.strcharpart(w, 0, 1)) .. vim.fn.tolower(vim.fn.strcharpart(w, 1))
end

local function split_words(t)
  t = vim.fn.substitute(t, [=[\v([[:lower:][:digit:]])([[:upper:]])]=], [[\1 \2]], 'g')
  t = vim.fn.substitute(t, [=[\v([[:upper:]])([[:upper:]][[:lower:]])]=], [[\1 \2]], 'g')
  return vim.split(t, '[%s_%.%-]+', { trimempty = true })
end

local function joined(sep, each, first)
  return function(t)
    local out = {}
    for i, w in ipairs(split_words(t)) do
      out[i] = (i == 1 and first or each)(w)
    end
    return table.concat(out, sep)
  end
end

local lower, upper = vim.fn.tolower, vim.fn.toupper

M.conversions = {
  lower = lower,
  upper = upper,
  capitalize = first_upper,
  title = joined(' ', first_upper),
  camel = joined('', first_upper, lower),
  pascal = joined('', first_upper),
  snake = joined('_', lower),
  snake_upper = joined('_', upper),
  dash = joined('-', lower),
  dot = joined('.', lower),
  space = joined(' ', lower),
}

--- Applies a conversion to each line of `text`.
function M.convert(kind, text)
  local f = M.conversions[kind]
  local lines = vim.split(text, '\n', { plain = true })
  for i, l in ipairs(lines) do
    if l ~= '' then
      lines[i] = f(l)
    end
  end
  return table.concat(lines, '\n')
end

--- The keyword under (row, col): start and end (exclusive) columns, or nil.
local function word_at(row, col)
  local l = line(row)
  local pos = 0
  while true do
    local m = vim.fn.matchstrpos(l, [[\k\+]], pos)
    if m[2] < 0 or m[2] > col then
      return nil
    end
    if m[3] > col then
      return m[2], m[3]
    end
    pos = m[3]
  end
end

--- \\C?: converts every selection, or the word under every cursor.
function M.case(kind)
  if skip() then
    return
  end
  if util.visual_mode() then
    return each_selection(function(r)
      return M.convert(kind, r.text)
    end)
  end
  local list, index = regions.read()
  local edits, cursors = {}, {}
  for _, r in ipairs(list) do
    local s, e = word_at(r.srow, r.scol)
    local last = edits[#edits]
    if s and not (last and last.srow == r.srow and last.scol == s) then
      local text = line(r.srow):sub(s + 1, e)
      edits[#edits + 1] = { srow = r.srow, scol = s, erow = r.srow, ecol = e, text = M.convert(kind, text), at = r.scol - s }
    end
  end
  local out = M.replace(edits)
  for i, r in ipairs(out) do
    cursors[i] = { r.srow, math.max(r.scol, math.min(r.scol + edits[i].at, r.ecol - 1)) }
  end
  if #cursors == 0 then
    return
  end
  -- The primary stays on the word it was on.
  local p = list[index]
  local primary = 1
  for i, e in ipairs(edits) do
    if e.srow == p.srow and e.scol <= p.scol and p.scol < e.ecol then
      primary = i
    end
  end
  regions.set_cursors(cursors, primary)
end

-- Transpose, rotate, duplicate --------------------------------------------------------------

--- Regions with text: selections, or the character under each cursor in cursor mode.
local function with_text()
  local list, index = regions.read()
  if not util.visual_mode() then
    for _, r in ipairs(list) do
      r.ecol = math.min(r.scol + regions.charlen(r.srow, r.scol), #line(r.srow))
      r.text = line(r.srow):sub(r.scol + 1, r.ecol)
    end
  end
  return list, index
end

--- Writes texts[i] over list[i], then rebuilds the regions on the new texts.
--- @param extend? boolean selections or cursors; default: the current mode
local function write_texts(list, index, texts, extend)
  local edits = {}
  for i, r in ipairs(list) do
    local e = normalize(r)
    e.text = texts[i]
    edits[i] = e
  end
  local out = M.replace(edits)
  for i, r in ipairs(out) do
    r.backward = list[i].backward
  end
  reselect(out, index, nil, extend)
end
M.write_texts = write_texts

--- Unbound by default: every region gets the text of the next one, the last gets the first's.
function M.rotate()
  if skip() then
    return
  end
  local list, index = with_text()
  if #list < 2 then
    return
  end
  local texts = {}
  for i = 1, #list do
    texts[i] = list[i % #list + 1].text
  end
  write_texts(list, index, texts)
end

--- \\t: when every line has the same number (> 1) of regions, rotates within each line
--- (the last moves to the front); otherwise like rotate.
function M.transpose()
  if skip() then
    return
  end
  local list, index = with_text()
  if #list < 2 then
    return
  end
  local by_line, rows = {}, {}
  for i, r in ipairs(list) do
    if not by_line[r.srow] then
      by_line[r.srow] = {}
      rows[#rows + 1] = r.srow
    end
    table.insert(by_line[r.srow], i)
  end
  local n = #by_line[rows[1]]
  local inline = #rows > 1 and n > 1
  for _, row in ipairs(rows) do
    if #by_line[row] ~= n then
      inline = false
    end
  end
  if not inline then
    return M.rotate()
  end
  local texts = {}
  for _, row in ipairs(rows) do
    local idx = by_line[row]
    for k, i in ipairs(idx) do
      texts[i] = list[idx[(k - 2) % #idx + 1]].text
    end
  end
  write_texts(list, index, texts)
end

--- \\d (extend mode): puts a copy of every selection right after it; the originals stay selected.
function M.duplicate()
  if skip() or not util.visual_mode() then
    return
  end
  local list, index = regions.read()
  local edits = {}
  for i, r in ipairs(list) do
    local e = normalize(r)
    e.text = r.text .. r.text
    edits[i] = e
  end
  local out = M.replace(edits)
  for i, r in ipairs(out) do
    r.erow, r.ecol = M.end_of(r.srow, r.scol, list[i].text)
  end
  reselect(out, index)
end

-- Numbers and transform ---------------------------------------------------------------------

--- Parses "start/step/separator" ('\/' is a literal slash). nil when start is not a number.
function M.parse_numbers(x)
  local parts, cur = {}, ''
  local i = 1
  while i <= #x do
    local ch = x:sub(i, i)
    if ch == '\\' and x:sub(i + 1, i + 1) == '/' then
      cur = cur .. '/'
      i = i + 2
    elseif ch == '/' then
      parts[#parts + 1] = cur
      cur = ''
      i = i + 1
    else
      cur = cur .. ch
      i = i + 1
    end
  end
  parts[#parts + 1] = cur
  local start = tonumber(parts[1])
  if not start then
    return nil
  end
  local step, sep = 1, ''
  if parts[2] and tonumber(parts[2]) then
    step = tonumber(parts[2])
    sep = parts[3] or ''
  elseif parts[2] then
    sep = parts[2]
  end
  return start, step, sep
end

local function fmt(n)
  if n == math.floor(n) then
    return ('%d'):format(n)
  end
  return tostring(n)
end

--- \\N, \\n, \\0N, \\0n: numbers before (or after) every region.
function M.numbers(zero, append, opts)
  if skip() then
    return
  end
  opts = opts or {}
  local list, index = regions.read()
  local extend = util.visual_mode() ~= nil
  local function run(start, step, sep)
    local edits, cursors = {}, {}
    for i, r in ipairs(list) do
      local n = fmt(start + step * (i - 1))
      local e = normalize(r)
      if extend then
        e.text = append and (r.text .. sep .. n) or (n .. sep .. r.text)
      else
        local col = append and math.min(r.scol + regions.charlen(r.srow, r.scol), #line(r.srow)) or r.scol
        e = { srow = r.srow, scol = col, erow = r.srow, ecol = col, back = col - r.scol }
        e.text = append and (sep .. n) or (n .. sep)
      end
      edits[i] = e
    end
    local out = M.replace(edits)
    if extend then
      return reselect(out, index, nil, true)
    end
    -- Cursors stay on their characters: before the appended text, after the prepended one.
    for i, r in ipairs(out) do
      cursors[i] = append and { r.srow, r.scol - edits[i].back } or { r.erow, r.ecol }
    end
    reselect(out, index, cursors, false)
  end
  if opts.start or opts.step or opts.separator then
    return run(opts.start or (zero and 0 or 1), opts.step or 1, opts.separator or '')
  end
  local default = (vim.v.count > 0 and vim.v.count or (zero and 0 or 1)) .. '/1/'
  util.input({ prompt = 'Numbers (start/step/separator): ', default = default }, function(input)
    if not input or input == '' then
      return
    end
    local start, step, sep = M.parse_numbers(input)
    if start then
      run(start, step, sep)
      return true
    end
  end)
end

--- The Vim expression for region i (0-based) out of n: %t text, %f float, %n number, %i index, %N count.
function M.expand(expr, text, i, n)
  local s = vim.fn.string(text)
  local subs = {
    t = s,
    f = 'str2float(' .. s .. ')',
    n = 'str2nr(' .. s .. ')',
    i = tostring(i),
    N = tostring(n),
  }
  return (expr:gsub('%%([tfniN])', subs))
end

--- \\e (extend mode): replaces every selection with the value of a Vim expression.
function M.transform_regions(opts)
  if skip() or not util.visual_mode() then
    return
  end
  local list, index = regions.read()
  local function run(expr)
    rewrite(list, index, function(r, i, n)
      local ok, v = pcall(vim.fn.eval, M.expand(expr, r.text, i - 1, n))
      if not ok then
        return nil
      end
      if type(v) == 'number' then
        return fmt(v)
      end
      return type(v) == 'string' and v or vim.fn.string(v)
    end)
    return true
  end
  if opts and opts.expr then
    return run(opts.expr)
  end
  util.input({ prompt = 'Transform (%t text, %n number, %i index, %N count): ' }, function(input)
    if input and input ~= '' then
      return run(input)
    end
  end)
end

--- R (extend mode): replaces a pattern inside every selection.
function M.replace_pattern(opts)
  if skip() or not util.visual_mode() then
    return
  end
  opts = opts or {}
  local list, index = regions.read()
  local function run(pat, rep)
    rewrite(list, index, function(r)
      return vim.fn.substitute(r.text, pat, rep, 'g')
    end)
    return true
  end
  -- `first` is the state of the first prompt: cancelling the second one restores from it.
  local function ask_replacement(pat, first)
    if opts.replacement then
      return run(pat, opts.replacement)
    end
    util.input({ prompt = 'Replace with: ' }, function(rep)
      if rep then
        return run(pat, rep)
      end
      if first then
        first.restore()
      end
      return true
    end)
    return true
  end
  if opts.pattern then
    return ask_replacement(opts.pattern)
  end
  util.input({ prompt = 'Replace pattern: ' }, function(pat, state)
    if pat and pat ~= '' then
      return ask_replacement(pat, state)
    end
  end)
end

-- Move, shrink, enlarge, split ---------------------------------------------------------------

--- <M-S-Left>/<M-S-Right> (extend mode): swaps every selection with the character before/after it.
function M.move(dir)
  if skip() or not util.visual_mode() then
    return
  end
  local list, index = regions.read()
  local edits, moved = {}, {}
  for i, r in ipairs(list) do
    local e = normalize(r)
    local l = line(e.srow)
    -- A selection that cannot move (multiline, at the line's edge) is rewritten with itself.
    e.text, moved[i] = r.text, 0
    if e.srow == e.erow and dir > 0 and e.ecol < #l then
      local ch = l:sub(e.ecol + 1, e.ecol + regions.charlen(e.erow, e.ecol))
      e.ecol, e.text, moved[i] = e.ecol + #ch, ch .. r.text, #ch
    elseif e.srow == e.erow and dir < 0 and e.scol > 0 then
      local s = regions.last_char(e.srow, e.scol)
      e.text = r.text .. l:sub(s + 1, e.scol)
      e.scol = s
    end
    edits[i] = e
  end
  local out = M.replace(edits)
  for i, r in ipairs(out) do
    r.scol = r.scol + moved[i]
    r.erow, r.ecol = M.end_of(r.srow, r.scol, list[i].text)
  end
  reselect(out, index)
end

--- \\- / \\+: every selection loses (gains) one character on each side.
function M.resize(grow)
  if skip() then
    return
  end
  local list, index = regions.read()
  if not util.visual_mode() then
    if not grow then
      return
    end
    -- From cursor mode, the cursors become one-character selections first.
    for _, r in ipairs(list) do
      r.ecol = r.scol + regions.charlen(r.srow, r.scol)
    end
  end
  local out = {}
  for i, r in ipairs(list) do
    local e = normalize(r)
    if grow then
      if e.scol > 0 then
        e.scol = regions.last_char(e.srow, e.scol)
      end
      if e.ecol < #line(e.erow) then
        e.ecol = e.ecol + regions.charlen(e.erow, e.ecol)
      end
    else
      local len = vim.fn.strchars(r.text)
      if len > 2 then
        e.scol = e.scol + regions.charlen(e.srow, e.scol)
        e.ecol = regions.last_char(e.erow, e.ecol)
      end
    end
    out[i] = e
  end
  regions.select(out, index)
end

--- Position of byte `off` (0-based) of `text` that starts at (row, col).
local function pos_in(row, col, text, off)
  local before = text:sub(1, off)
  local nl = select(2, before:gsub('\n', ''))
  if nl == 0 then
    return row, col + off
  end
  return row + nl, #before:match('[^\n]*$')
end

--- \\s (extend mode): removes the matches of a pattern from every selection, keeping the pieces.
function M.split_regions(opts)
  if skip() or not util.visual_mode() then
    return
  end
  require('visual-multi.search').ask_pattern(opts, 'Split regions on: ', function(pat, state)
    local list, index = state.list, state.index
    local out, primary = {}, 1
    for i, r in ipairs(list) do
      local text = r.text
      local pos, start = 0, 0
      local function piece(a, b)
        if b > a then
          local sr, sc = pos_in(r.srow, r.scol, text, a)
          local er, ec = pos_in(r.srow, r.scol, text, b)
          out[#out + 1] = { srow = sr, scol = sc, erow = er, ecol = ec }
        end
      end
      if i == index then
        primary = #out + 1
      end
      while pos <= #text do
        local m = vim.fn.matchstrpos(text, pat, pos)
        if m[2] < 0 then
          break
        end
        piece(start, m[2])
        start = m[3]
        pos = m[3] > m[2] and m[3] or m[3] + 1
      end
      piece(start, #text)
    end
    regions.apply(out, math.min(primary, #out), true, true)
    return true
  end)
end

return M
