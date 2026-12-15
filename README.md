## vim-visual-multi

Multiple cursors and selections for Neovim. Version 2 is written in Lua on top of Neovim's native multicursor: native code stores the cursors, replays commands at every cursor, and handles Insert mode, registers, undo and the display. vim-visual-multi adds the ways to create and shape regions, searching with patterns, and commands that act on all regions at once.

Requires **Neovim 0.13+**. Vim is not supported by v2 (see [Keeping v1](#keeping-v1)).

Basic usage:

- select words with <kbd>Ctrl-N</kbd> (like `Ctrl-d` in Sublime Text/VS Code)
- create cursors vertically with <kbd>Ctrl-Down</kbd>/<kbd>Ctrl-Up</kbd>
- press <kbd>n</kbd>/<kbd>N</kbd> to get the next/previous occurrence
- press <kbd>]</kbd>/<kbd>[</kbd> to go to the next/previous region
- press <kbd>q</kbd> to skip the current occurrence and get the next one
- press <kbd>Q</kbd> to remove the current cursor/selection
- press <kbd>v</kbd> to switch between cursor mode and extend mode
- press <kbd>Esc</kbd> to end

Two modes:

- in _cursor mode_ (Normal mode) commands work as they would in Normal mode, at every cursor
- in _extend mode_ (Visual mode) commands work as they would in Visual mode, on every selection

Everything native works at every cursor: motions, operators (including those of other plugins), `.`, Insert mode with completion, undo. Additionally you can:

- run macros, Ex and Normal commands at every region
- align cursors
- transpose, rotate, sort and number regions
- convert case (`snake_case`, `camelCase`, ...)
- add patterns with regex, or from Visual mode
- filter regions by pattern

### Installation

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  'twio142/vim-visual-multi',
  init = function() vim.g.loaded_visual_multi = 1 end, -- keep v1 from loading
  config = function()
    require('visual-multi').setup({
      -- options, see :help visual-multi-options
    })
  end,
}
```

v2 does nothing until `setup()` is called. Do not give lazy.nvim `keys` for this plugin: its lazy-load stubs replace the plugin's keymaps.

Configuration is the `setup()` table; `g:VM_*` variables are not read. For example:

```lua
require('visual-multi').setup({
  leader = [[\\]],                         -- the default: two backslashes
  maps = { select_operator = 'gs' },       -- change a key by action name
  silent_exit = true,
})
```

Every keymap calls a Lua action, so you can also map them yourself:

```lua
vim.keymap.set('n', '<M-n>', require('visual-multi').actions.find_under)
```

For a statusline, `require('visual-multi').status()` returns the mode, the number of regions, the index of the current one, the patterns, and more.

### Documentation

    :help visual-multi

Moving from v1: `:help visual-multi-migration` lists the option and mapping names and what was dropped.

### Keeping v1

The Vimscript plugin (v1) is still in the repository and works with Vim 8+ and older Neovim. It loads unless `g:loaded_visual_multi` is set, and reads its `g:VM_*` variables as before. To keep using it, do not call `setup()` and do not set `g:loaded_visual_multi`.

To run the v1 tutorial:

    vim -Nu path/to/visual-multi/tutorialrc
