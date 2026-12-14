-- require('visual-multi').status()

local api = vim.api

local M = {}

function M.get(buf)
  buf = (buf == nil or buf == 0) and api.nvim_get_current_buf() or buf
  local s = require('visual-multi.session').get(buf)
  if not s then
    return { active = false }
  end
  local search = require('visual-multi.search')
  local out = {
    active = true,
    patterns = vim.deepcopy(s.patterns),
    single = s.single,
    mappings = s.mappings,
    case = s.case,
    total = #search.matches(s),
  }
  if buf ~= api.nvim_get_current_buf() then
    out.mode = 'cursor'
    out.count = #api.nvim_buf_get_extmarks(buf, require('visual-multi.util').ns.cursors, 0, -1, {}) + 1
    out.index = 1
    out.regions = {}
    return out
  end
  local mode = api.nvim_get_mode().mode
  local c = mode:sub(1, 1)
  if c == 'i' or c == 'R' then
    out.mode = 'insert'
  elseif require('visual-multi.util').visual_mode() then
    out.mode = 'extend'
  else
    out.mode = 'cursor'
  end
  local list, index = require('visual-multi.regions').read()
  out.count = #list
  out.index = index
  out.regions = vim.tbl_map(function(r)
    return { lnum = r.srow, col = r.scol, end_lnum = r.erow, end_col = r.ecol, text = r.text }
  end, list)
  return out
end

return M
