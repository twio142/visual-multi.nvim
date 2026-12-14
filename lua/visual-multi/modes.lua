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
  s.single = not s.single
  if s.no_maps then
    return
  end
  vim.bo[s.buf].follow = not s.single
  require('visual-multi.keymaps').refresh_insert(s)
end

--- Insert <C-v>: paste each cursor's unnamed register.
function M.insert_paste()
  if util.cascading() then
    return
  end
  util.feed('<C-r>"')
end

return M
