-- :VM* commands: the regions there were before `:` was typed.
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
  local cur = api.nvim_win_get_cursor(0)
  local backward = cur[1] == srow and cur[2] == scol and not (srow == erow and ecol - scol <= regions.charlen(srow, scol))
  return { srow = srow, scol = scol, erow = erow, ecol = ecol, backward = backward, primary = primary }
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
  if not (s.ex_visual and ev.range > 0) then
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

return M
