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

--- Turns Single Region mode on or off.
function M.set_single(s, on)
  s.single = on
  if s.no_maps then
    return
  end
  vim.bo[s.buf].follow = not on
  require('visual-multi.keymaps').refresh_insert(s)
end

-- Single Region mode in Insert mode: the other cursors are parked in visual-multi.parked
-- (drawn with MCursor) so only the primary is edited; <Tab>/<S-Tab> park the primary and
-- re-enter Insert mode at the next/previous parked cursor with the same command.

--- Parks position { row, col } (1-based row).
local function park(buf, row, col)
  local text = api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ''
  local o = { hl_group = 'MCursor', strict = false, priority = 200 }
  if col < #text then
    o.end_row, o.end_col = row - 1, col + require('visual-multi.regions').charlen(row, col)
  else
    o.virt_text, o.virt_text_pos = { { ' ', 'MCursor' } }, 'overlay'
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
