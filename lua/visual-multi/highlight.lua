-- Highlights pattern matches that are not selected, in the visible lines, with Search.

local api = vim.api
local util = require('visual-multi.util')

local M = {}

function M.refresh(buf)
  buf = buf or api.nvim_get_current_buf()
  if not api.nvim_buf_is_valid(buf) then
    return
  end
  api.nvim_buf_clear_namespace(buf, util.ns.matches, 0, -1)
  local s = require('visual-multi.session').get(buf)
  if not s or #s.patterns == 0 or buf ~= api.nvim_get_current_buf() then
    return
  end
  local first, last = vim.fn.line('w0'), vim.fn.line('w$')
  local selected = {}
  for _, r in ipairs(require('visual-multi.regions').read()) do
    selected[util.key({ r.srow, r.scol })] = true
  end
  for _, m in ipairs(require('visual-multi.search').matches(s, first, last)) do
    if not selected[util.key({ m.srow, m.scol })] then
      pcall(api.nvim_buf_set_extmark, buf, util.ns.matches, m.srow - 1, m.scol, {
        end_row = m.erow - 1,
        end_col = m.ecol,
        hl_group = 'Search',
        priority = 150,
      })
    end
  end
end

return M
