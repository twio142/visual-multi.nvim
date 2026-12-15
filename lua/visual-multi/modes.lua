-- Exit, Switch Mode, Toggle Mappings, Single Region mode.

local api = vim.api
local util = require('visual-multi.util')
local session = require('visual-multi.session')

local M = {}

--- <Esc>
function M.exit()
  if util.cascading() then
    return
  end
  if not session.get() then
    if util.visual_mode() then
      util.exit_visual()
    end
    return
  end
  session.stop()
end

--- v
function M.switch_mode()
  if util.cascading() then
    return
  end
  local s = session.get()
  if not s then
    return
  end
  if util.visual_mode() then
    if s.parked_sel then
      -- Back to cursor mode: every selection becomes a cursor again (follow is off there).
      M.unpark_selections(s, false)
      return
    end
    s.last_extend = require('visual-multi.regions').ranges((require('visual-multi.regions').read()))
    util.feed('<Esc>')
  else
    util.feed('v')
  end
end

local KEEP = { exit = true, toggle_mappings = true }

--- \\<Space>
function M.toggle_mappings()
  if util.cascading() then
    return
  end
  local s = session.get()
  if not s then
    return
  end
  local keymaps = require('visual-multi.keymaps')
  if s.mappings then
    keymaps.uninstall_session(s, KEEP)
    s.mappings = false
  else
    s.mappings = true
    keymaps.install_session(s, KEEP)
  end
end

--- \\<CR>
function M.toggle_single_region()
  if util.cascading() then
    return
  end
  local s = session.get()
  if not s then
    return
  end
  M.set_single(s, not s.single)
end

--- Frees the primary ('follow' off: motions move only the primary, so the other cursors
--- stay where they are) or ties it again. Holds for the session: Single Region mode
--- turning off keeps it.
function M.set_free(s, on)
  s.free = on
  if not s.no_maps then
    vim.bo[s.buf].follow = not (s.single or s.free)
  end
end

--- \\= : like native q=, turns 'follow' back on after Add Cursor At Pos turned it off (or off).
function M.toggle_follow()
  if util.cascading() then
    return
  end
  local s = session.get()
  if not s then
    return
  end
  M.set_free(s, not s.free)
end

--- Turns Single Region mode on or off.
function M.set_single(s, on)
  s.single = on
  if not s.no_maps then
    vim.bo[s.buf].follow = not (on or s.free)
    require('visual-multi.keymaps').refresh_insert(s)
  end
  if on and util.visual_mode() then
    M.park_selections()
  elseif not on and s.parked_sel then
    M.unpark_selections(s, util.visual_mode() ~= nil)
  end
end

-- Single Region mode in extend mode. Native multicursor replays Visual motions at every
-- selection whatever 'follow' is, so the other selections are set aside in
-- visual-multi.parked.visual (drawn with VM_Extend) and only the primary is a real
-- selection. ]/[ swap it with the next/previous parked one; turning the mode off (or
-- switching to cursor mode) brings them all back.

local backward_parked = {} -- [extmark id] = true

--- Parks range r ({ srow, scol, erow, ecol } end exclusive, backward).
local function park_sel(buf, r)
  local erow, ecol = r.erow, r.ecol
  local line = api.nvim_buf_get_lines(buf, erow - 1, erow, false)[1] or ''
  if ecol > #line then
    if erow < api.nvim_buf_line_count(buf) then
      erow, ecol = erow + 1, 0
    else
      ecol = #line
    end
  end
  local id = api.nvim_buf_set_extmark(buf, util.ns.parked_sel, r.srow - 1, r.scol, {
    end_row = erow - 1,
    end_col = ecol,
    hl_group = 'VM_Extend',
    strict = false,
    priority = 200,
  })
  backward_parked[id] = r.backward or nil
end

--- The parked selections as ranges, in buffer order, with their extmark ids.
local function parked_ranges(buf)
  local out = {}
  for _, m in ipairs(api.nvim_buf_get_extmarks(buf, util.ns.parked_sel, 0, -1, { details = true })) do
    out[#out + 1] = { srow = m[2] + 1, scol = m[3], erow = m[4].end_row + 1, ecol = m[4].end_col, backward = backward_parked[m[1]], id = m[1] }
  end
  return out
end

--- Parks every selection but the primary's (extend mode, Single Region mode on).
function M.park_selections()
  local s = session.get()
  if util.cascading() or not s or not s.single or s.parked_sel or not util.visual_mode() then
    return
  end
  local regions = require('visual-multi.regions')
  local list, index = regions.read()
  if #list < 2 then
    return
  end
  local ranges = regions.ranges(list)
  session.busy(s.buf, function()
    for i, r in ipairs(ranges) do
      if i ~= index then
        park_sel(s.buf, r)
      end
    end
  end)
  s.parked_sel = true
  regions.select({ ranges[index] }, 1)
end

--- Brings the parked selections back: as selections (extend = true) or as cursors at their starts.
function M.unpark_selections(s, extend)
  local regions = require('visual-multi.regions')
  local all = parked_ranges(s.buf)
  local cur
  if util.visual_mode() then
    local list, index = regions.read()
    cur = regions.ranges(list)[index]
  else
    local p = api.nvim_win_get_cursor(0)
    cur = { srow = p[1], scol = p[2], erow = p[1], ecol = p[2] }
  end
  cur.current = true
  all[#all + 1] = cur
  table.sort(all, function(a, b) return util.before({ a.srow, a.scol }, { b.srow, b.scol }) end)
  local primary = 1
  for i, r in ipairs(all) do
    if r.current then
      primary = i
    end
  end
  api.nvim_buf_clear_namespace(s.buf, util.ns.parked_sel, 0, -1)
  backward_parked = {}
  s.parked_sel = false
  if extend then
    regions.select(all, primary)
  else
    regions.set_cursors(vim.tbl_map(function(r) return { r.srow, r.scol } end, all), primary)
  end
end

--- ] / [ while selections are parked: park the current one, select the next/previous.
function M.sel_jump(s, dir)
  local regions = require('visual-multi.regions')
  local parked = parked_ranges(s.buf)
  if #parked == 0 or not util.visual_mode() then
    return
  end
  local list, index = regions.read()
  local cur = regions.ranges(list)[index]
  local target
  if dir > 0 then
    for _, r in ipairs(parked) do
      if util.before({ cur.srow, cur.scol }, { r.srow, r.scol }) then
        target = r
        break
      end
    end
    target = target or parked[1]
  else
    for i = #parked, 1, -1 do
      if util.before({ parked[i].srow, parked[i].scol }, { cur.srow, cur.scol }) then
        target = parked[i]
        break
      end
    end
    target = target or parked[#parked]
  end
  session.busy(s.buf, function()
    api.nvim_buf_del_extmark(s.buf, util.ns.parked_sel, target.id)
    backward_parked[target.id] = nil
    park_sel(s.buf, cur)
  end)
  target.id = nil
  regions.select({ target }, 1)
end

-- Single Region mode in Insert mode: the other cursors are parked in visual-multi.parked
-- (drawn with VM_Mono) so only the primary is edited; <Tab>/<S-Tab> park the primary and
-- re-enter Insert mode at the next/previous parked cursor with the same command.

--- Parks position { row, col } (1-based row).
local function park(buf, row, col)
  local text = api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ''
  local o = { hl_group = 'VM_Mono', strict = false, priority = 200 }
  if col < #text then
    o.end_row, o.end_col = row - 1, col + require('visual-multi.regions').charlen(row, col)
  else
    o.virt_text, o.virt_text_pos = { { ' ', 'VM_Mono' } }, 'overlay'
  end
  api.nvim_buf_set_extmark(buf, util.ns.parked, row - 1, col, o)
end

--- Entering Insert mode in Single Region mode: park every extra cursor.
function M.park_all(s)
  local buf = s.buf
  session.busy(buf, function()
    for _, m in ipairs(api.nvim_buf_get_extmarks(buf, util.ns.cursors, 0, -1, {})) do
      park(buf, m[2] + 1, m[3])
      api.nvim_buf_del_extmark(buf, util.ns.cursors, m[1])
    end
  end)
  s.parked = true
end

--- Leaving Insert mode: the parked cursors become cursors again.
function M.unpark_all(s)
  local buf = s.buf
  session.busy(buf, function()
    for _, m in ipairs(api.nvim_buf_get_extmarks(buf, util.ns.parked, 0, -1, {})) do
      api.nvim_buf_set_extmark(buf, util.ns.cursors, m[2], m[3], {})
    end
    api.nvim_buf_clear_namespace(buf, util.ns.parked, 0, -1)
  end)
  s.parked = false
  if s.tabbed then
    s.tabbed = false
    if require('visual-multi.config').options.single_mode_auto_reset then
      M.set_single(s, false)
    end
  end
  session.after_change(buf)
end

--- Insert <Tab> / <S-Tab> in Single Region mode.
function M.insert_jump(dir)
  local s = session.get()
  if not s or not s.single or not s.parked then
    return
  end
  local buf = s.buf
  local marks = api.nvim_buf_get_extmarks(buf, util.ns.parked, 0, -1, {})
  if #marks == 0 then
    return
  end
  local cur = api.nvim_win_get_cursor(0)
  -- Where the cursor lands after <Esc>.
  local here = { cur[1], cur[2] > 0 and cur[2] - 1 or 0 }
  local target
  if dir > 0 then
    for _, m in ipairs(marks) do
      if util.before({ cur[1], cur[2] }, { m[2] + 1, m[3] }) then
        target = m
        break
      end
    end
    target = target or marks[1]
  else
    for i = #marks, 1, -1 do
      local m = marks[i]
      if util.before({ m[2] + 1, m[3] }, here) then
        target = m
        break
      end
    end
    target = target or marks[#marks]
  end
  api.nvim_buf_del_extmark(buf, util.ns.parked, target[1])
  park(buf, here[1], here[2])
  s.tabbed = true
  s.jumping = { target[2] + 1, target[3] }
  util.feed('<Esc><Cmd>lua require("visual-multi.modes").insert_resume()<CR>')
end

--- Second half of insert_jump, in Normal mode: go to the target and re-enter Insert mode.
function M.insert_resume()
  local s = session.get()
  if not s or not s.jumping then
    return
  end
  local p = s.jumping
  api.nvim_win_set_cursor(0, p)
  api.nvim_feedkeys(s.insert_cmd or 'i', 'ni', false)
end

--- Insert <C-v>: paste each cursor's unnamed register.
function M.insert_paste()
  if util.cascading() then
    return
  end
  util.feed('<C-r>"')
end

return M
