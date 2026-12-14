-- require('visual-multi').actions: one function per action in keymaps.lua.
-- Actions without an implementation yet are stubs that do nothing.

local A = {}

for name in pairs(require('visual-multi.keymaps').names()) do
  A[name] = function() end
end

-- Modules are loaded when an action first runs, so requiring the plugin stays cheap.
local function lazy(mod, fn, ...)
  local args = { ... }
  return function(opts)
    local m = require(mod)
    local call = vim.list_extend(vim.deepcopy(args), { opts })
    return m[fn](unpack(call, 1, #args + 1))
  end
end

local search, cursors, modes, inc = 'visual-multi.search', 'visual-multi.cursors', 'visual-multi.modes', 'visual-multi.commands.increment'

A.find_under = lazy(search, 'find_under')
A.find_subword_under = lazy(search, 'find_subword_under')
A.find_next = lazy(search, 'find', 1)
A.find_prev = lazy(search, 'find', -1)
A.goto_next = lazy(search, 'goto_region', 1)
A.goto_prev = lazy(search, 'goto_region', -1)
A.skip_region = lazy(search, 'skip_region')
A.remove_region = lazy(search, 'remove_region')
A.remove_last_region = lazy(search, 'remove_last_region')
A.select_all = lazy(search, 'select_all')
A.visual_all = lazy(search, 'visual_all')
A.start_regex_search = lazy(search, 'start_regex_search')
A.visual_add = lazy(search, 'visual_add')
A.case_setting = lazy(search, 'case_setting')
A.toggle_whole_word = lazy(search, 'toggle_whole_word')

A.add_cursor_down = lazy(cursors, 'add_cursor_vertical', 1)
A.add_cursor_up = lazy(cursors, 'add_cursor_vertical', -1)
A.add_cursor_at_pos = lazy(cursors, 'add_cursor_at_pos')
A.mouse_word = lazy(cursors, 'mouse_word')
A.mouse_column = lazy(cursors, 'mouse_column')

A.exit = lazy(modes, 'exit')
A.switch_mode = lazy(modes, 'switch_mode')
A.toggle_mappings = lazy(modes, 'toggle_mappings')
A.toggle_single_region = lazy(modes, 'toggle_single_region')
A.insert_paste = lazy(modes, 'insert_paste')

A.g_increase = lazy(inc, 'g_increase')
A.g_decrease = lazy(inc, 'g_decrease')
A.alpha_increase = lazy(inc, 'alpha_increase')
A.alpha_decrease = lazy(inc, 'alpha_decrease')

-- With setup({ debug = true }), every action logs its call, the regions after it, and any error.
local log = require('visual-multi.log')
for name, fn in pairs(A) do
  A[name] = function(opts)
    if not log.on then
      return fn(opts)
    end
    log.log('action', '%s opts=%s count=%d  before: %s', name, opts or {}, vim.v.count, log.state())
    local res = { xpcall(fn, debug.traceback, opts) }
    if not res[1] then
      log.log('ERROR', '%s: %s', name, res[2])
      error(res[2], 0)
    end
    log.log('action', '%s done  after: %s', name, log.state())
    return unpack(res, 2, table.maxn(res))
  end
end

return A
