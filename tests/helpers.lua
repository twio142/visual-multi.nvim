-- Helpers for driving an embedded Neovim child in tests.
--
-- Conventions used by every assertion:
--   rows are 1-based, columns are 0-based byte offsets (like nvim_win_get_cursor).
--   a cursor is { row, col }; a region is { row, col, text }.

local H = {}

H.root = vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p'))))

--- Default VM leader: two backslashes.
H.L = '\\\\'

--- Which implementation the tests drive:
---   v2 (default): the Lua rewrite, require('visual-multi').
---   v1: the Vimscript plugin, through an adapter (see V1_* below). Used to check that test
---       expectations match how v1 behaves. v1 is not in this branch: VM_V1 must point to a
---       checkout of the master branch.
H.backend = os.getenv('VM_BACKEND') or 'v2'
H.v2 = H.backend == 'v2'
assert(H.backend == 'v1' or H.backend == 'v2', 'VM_BACKEND must be v1 or v2')
if not H.v2 then
  local dir = os.getenv('VM_V1')
  assert(dir and vim.uv.fs_stat(dir .. '/plugin/visual-multi.vim'),
    'VM_BACKEND=v1 needs VM_V1 set to a checkout of the master branch (v1)')
  H.v1_root = vim.fs.normalize(vim.fn.fnamemodify(dir, ':p'))
end

local children = {}

local function deep_eq(a, b)
  return vim.deep_equal(a, b)
end

function H.eq(actual, expected, msg)
  if not deep_eq(actual, expected) then
    error(('%sexpected:\n%s\nactual:\n%s'):format(msg and (msg .. '\n') or '', vim.inspect(expected), vim.inspect(actual)), 2)
  end
end

function H.neq(actual, unexpected, msg)
  if deep_eq(actual, unexpected) then
    error(('%sdid not expect:\n%s'):format(msg and (msg .. '\n') or '', vim.inspect(unexpected)), 2)
  end
end

function H.truthy(v, msg)
  if not v then
    error(msg or ('expected a truthy value, got ' .. vim.inspect(v)), 2)
  end
end

--- Code run in the child before setup(): records notifications.
local CHILD_INIT = [[
  _G.__notes = {}
  vim.notify = function(msg, level) table.insert(_G.__notes, { msg = msg, level = level }) end
  vim.o.shortmess = vim.o.shortmess .. 'I'
  vim.o.swapfile = false
]]

--- Reads the child's multicursor state. Runs inside the child.
local STATE = [[
  local api = vim.api
  local ns = api.nvim_create_namespace('nvim.multicursor')
  local vns = api.nvim_create_namespace('nvim.multicursor.visual')
  local mode = api.nvim_get_mode().mode
  local cur = api.nvim_win_get_cursor(0)
  local function sort_pos(list)
    table.sort(list, function(a, b) return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2]) end)
    local out, prev = {}, nil
    for _, p in ipairs(list) do
      local key = p[1] .. ':' .. p[2] .. ':' .. (p[3] or '')
      if key ~= prev then out[#out + 1] = p end
      prev = key
    end
    return out
  end
  local cursors = { { cur[1], cur[2] } }
  for _, m in ipairs(api.nvim_buf_get_extmarks(0, ns, 0, -1, {})) do
    cursors[#cursors + 1] = { m[2] + 1, m[3] }
  end
  local regions = {}
  local vmode = mode:sub(1, 1)
  if vmode == 'v' or vmode == 'V' or vmode == '\22' then
    local p1, p2 = vim.fn.getpos('v'), vim.fn.getpos('.')
    local segs = vim.fn.getregionpos(p1, p2, { type = vmode, eol = true })
    if vmode == '\22' then
      for _, s in ipairs(segs) do
        local text = table.concat(vim.fn.getregion(s[1], s[2], { type = 'v' }), '\n')
        regions[#regions + 1] = { s[1][2], s[1][3] - 1, text }
      end
    else
      local text = table.concat(vim.fn.getregion(p1, p2, { type = vmode }), '\n')
      regions[#regions + 1] = { segs[1][1][2], vmode == 'V' and 0 or segs[1][1][3] - 1, text }
    end
    for _, m in ipairs(api.nvim_buf_get_extmarks(0, vns, 0, -1, { details = true })) do
      local d = m[4]
      local er, ec = d.end_row or m[2], d.end_col or m[3]
      local last = api.nvim_buf_get_lines(0, er, er + 1, false)[1] or ''
      ec = math.min(ec, #last)
      local ok, lines = pcall(api.nvim_buf_get_text, 0, m[2], m[3], er, ec, {})
      regions[#regions + 1] = { m[2] + 1, m[3], ok and table.concat(lines, '\n') or '<error>' }
    end
  end
  local active, status = false, nil
  local ok, vm = pcall(require, 'visual-multi')
  if ok and type(vm) == 'table' then
    if vm.is_active then active = vm.is_active() end
    if vm.status then status = vm.status() end
  end
  return {
    lines = api.nvim_buf_get_lines(0, 0, -1, false),
    mode = mode,
    primary = { cur[1], cur[2] },
    cursors = sort_pos(cursors),
    regions = sort_pos(regions),
    active = active,
    status = status,
  }
]]

--- v1 adapter: translates setup() options to g:VM_* and loads the Vimscript plugin.
local V1_SETUP = [[
  local opts = ...
  local function dict(t)
    if type(t) ~= 'table' or next(t) == nil then return vim.empty_dict() end
    return t
  end
  local plain = {
    leader = 'VM_leader', case_setting = 'VM_case_setting', filesize_limit = 'VM_filesize_limit',
  }
  local dicts = {
    custom_remaps = 'VM_custom_remaps', custom_noremaps = 'VM_custom_noremaps', custom_motions = 'VM_custom_motions',
  }
  local bools = {
    'default_mappings', 'mouse_mappings', 'silent_exit', 'quit_after_leaving_insert_mode',
    'add_cursor_at_pos_no_mappings', 'show_warnings', 'skip_shorter_lines',
    'skip_empty_lines', 'reselect_first', 'single_mode_maps', 'single_mode_auto_reset',
  }
  for k, g in pairs(plain) do
    if opts[k] ~= nil then vim.g[g] = opts[k] end
  end
  for k, g in pairs(dicts) do
    if opts[k] ~= nil then vim.g[g] = dict(opts[k]) end
  end
  for _, k in ipairs(bools) do
    if opts[k] ~= nil then vim.g['VM_' .. k] = opts[k] and 1 or 0 end
  end
  if opts.maps then
    local maps = {}
    -- v2 names are snake_case ('add_cursor_by_motion'); v1 names are 'Add Cursor By Motion'.
    for name, key in pairs(opts.maps) do
      local v1name = name:gsub('_', ' '):gsub('(%a)(%w*)', function(a, b) return a:upper() .. b end)
      maps[v1name] = key or ''
    end
    vim.g.VM_maps = dict(maps)
  end
  if vim.g.loaded_visual_multi == nil then
    vim.cmd('runtime plugin/visual-multi.vim')
  end
]]

--- v1 adapter: reads regions and status from b:VM_Selection, in the same shape as STATE.
--- VM's extend mode is Normal mode in v1; it is reported as mode 'v' to match v2.
local V1_STATE = [[
  local api = vim.api
  local mode = api.nvim_get_mode().mode
  local cur = api.nvim_win_get_cursor(0)
  local function sort_pos(list)
    table.sort(list, function(a, b) return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2]) end)
    local out, prev = {}, nil
    for _, p in ipairs(list) do
      local key = p[1] .. ':' .. p[2] .. ':' .. (p[3] or '')
      if key ~= prev then out[#out + 1] = p end
      prev = key
    end
    return out
  end
  local ev = vim.fn.eval
  local active = ev('!empty(get(b:, "VM_Selection", {})) && !empty(get(b:VM_Selection, "Regions", []))') == 1
  local extend = active and ev('g:Vm.extend_mode') == 1
  local cursors, regions, info = { { cur[1], cur[2] } }, {}, {}
  local status = { active = false }
  if active then
    for _, r in ipairs(ev('map(copy(b:VM_Selection.Regions), {_, r -> [r.l, r.a, r.L, r.b, r.dir]})')) do
      local l, a, L, b, dir = r[1], r[2], r[3], r[4], r[5]
      if extend then
        local text = table.concat(vim.fn.getregion({ 0, l, a, 0 }, { 0, L, b, 0 }, { type = 'v' }), '\n')
        regions[#regions + 1] = { l, a - 1, text }
        cursors[#cursors + 1] = dir == 1 and { L, b - 1 } or { l, a - 1 }
        info[#info + 1] = { lnum = l, col = a - 1, end_lnum = L, end_col = b, text = text }
      else
        cursors[#cursors + 1] = { l, a - 1 }
        info[#info + 1] = { lnum = l, col = a - 1, end_lnum = l, end_col = a - 1, text = '' }
      end
    end
    local patterns = ev('b:VM_Selection.Vars.search')
    local total = 0
    if #patterns > 0 then
      local pat = table.concat(vim.tbl_map(function(p) return '\\(' .. p .. '\\)' end, patterns), '\\|')
      total = vim.fn.searchcount({ pattern = pat, maxcount = 0, timeout = 0, recompute = true }).total or 0
    end
    local case = (not vim.o.ignorecase) and 'sensitive' or (vim.o.smartcase and 'smart' or 'ignore')
    status = {
      active = true,
      mode = mode:sub(1, 1) == 'i' and 'insert' or (extend and 'extend' or 'cursor'),
      count = ev('len(b:VM_Selection.Regions)'),
      index = ev('b:VM_Selection.Vars.index') + 1,
      patterns = patterns,
      total = total,
      regions = info,
      single = ev('b:VM_Selection.Vars.single_region') == 1,
      mappings = ev('g:Vm.mappings_enabled') == 1,
      case = case,
    }
  end
  return {
    lines = api.nvim_buf_get_lines(0, 0, -1, false),
    mode = (extend and mode == 'n') and 'v' or mode,
    primary = { cur[1], cur[2] },
    cursors = sort_pos(cursors),
    regions = sort_pos(regions),
    active = active,
    status = status,
  }
]]

local Child = {}
Child.__index = Child

--- Starts a child Neovim.
--- @param opts? table setup() options, or { setup = false } to skip setup().
function H.child(opts)
  opts = opts or {}
  local job = vim.fn.jobstart({
    vim.v.progpath, '--embed', '--headless', '-u', 'NONE', '-i', 'NONE', '-n', '--noplugin',
    '--cmd', 'set rtp^=' .. vim.fn.fnameescape(H.root),
    '--cmd', H.v1_root and ('set rtp^=' .. vim.fn.fnameescape(H.v1_root)) or '',
  }, { rpc = true })
  assert(job > 0, 'failed to start child nvim')
  local c = setmetatable({ job = job, plugin = opts.setup ~= false }, Child)
  children[#children + 1] = c
  c:lua(CHILD_INIT)
  if opts.setup ~= false then
    local setup_opts = vim.deepcopy(opts)
    setup_opts.setup = nil
    c:setup(setup_opts)
  end
  return c
end

--- Stops all children started by the current test.
function H.cleanup()
  for _, c in ipairs(children) do
    pcall(vim.fn.jobstop, c.job)
  end
  children = {}
end

function Child:request(method, ...)
  return vim.rpcrequest(self.job, method, ...)
end

--- Runs Lua in the child and returns its result.
function Child:lua(code, ...)
  return self:request('nvim_exec_lua', code, { ... })
end

function Child:setup(opts)
  if H.v2 then
    self:lua('require("visual-multi").setup(...)', opts or {})
  else
    self:lua(V1_SETUP, opts or {})
  end
end

--- Replaces the buffer contents and puts the cursor at { row, col }.
function Child:buf(lines, cursor)
  self:lua([[
    local lines, cursor = ...
    vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
    vim.api.nvim_win_set_cursor(0, cursor or { 1, 0 })
    vim.bo.modified = false
  ]], lines, cursor)
end

--- Lets the child process typeahead, deferred events (CmdAtom) and scheduled callbacks.
function Child:settle()
  -- nvim_exec_lua is not a "fast" request: the child handles it only once it is waiting for
  -- input, i.e. after the typed keys were consumed (or while a command waits for more keys).
  for _ = 1, 3 do
    self:lua([[
      local done = false
      vim.schedule(function() done = true end)
      vim.wait(1000, function() return done end, 1)
    ]])
  end
end

--- Types keys (in <> notation) as a user would.
function Child:type(keys)
  self:request('nvim_input', keys)
  self:settle()
end

--- Sends a mouse event. row/col are 0-based screen coordinates in the current grid.
function Child:mouse(button, action, modifier, row, col)
  self:request('nvim_input_mouse', button, action, modifier, 0, row, col)
  self:settle()
end

--- Runs an Ex command directly (not typed).
function Child:cmd(cmd)
  self:request('nvim_command', cmd)
  self:settle()
end

--- Places extra native cursors through the API, then puts the primary at `primary`.
--- Triggers one harmless atom ("zz") so the plugin can notice the cursors.
--- @param positions table list of { row, col }; the last one becomes the primary.
function Child:place(positions)
  if not H.v2 and self.plugin then
    -- v1: add each position as a VM cursor; the last one added is the current region.
    self:lua([[
      for _, p in ipairs(...) do
        vim.api.nvim_win_set_cursor(0, p)
        vim.fn['vm#commands#add_cursor_at_pos'](0)
      end
    ]], positions)
    self:settle()
    return
  end
  self:lua([[
    local positions = ...
    local ns = vim.api.nvim_create_namespace('nvim.multicursor')
    for i = 1, #positions - 1 do
      local p = positions[i]
      vim.api.nvim_buf_set_extmark(0, ns, p[1] - 1, p[2], {})
    end
    vim.api.nvim_win_set_cursor(0, positions[#positions])
  ]], positions)
  self:type('zz')
end

function Child:state()
  if not H.v2 and self.plugin then
    return self:lua(V1_STATE)
  end
  return self:lua(STATE)
end

function Child:lines()
  return self:request('nvim_buf_get_lines', 0, 0, -1, false)
end

function Child:mode()
  if not H.v2 and self.plugin then
    return self:state().mode
  end
  return self:request('nvim_get_mode').mode
end

function Child:primary()
  return self:request('nvim_win_get_cursor', 0)
end

function Child:cursors()
  return self:state().cursors
end

function Child:regions()
  return self:state().regions
end

--- Region texts in buffer order.
function Child:texts()
  return vim.tbl_map(function(r) return r[3] end, self:regions())
end

function Child:status()
  if not H.v2 then
    return self:state().status
  end
  return self:lua('return require("visual-multi").status()')
end

function Child:active()
  if not H.v2 then
    return self:state().active
  end
  return self:lua('return require("visual-multi").is_active()')
end

function Child:notes()
  return self:lua('return _G.__notes')
end

--- Buffer-local mapping info for `lhs` in `mode`, or nil.
function Child:bufmap(mode, lhs)
  if not H.v2 and mode == 'x' then
    mode = 'n' -- v1's extend mode is Normal mode
  end
  local m = self:lua([[
    local m = vim.fn.maparg(...)
    if type(m) == 'table' then m.callback = nil end -- Lua functions cannot cross RPC
    return m
  ]], lhs, mode, false, true)
  if type(m) == 'table' and m.buffer == 1 then
    return m
  end
  return nil
end

--- Global mapping info for `lhs` in `mode`, or nil.
function Child:globalmap(mode, lhs)
  local m = self:lua([[
    local lhs, mode = ...
    local want = vim.fn.keytrans(vim.api.nvim_replace_termcodes(lhs, true, true, true))
    for _, k in ipairs(vim.api.nvim_get_keymap(mode)) do
      if vim.fn.keytrans(vim.api.nvim_replace_termcodes(k.lhs, true, true, true)) == want then
        k.callback = nil -- Lua functions cannot cross RPC
        return k
      end
    end
    return vim.NIL
  ]], lhs, mode)
  if m == vim.NIL then
    return nil
  end
  return m
end

function Child:expect_lines(expected)
  H.eq(self:lines(), expected, 'buffer lines')
end

function Child:expect_mode(expected)
  H.eq(self:mode(), expected, 'mode')
end

function Child:expect_cursors(expected)
  H.eq(self:cursors(), expected, 'cursors (primary included, sorted)')
end

function Child:expect_regions(expected)
  H.eq(self:regions(), expected, 'regions { row, col, text } (sorted)')
end

function Child:expect_texts(expected)
  H.eq(self:texts(), expected, 'region texts (sorted)')
end

function Child:expect_active(expected)
  H.eq(self:active(), expected, 'session active')
end

function Child:expect_primary(expected)
  H.eq(self:primary(), expected, 'primary cursor')
end

return H
