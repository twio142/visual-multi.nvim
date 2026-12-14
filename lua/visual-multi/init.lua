-- vim-visual-multi v2: multiple cursors on top of Neovim's native multicursor.

local M = {}

M.actions = require('visual-multi.actions')

--- Configures the plugin and installs the permanent keymaps. Can be called again.
--- @param opts? table see :help visual-multi-setup
function M.setup(opts)
  local config = require('visual-multi.config')
  local keymaps = require('visual-multi.keymaps')
  local options, problems = config.build(opts, keymaps.names())
  config.options = options
  if #problems > 0 then
    vim.notify('visual-multi: ' .. table.concat(problems, '; '), vim.log.levels.WARN)
  end
  keymaps.install_permanent()
end

--- @param buf? integer
--- @return boolean
function M.is_active(buf)
  return false
end

--- @param buf? integer
--- @return table
function M.status(buf)
  return { active = false }
end

return M
