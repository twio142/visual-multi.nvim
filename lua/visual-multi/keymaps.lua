-- Every action and its default keymap. The single source for keymaps and require('visual-multi').actions.
--
-- Fields:
--   name   action name (also the key in `maps`)
--   key    default key; '<leader>' is replaced with the VM leader for the scope; nil: unbound
--   modes  for permanent and insert maps; session maps default to { 'n', 'x' }
--   scope  'permanent' (global), 'session' (buffer-local during a session), 'insert' (buffer-local, Insert mode)
--   only   session maps: nil (both modes), 'cursor' (Normal mode) or 'extend' (Visual mode)
--   mouse  permanent maps that need mouse_mappings = true
--   desc   keymap description

local M = {}

local function P(name, key, mode, desc, extra)
  return vim.tbl_extend('force', { name = name, key = key, modes = { mode }, scope = 'permanent', desc = desc }, extra or {})
end

local function S(name, key, desc, only)
  return { name = name, key = key, scope = 'session', only = only, desc = desc }
end

local function I(name, key, desc)
  return { name = name, key = key, modes = { 'i' }, scope = 'insert', desc = desc }
end

M.list = {
  -- Permanent
  P('find_under', '<C-n>', 'n', 'Find word under cursor'),
  P('find_subword_under', '<C-n>', 'x', 'Find selected text'),
  P('select_all', '<leader>A', 'n', 'Select all occurrences of word'),
  P('start_regex_search', '<leader>/', 'n', 'Select next regex match'),
  P('add_cursor_at_pos', '<leader>\\', 'n', 'Add cursor at position'),
  P('add_cursor_by_motion', nil, 'n', 'Add cursor by motion'),
  P('add_cursor_down', '<C-Down>', 'n', 'Add cursor down'),
  P('add_cursor_up', '<C-Up>', 'n', 'Add cursor up'),
  P('reselect_last', '<leader>gS', 'n', 'Reselect last regions'),
  P('visual_all', '<leader>A', 'x', 'Select all occurrences of selected text'),
  P('visual_regex', '<leader>/', 'x', 'Select regex matches in selection'),
  P('visual_find', '<leader>f', 'x', 'Find @/ in selection'),
  P('visual_cursors', '<leader>c', 'x', 'Cursors on selected lines'),
  P('visual_add', '<leader>a', 'x', 'Add selection as region'),
  P('mouse_word', '<C-RightMouse>', 'n', 'Select word at mouse', { mouse = true }),
  P('mouse_column', '<M-C-RightMouse>', 'n', 'Cursors in column down to mouse', { mouse = true }),

  -- Session
  S('exit', '<Esc>', 'Exit Visual-Multi'),
  S('switch_mode', 'v', 'Switch cursor/extend mode'),
  S('toggle_single_region', '<leader><CR>', 'Toggle Single Region mode'),
  S('toggle_follow', '<leader>=', "Toggle 'follow' (motions move all cursors)", 'cursor'),
  S('toggle_mappings', '<leader><Space>', 'Toggle Visual-Multi mappings'),
  S('find_next', 'n', 'Find next match'),
  S('find_prev', 'N', 'Find previous match'),
  -- nowait: ]x / [x mappings (]d, ]q, ...) would otherwise delay them by 'timeoutlen'.
  vim.tbl_extend('force', S('goto_next', ']', 'Go to next region'), { nowait = true }),
  vim.tbl_extend('force', S('goto_prev', '[', 'Go to previous region'), { nowait = true }),
  S('skip_region', 'q', 'Skip region'),
  S('remove_region', 'Q', 'Remove region'),
  S('remove_last_region', '<leader>q', 'Remove last region'),
  S('remove_every_n_regions', '<leader>R', 'Remove every nth region'),
  S('select_operator', 's', 'Select text object at every region'),
  S('find_operator', 'm', 'Select matches in text object'),
  S('slash_search', '/', 'Search on each region\'s line'),
  S('find_char', 'f', 'Find character on each line'),
  S('find_char_back', 'F', 'Find character backward on each line'),
  S('till_char', 't', 'Till character on each line'),
  S('till_char_back', 'T', 'Till character backward on each line'),
  S('toggle_whole_word', '<leader>w', 'Toggle whole word'),
  S('case_lower', '<leader>Cu', 'Case: lower'),
  S('case_upper', '<leader>CU', 'Case: UPPER'),
  S('case_capitalize', '<leader>CC', 'Case: Capitalize'),
  S('case_title', '<leader>Ct', 'Case: Title Case'),
  S('case_camel', '<leader>Cc', 'Case: camelCase'),
  S('case_pascal', '<leader>CP', 'Case: PascalCase'),
  S('case_snake', '<leader>Cs', 'Case: snake_case'),
  S('case_snake_upper', '<leader>CS', 'Case: SNAKE_UPPER'),
  S('case_dash', '<leader>C-', 'Case: dash-case'),
  S('case_dot', '<leader>C.', 'Case: dot.case'),
  S('case_space', '<leader>C<Space>', 'Case: space case'),
  S('one_per_line', '<leader>L', 'One region per line'),
  S('filter_regions', '<leader>f', 'Keep regions matching pattern'),
  S('merge_regions', '<leader>m', 'Merge overlapping regions'),
  S('transpose', '<leader>t', 'Transpose region texts'),
  S('rotate', nil, 'Rotate region texts'),
  S('duplicate', '<leader>d', 'Duplicate selections', 'extend'),
  S('align', '<leader>a', 'Align cursors', 'cursor'),
  S('align_char', '<leader><', 'Align by character', 'cursor'),
  S('align_regex', '<leader>>', 'Align by regex', 'cursor'),
  S('split_regions', '<leader>s', 'Split selections at pattern', 'extend'),
  S('transform_regions', '<leader>e', 'Transform regions with expression', 'extend'),
  S('numbers', '<leader>N', 'Prepend numbers'),
  S('numbers_append', '<leader>n', 'Append numbers'),
  S('zero_numbers', '<leader>0N', 'Prepend numbers from 0'),
  S('zero_numbers_append', '<leader>0n', 'Append numbers from 0'),
  S('shrink', '<leader>-', 'Shrink regions'),
  S('enlarge', '<leader>+', 'Enlarge regions'),
  S('move_left', '<M-S-Left>', 'Move selected text left', 'extend'),
  S('move_right', '<M-S-Right>', 'Move selected text right', 'extend'),
  S('replace_pattern', 'R', 'Replace pattern in regions', 'extend'),
  -- An expression mapping returning 'c', so native multicursor replays the whole change.
  vim.tbl_extend('force', S('smart_case_change', 'gc', 'Change, keeping case', 'extend'), { expr = true }),
  -- An expression mapping returning ':<C-u>', so native multicursor replays it at every cursor.
  vim.tbl_extend('force', S('command_line', ':', 'Command line (without the visual range)', 'extend'), { expr = true }),
  S('insert_line_start', 'I', 'Insert at line start', 'extend'),
  S('insert_line_end', 'A', 'Insert at line end', 'extend'),
  S('select_cursor_down', '<M-C-Down>', 'Add selection down'),
  S('select_cursor_up', '<M-C-Up>', 'Add selection up'),
  S('g_increase', 'g<C-a>', 'Progressive increase'),
  S('g_decrease', 'g<C-x>', 'Progressive decrease'),
  S('alpha_increase', '<leader><C-a>', 'Increase letters too'),
  S('alpha_decrease', '<leader><C-x>', 'Decrease letters too'),
  S('run', '<leader>z', 'Run normal command at regions'),
  S('run_last', '<leader>Z', 'Run last normal command'),
  S('run_ex', '<leader>x', 'Run Ex command at regions'),
  S('run_last_ex', '<leader>X', 'Run last Ex command'),
  S('run_macro', '<leader>@', 'Run macro at regions'),
  S('run_dot', '<leader>.', 'Run dot at regions'),
  -- In a session, these permanent Normal-mode commands also work from extend mode,
  -- shadowing the Visual-mode commands on the same keys.
  S('select_all', '<leader>A', 'Select all occurrences', 'extend'),
  S('start_regex_search', '<leader>/', 'Select next regex match', 'extend'),

  -- Insert mode
  I('insert_next', '<Tab>', 'Next cursor (Single Region mode)'),
  I('insert_prev', '<S-Tab>', 'Previous cursor (Single Region mode)'),
  I('insert_paste', '<C-v>', 'Paste at every cursor'),
}

--- Every action name.
--- @return table<string, true>
function M.names()
  local out = {}
  for _, e in ipairs(M.list) do
    out[e.name] = true
  end
  return out
end

--- A callback that looks up the action when it runs, so replacing an action takes effect.
function M.callback(name)
  return function()
    require('visual-multi').actions[name]()
  end
end

--- The key for entry `e` with the configured leader, or nil when it is not mapped.
--- @param e table entry of M.list
--- @param leader string
function M.key_for(e, leader)
  local opts = require('visual-multi.config').options
  local key = e.key
  local user = opts.maps[e.name]
  if user ~= nil then
    if user == false or user == '' then
      return nil
    end
    return user
  end
  if not key then
    return nil
  end
  if e.scope == 'permanent' then
    if e.mouse and not opts.mouse_mappings then
      return nil
    end
    if not opts.default_mappings and e.name ~= 'find_under' then
      return nil
    end
  end
  -- The case conversions are on case_conversion_prefix + their letter ('' unmaps them).
  if e.name:find('^case_') and key:find('^<leader>C') then
    local prefix = opts.case_conversion_prefix
    if prefix == '' then
      return nil
    end
    key = prefix .. key:sub(#'<leader>C' + 1)
  end
  return (key:gsub('<leader>', function() return leader end))
end

local installed = {} -- { mode, lhs } of the permanent maps

--- The buffer-local mapping on lhs that VM did not make (maparg() dict), or nil.
local function buffer_map(buf, mode, lhs)
  local m
  vim.api.nvim_buf_call(buf, function()
    m = vim.fn.maparg(lhs, mode, false, true)
  end)
  if type(m) == 'table' and m.buffer == 1 and not (m.desc and m.desc:find('^VM: ')) then
    return m
  end
end

--- Sets a session map in s.buf. A buffer mapping already on the key is saved first and
--- comes back when the session map is removed (restore()).
local function set_map(s, m)
  local key = m[1] .. ' ' .. m[2]
  local old = buffer_map(s.buf, m[1], m[2])
  if old and not s.covered[key] then
    s.covered[key] = old
  end
  vim.keymap.set(m[1], m[2], m[3], vim.tbl_extend('force', m[4], { buffer = s.buf }))
  s.maps[#s.maps + 1] = { m[1], m[2], m[5] }
end

--- Removes session map { mode, lhs } from s.buf and puts back the mapping it covered.
local function del_map(s, mode, lhs)
  pcall(vim.keymap.del, mode, lhs, { buffer = s.buf })
  local key = mode .. ' ' .. lhs
  local old = s.covered[key]
  if old then
    s.covered[key] = nil
    vim.api.nvim_buf_call(s.buf, function()
      pcall(vim.fn.mapset, old)
    end)
  end
end

--- Session keymaps, as { mode, lhs, rhs or callback, opts }.
local function session_maps(s, insert_only)
  local opts = require('visual-multi.config').options
  local leader = opts.leader.buffer
  local out = {}
  for _, e in ipairs(M.list) do
    local modes
    if e.scope == 'session' and not insert_only then
      modes = e.only == 'cursor' and { 'n' } or e.only == 'extend' and { 'x' } or { 'n', 'x' }
    elseif e.scope == 'insert' then
      local tab = e.name == 'insert_next' or e.name == 'insert_prev'
      if not tab or (s.single and opts.single_mode_maps) then
        modes = e.modes
      end
    end
    if modes and (not insert_only or e.scope == 'insert') then
      local lhs = M.key_for(e, leader)
      if lhs then
        for _, mode in ipairs(modes) do
          local rhs, o = M.callback(e.name), { desc = 'VM: ' .. e.desc, nowait = e.nowait }
          if e.expr then
            local name = e.name
            rhs = function()
              return require('visual-multi').actions[name]({ expr = true })
            end
            o.expr = true
          end
          out[#out + 1] = { mode, lhs, rhs, o, e.name }
        end
      end
    end
  end
  if not insert_only then
    for lhs, rhs in pairs(opts.custom_remaps) do
      out[#out + 1] = { 'n', lhs, rhs, { remap = true, desc = 'VM: remap' } }
      out[#out + 1] = { 'x', lhs, rhs, { remap = true, desc = 'VM: remap' } }
    end
    for lhs, rhs in pairs(opts.custom_noremaps) do
      out[#out + 1] = { 'n', lhs, rhs, { desc = 'VM: noremap' } }
    end
    for lhs, rhs in pairs(opts.custom_motions) do
      out[#out + 1] = { 'n', lhs, rhs, { desc = 'VM: motion' } }
      out[#out + 1] = { 'x', lhs, rhs, { desc = 'VM: motion' } }
    end
    -- Visual % from matchit (loaded by default) ends with `` to the '' mark. Marks are not
    -- kept per cursor, so every cursor jumps to the same place and they all merge.
    if not opts.custom_remaps['%'] and not opts.custom_motions['%'] then
      out[#out + 1] = { 'x', '%', '%', { desc = 'VM: built-in %' } }
    end
  end
  return out
end

--- Installs the buffer keymaps of session s. Buffer mappings on the same keys (from other
--- plugins or ftplugins) are covered for the session and restored when it ends.
--- @param keep? table<string, true> action names to leave out (already installed)
function M.install_session(s, keep)
  s.covered = s.covered or {}
  for _, m in ipairs(session_maps(s)) do
    if not (keep and m[5] and keep[m[5]]) then
      set_map(s, m)
    end
  end
  local covered = {}
  for k, old in pairs(s.covered) do
    covered[#covered + 1] = { k, old.desc or old.rhs or '<Lua callback>' }
  end
  table.sort(covered, function(a, b) return a[1] < b[1] end)
  require('visual-multi.session').covered = covered
  require('visual-multi.log').log('keymaps', 'installed %d buffer map(s) in b%d, covering %d: %s', #s.maps, s.buf, #covered, covered)
end

--- Removes the session keymaps of s, except the actions named in keep, and restores the
--- buffer mappings they covered.
--- @param keep? table<string, true>
function M.uninstall_session(s, keep)
  local left = {}
  s.covered = s.covered or {}
  for _, m in ipairs(s.maps) do
    if keep and m[3] and keep[m[3]] then
      left[#left + 1] = m
    elseif vim.api.nvim_buf_is_valid(s.buf) then
      del_map(s, m[1], m[2])
    end
  end
  s.maps = left
  require('visual-multi.log').log('keymaps', 'removed buffer maps in b%d, %d kept', s.buf, #left)
end

--- Reinstalls the Insert-mode keymaps of s (they depend on Single Region mode).
function M.refresh_insert(s)
  if s.no_maps or not s.mappings then
    return
  end
  local left = {}
  s.covered = s.covered or {}
  for _, m in ipairs(s.maps) do
    if m[1] == 'i' then
      del_map(s, m[1], m[2])
    else
      left[#left + 1] = m
    end
  end
  s.maps = left
  for _, m in ipairs(session_maps(s, true)) do
    set_map(s, m)
  end
end

--- (Re)installs the permanent keymaps.
function M.install_permanent()
  for _, m in ipairs(installed) do
    pcall(vim.keymap.del, m[1], m[2])
  end
  installed = {}
  local leader = require('visual-multi.config').options.leader
  for _, e in ipairs(M.list) do
    if e.scope == 'permanent' then
      for _, mode in ipairs(e.modes) do
        local lhs = M.key_for(e, mode == 'x' and leader.visual or leader.default)
        if lhs then
          vim.keymap.set(mode, lhs, M.callback(e.name), { desc = 'VM: ' .. e.desc })
          installed[#installed + 1] = { mode, lhs }
        end
      end
    end
  end
end

return M
