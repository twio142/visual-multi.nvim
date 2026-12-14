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
  local conflicts = require('visual-multi.session').conflicts
  if #conflicts == 0 then
    print('visual-multi: no keymap conflicts at the last session start')
    return
  end
  local lines = { 'visual-multi: buffer mappings kept, VM keys skipped:' }
  for _, c in ipairs(conflicts) do
    lines[#lines + 1] = ('  %s  %s'):format(c[1], c[2])
  end
  print(table.concat(lines, '\n'))
end

function M.install()
  api.nvim_create_user_command('VMClear', clear, { bar = true, range = true, desc = 'visual-multi: end the session and clear highlights' })
  api.nvim_create_user_command('VMDebug', debug, { bar = true, range = true, desc = 'visual-multi: show keymap conflicts' })
end

return M
