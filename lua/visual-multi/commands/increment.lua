-- g<C-a>, g<C-x> (progressive) and \\<C-a>, \\<C-x> (with nrformats+=alpha) at every region.

local api = vim.api
local util = require('visual-multi.util')
local session = require('visual-multi.session')

local M = {}

local tmp_ns = api.nvim_create_namespace('visual-multi.tmp')

--- Runs `amount(i)` CTRL-A (or CTRL-X) at the start of each region i, bottom-up.
local function run(decrease, amount, alpha, opts)
  if util.cascading() or not session.get() then
    return
  end
  local regions = require('visual-multi.regions')
  local list, index = regions.read()
  util.exit_visual()
  local count = util.count(opts)
  local buf = api.nvim_get_current_buf()
  local nf = vim.bo.nrformats
  if alpha then
    vim.bo.nrformats = nf .. ',alpha'
  end
  local key = decrease and '\24' or '\1'
  local marks = {}
  for i, r in ipairs(list) do
    marks[i] = api.nvim_buf_set_extmark(buf, tmp_ns, r.srow - 1, r.scol, {})
  end
  session.busy(buf, function()
    for i = #list, 1, -1 do
      local p = api.nvim_buf_get_extmark_by_id(buf, tmp_ns, marks[i], {})
      api.nvim_win_set_cursor(0, { p[1] + 1, p[2] })
      vim.cmd('normal! ' .. amount(i, count) .. key)
    end
  end)
  vim.bo.nrformats = nf
  local p = api.nvim_buf_get_extmark_by_id(buf, tmp_ns, marks[index], {})
  api.nvim_buf_clear_namespace(buf, tmp_ns, 0, -1)
  api.nvim_win_set_cursor(0, { p[1] + 1, p[2] })
  session.after_change(buf)
end

local function progressive(i, count)
  return i * count
end

local function flat(_, count)
  return count
end

function M.g_increase(opts)
  run(false, progressive, false, opts)
end

function M.g_decrease(opts)
  run(true, progressive, false, opts)
end

function M.alpha_increase(opts)
  run(false, flat, true, opts)
end

function M.alpha_decrease(opts)
  run(true, flat, true, opts)
end

return M
