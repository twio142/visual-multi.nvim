-- \\a, \\< and \\> (cursor mode): line up the cursors by inserting spaces before them.

local api = vim.api
local util = require('visual-multi.util')
local session = require('visual-multi.session')
local regions = require('visual-multi.regions')
local text = require('visual-multi.commands.text')

local M = {}

local function line(row)
  return api.nvim_buf_get_lines(0, row - 1, row, false)[1] or ''
end

local function skip()
  return util.cascading() or not session.get() or util.visual_mode() ~= nil
end

--- Inserts spaces so that the k-th cursor of every line is at the same screen column,
--- for k = 1, 2, ... Updates `cursors` ({ row, col }, buffer order) in place.
local function align_cursors(cursors)
  local rows, by_row = {}, {}
  for i, c in ipairs(cursors) do
    if not by_row[c[1]] then
      by_row[c[1]] = {}
      rows[#rows + 1] = c[1]
    end
    table.insert(by_row[c[1]], i)
  end
  local k = 1
  while true do
    local width, any = 0, false
    for _, row in ipairs(rows) do
      local i = by_row[row][k]
      if i then
        any = true
        width = math.max(width, vim.fn.strdisplaywidth(line(row):sub(1, cursors[i][2])))
      end
    end
    if not any then
      break
    end
    local edits, shifted = {}, {}
    for _, row in ipairs(rows) do
      local i = by_row[row][k]
      if i then
        local col = cursors[i][2]
        local pad = width - vim.fn.strdisplaywidth(line(row):sub(1, col))
        if pad > 0 then
          edits[#edits + 1] = { srow = row, scol = col, erow = row, ecol = col, text = (' '):rep(pad) }
          shifted[#shifted + 1] = { row, k, pad }
        end
      end
    end
    text.replace(edits)
    for _, s in ipairs(shifted) do
      for j = s[2], #by_row[s[1]] do
        local c = cursors[by_row[s[1]][j]]
        c[2] = c[2] + s[3]
      end
    end
    k = k + 1
  end
end

--- Moves every cursor with find(line, col, first) -> new col or nil; removes the cursors
--- that find nothing. Returns the new cursors and the primary's index (nil when it was removed).
local function move_cursors(list, index, find, first)
  local out, primary = {}, nil
  local seen = {}
  for i, r in ipairs(list) do
    local col = find(line(r.srow), r.scol, first)
    if col then
      local k = util.key({ r.srow, col })
      if not seen[k] then
        seen[k] = #out + 1
        out[#out + 1] = { srow = r.srow, scol = col, erow = r.srow, ecol = col }
      end
      if i == index then
        primary = seen[k]
      end
    end
  end
  return out, primary
end

local function finish(list, primary)
  if #list == 0 then
    return session.stop()
  end
  local cursors = vim.tbl_map(function(r) return { r.srow, r.scol } end, list)
  align_cursors(cursors)
  regions.set_cursors(cursors, primary or 1)
end

--- \\a: aligns the cursors to the rightmost one.
function M.align()
  if skip() then
    return
  end
  local list, index = regions.read()
  finish(list, index)
end

--- \\<: reads [count] characters (opts.chars); for each in turn, every cursor moves to it on its
--- line and the cursors are aligned. Cursors on lines without it are removed.
function M.align_char(opts)
  if skip() then
    return
  end
  local chars = opts and opts.chars
  if not chars then
    chars = ''
    for _ = 1, util.count(opts) do
      local ch = vim.fn.getcharstr()
      if ch == '\27' then
        return
      end
      chars = chars .. ch
    end
  end
  local list, index = regions.read()
  local first = true
  for _, ch in ipairs(vim.fn.split(chars, [[\zs]])) do
    list, index = move_cursors(list, index, function(l, col, inclusive)
      local s = l:find(ch, col + (inclusive and 1 or 2), true)
      return s and s - 1
    end, first)
    first = false
    if #list == 0 then
      break
    end
    local cursors = vim.tbl_map(function(r) return { r.srow, r.scol } end, list)
    align_cursors(cursors)
    for i, c in ipairs(cursors) do
      list[i].scol, list[i].ecol = c[2], c[2]
    end
  end
  finish(list, index)
end

--- \\>: every cursor moves to the next match of a pattern on its line, then they are aligned.
function M.align_regex(opts)
  if skip() then
    return
  end
  local list, index = regions.read()
  require('visual-multi.search').ask_pattern(opts, 'Align to pattern: ', function(pat)
    local out, primary = move_cursors(list, index, function(l, col)
      local m = vim.fn.matchstrpos(l, pat, col)
      return m[2] >= 0 and m[2] or nil
    end, true)
    finish(out, primary)
  end)
end

return M
