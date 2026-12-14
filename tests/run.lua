-- Test runner for the v2.0 Lua rewrite.
--
-- Usage: nvim -l tests/run.lua [--batch N] [filter ...]
--   filter: plain substring of "<file> <describe> > <it>". A test runs if any filter matches.
--   --batch N: adds the gate filters of batches 0 to N from tests/batches.lua.
--
-- Each spec file uses the globals describe(), it() and pending().

local tests_dir = vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p')))
package.path = tests_dir .. '/?.lua;' .. package.path

local H = require('helpers')

local filters = {}
do
  local i = 1
  while i <= #arg do
    if arg[i] == '--batch' then
      local n = assert(tonumber(arg[i + 1]), '--batch needs a number')
      local batches = require('batches')
      for b = 0, n do
        vim.list_extend(filters, (assert(batches[b + 1], 'no batch ' .. b)))
      end
      i = i + 2
    else
      filters[#filters + 1] = arg[i]
      i = i + 1
    end
  end
end

local function selected(id)
  if #filters == 0 then
    return true
  end
  for _, f in ipairs(filters) do
    if id:find(f, 1, true) then
      return true
    end
  end
  return false
end

local results = { pass = 0, fail = 0, pending = 0 }
local failures = {}
local stack = {}

local function full_name(name)
  local parts = vim.list_extend({}, stack)
  parts[#parts + 1] = name
  return table.concat(parts, ' > ')
end

local current_file

function _G.describe(name, fn)
  stack[#stack + 1] = name
  fn()
  stack[#stack] = nil
end

function _G.it(name, fn)
  local id = current_file .. ' ' .. full_name(name)
  if not selected(id) then
    return
  end
  local ok, err = xpcall(fn, debug.traceback)
  H.cleanup()
  if ok then
    results.pass = results.pass + 1
    io.stdout:write('  ok    ' .. full_name(name) .. '\n')
  else
    results.fail = results.fail + 1
    failures[#failures + 1] = { id = id, err = err }
    io.stdout:write('  FAIL  ' .. full_name(name) .. '\n')
  end
end

function _G.pending(name, reason)
  local id = current_file .. ' ' .. full_name(name)
  if not selected(id) then
    return
  end
  results.pending = results.pending + 1
  io.stdout:write('  skip  ' .. full_name(name) .. (reason and ('  (' .. reason .. ')') or '') .. '\n')
end
--- A test of an intended v2 change (native behaviour, dropped features, new API).
--- Skipped when running against v1.
function _G.it_v2(name, fn)
  if H.v2 then
    return _G.it(name, fn)
  end
  return _G.pending(name, 'v2-only')
end

io.stdout:write('backend: ' .. H.backend .. '\n')

local files = {}
for name, kind in vim.fs.dir(tests_dir) do
  if kind == 'file' and name:match('_spec%.lua$') then
    files[#files + 1] = name
  end
end
table.sort(files)

for _, name in ipairs(files) do
  current_file = name
  io.stdout:write(name .. '\n')
  local chunk, load_err = loadfile(tests_dir .. '/' .. name)
  if not chunk then
    results.fail = results.fail + 1
    failures[#failures + 1] = { id = name, err = load_err }
  else
    local ok, err = xpcall(chunk, debug.traceback)
    if not ok then
      results.fail = results.fail + 1
      failures[#failures + 1] = { id = name, err = err }
    end
  end
end

for _, f in ipairs(failures) do
  io.stdout:write(('\n--- %s\n%s\n'):format(f.id, f.err))
end
io.stdout:write(('\n%d passed, %d failed, %d pending\n'):format(results.pass, results.fail, results.pending))
os.exit(results.fail == 0 and 0 or 1)
