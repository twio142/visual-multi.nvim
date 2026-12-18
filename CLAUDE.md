# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This Plugin Does

vim-visual-multi v2 adds multiple cursors and selections to Neovim 0.13+, in Lua, on top of Neovim's native multicursor. Native code stores the cursors, replays commands at every cursor, and handles Insert mode, registers, undo and the display. The plugin adds the ways to create and shape regions, pattern search, and commands that act on all regions at once. Vim is not supported; the Vimscript plugin (v1) stays on the `master` branch.

A session has two modes:
- **Cursor mode**: Normal mode at every cursor
- **Extend mode**: Visual mode on every selection

Nothing happens until `require('visual-multi').setup()` is called. Default activation: `<C-n>` selects the word under the cursor, `<C-Down>`/`<C-Up>` add cursors.

## Running Tests

```sh
nvim -l tests/run.lua                 # every test
nvim -l tests/run.lua "find_spec.lua Regex search" # tests whose "<file> <describe> > <it>" contains a filter
nvim -l tests/run.lua --batch 2       # the gate tests of batches 0 to 2 (tests/batches.lua)
```

Each test starts an embedded child Neovim (`tests/helpers.lua`) and types keys into it. Spec files use the globals `describe()`, `it()`, `it_v2()` and `pending()`. Tests use the default keys, never a user's own mappings.

`VM_BACKEND=v1 VM_V1=<checkout of master> nvim -l tests/run.lua` runs the same tests against the Vimscript plugin (v1), to check that expectations match v1. `it_v2` tests (intended changes from v1) are skipped there.

## Architecture

All code is in `lua/visual-multi/`.

| File | Purpose |
|------|---------|
| `init.lua` | Entry point: `setup()`, `status()`, `is_active()`, `actions` |
| `config.lua` | Defaults, merge and validation of `setup()` options |
| `keymaps.lua` | Every action and its default key; the single source for keymaps and `actions` |
| `actions.lua` | `require('visual-multi').actions`: one function per action |
| `session.lua` | Per-buffer session: start, end, `'follow'`, buffer keymaps, noticing native cursors |
| `modes.lua` | Exit, Switch Mode, Toggle Mappings, Single Region mode |
| `regions.lua` | Reading regions in either mode; creating cursors or selections |
| `cursors.lua` | Adding cursors: down/up, at position, by motion, mouse |
| `search.lua` | Patterns, case setting, whole word; find / skip / remove / goto |
| `filters.lua` | Searching in an area, region filters, operators, Reselect Last, `:VMSearch` |
| `commands/` | Commands on all regions: align, run, increment, text (case, transpose, ...), Ex tools |
| `ex.lua` | The `:VM*` user commands |
| `highlight.lua` | The `VM*` highlight groups and unselected match highlights |
| `status.lua` | `status()` for statuslines |
| `log.lua` | Debug log (`setup({ debug = true })`, `:VMLog`) |
| `util.lua` | Shared helpers |

### Native multicursor

- Cursors are extmarks in the `nvim.multicursor` namespace; Visual selections are in `nvim.multicursor.visual`.
- `CmdAtom` fires after each user action; native then replays it at every cursor with `v:cascading` set. Plugin actions return early when `util.cascading()` is true, so they run once and act on all regions themselves.
- A session sets the buffer's `'follow'` option (motions move every cursor) and restores it at the end. Single Region mode turns it off; Add Cursor At Pos turns that mode on.
- A session also starts when cursors appear natively (`Q`, the mouse, the API).
- Session keys are buffer-local, so they win over global keys and other plugins' buffer maps; the covered maps come back when the session ends (`:VMDebug` lists them).

## Specs

`specs/v2.0/SPEC.md` (behavior), `PLAN.md` (build batches) and `RESEARCH.md` (native multicursor findings) describe the rewrite. The user's help is `doc/visual-multi.txt`.
