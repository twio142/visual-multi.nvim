-- require('visual-multi').actions: one function per action in keymaps.lua.
-- Actions without an implementation yet are stubs that do nothing.

local A = {}

for name in pairs(require('visual-multi.keymaps').names()) do
  A[name] = function() end
end

return A
