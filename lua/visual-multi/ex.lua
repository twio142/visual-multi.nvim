-- :VM* user commands.

local api = vim.api
local util = require('visual-multi.util')

local M = {}

local function clear()
  local session = require('visual-multi.session')
  local buf = api.nvim_get_current_buf()
  if session.get(buf) then
    session.stop(buf)
  end
  for _, name in ipairs({ 'parked', 'matches', 'order' }) do
    api.nvim_buf_clear_namespace(buf, util.ns[name], 0, -1)
  end
end

local function debug()
  local covered = require('visual-multi.session').covered
  if #covered == 0 then
    print('visual-multi: no buffer mappings covered at the last session start')
    return
  end
  local lines = { 'visual-multi: buffer mappings covered during the session (restored when it ends):' }
  for _, c in ipairs(covered) do
    lines[#lines + 1] = ('  %s  %s'):format(c[1], c[2])
  end
  print(table.concat(lines, '\n'))
end

local function open_log()
  local log = require('visual-multi.log')
  if not log.on then
    util.warn('the debug log is off; call setup({ debug = true }) to turn it on')
    return
  end
  vim.cmd.split(vim.fn.fnameescape(log.path))
end

function M.install()
  api.nvim_create_user_command('VMSearch', function(ev)
    require('visual-multi.filters').vm_search(ev)
  end, { bang = true, range = true, nargs = '?', desc = 'visual-multi: select pattern matches in range' })
  api.nvim_create_user_command('VMLog', open_log, { bar = true, desc = 'visual-multi: open the debug log' })
  api.nvim_create_user_command('VMClear', clear, { bar = true, range = true, desc = 'visual-multi: end the session and clear highlights' })
  api.nvim_create_user_command('VMDebug', debug, { bar = true, range = true, desc = 'visual-multi: show buffer mappings covered by the session' })
end

return M
