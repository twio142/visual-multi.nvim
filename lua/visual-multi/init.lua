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
  local log = require('visual-multi.log')
  log.enable(options.debug)
  log.log('setup', 'options %s', options)
  if #problems > 0 then
    log.log('setup', 'problems: %s', problems)
    vim.notify('visual-multi: ' .. table.concat(problems, '; '), vim.log.levels.WARN)
  end
  keymaps.install_permanent()
  require('visual-multi.highlight').define()
  require('visual-multi.session') -- autocmds that detect native cursors
  require('visual-multi.ex').install()
end

--- @param buf? integer
--- @return boolean
function M.is_active(buf)
  return require('visual-multi.session').get(buf ~= 0 and buf or nil) ~= nil
end

--- @param buf? integer
--- @return table
function M.status(buf)
  return require('visual-multi.status').get(buf)
end

return M
