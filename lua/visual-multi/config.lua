-- Defaults, merge and validation of setup() options.

local M = {}

M.defaults = {
  leader = [[\\]],
  default_mappings = true,
  mouse_mappings = false,
  maps = {},
  case_conversion_prefix = '<leader>C',
  custom_remaps = {},
  custom_noremaps = {},
  custom_motions = {},
  case_setting = '',
  silent_exit = false,
  quit_after_leaving_insert_mode = false,
  add_cursor_at_pos_no_mappings = false,
  show_warnings = true,
  skip_shorter_lines = true,
  skip_empty_lines = false,
  reselect_first = false,
  single_mode_maps = true,
  single_mode_auto_reset = true,
  single_mode_reset_on_switch = false,
  filesize_limit = 0,
  debug = false,
}

--- The current configuration. Replaced by every setup() call.
M.options = vim.deepcopy(M.defaults)

local CASES = { [''] = true, smart = true, sensitive = true, ignore = true }

--- Normalizes `leader` to { default, visual, buffer }.
local function leaders(leader)
  if type(leader) == 'string' then
    return { default = leader, visual = leader, buffer = leader }
  end
  local base = M.defaults.leader
  return {
    default = leader.default or base,
    visual = leader.visual or leader.default or base,
    buffer = leader.buffer or leader.default or base,
  }
end

--- Merges `opts` over the defaults and validates them.
--- @param opts table|nil
--- @param known_actions table<string, true> action names accepted in `maps`
--- @return table options, string[] problems
function M.build(opts, known_actions)
  opts = opts or {}
  local problems = {}
  local out = vim.deepcopy(M.defaults)

  local unknown = {}
  for k, v in pairs(opts) do
    if M.defaults[k] == nil then
      unknown[#unknown + 1] = tostring(k)
    elseif type(M.defaults[k]) == 'table' and type(v) == 'table' then
      out[k] = vim.deepcopy(v)
    elseif k == 'leader' and type(v) == 'table' then
      out[k] = vim.deepcopy(v)
    elseif type(v) ~= type(M.defaults[k]) then
      problems[#problems + 1] = ('option %s should be a %s'):format(k, type(M.defaults[k]))
    else
      out[k] = v
    end
  end
  table.sort(unknown)
  if #unknown > 0 then
    table.insert(problems, 1, 'unknown option(s): ' .. table.concat(unknown, ', '))
  end

  local bad_maps = {}
  for name, key in pairs(out.maps) do
    if not known_actions[name] then
      bad_maps[#bad_maps + 1] = ('%q'):format(name)
      out.maps[name] = nil
    elseif key ~= false and type(key) ~= 'string' then
      problems[#problems + 1] = ('maps.%s should be a key or false'):format(name)
      out.maps[name] = nil
    end
  end
  table.sort(bad_maps)
  if #bad_maps > 0 then
    problems[#problems + 1] = 'unknown action name(s) in maps: ' .. table.concat(bad_maps, ', ')
  end

  if not CASES[out.case_setting] then
    problems[#problems + 1] = ('case_setting %q is not one of smart, sensitive, ignore'):format(out.case_setting)
    out.case_setting = ''
  end

  out.leader = leaders(out.leader)
  return out, problems
end

return M
