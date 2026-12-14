# Research: Neovim 0.13 native multicursor

Findings that the v2.0 rewrite is built on. Sources: `:help multicursor` (`runtime/doc/repeat.txt`), `:help dev-multicursor` (`runtime/doc/dev_arch.txt`), `:help CmdAtom`, `runtime/lua/vim/_core/mcursor.lua`, and experiments run against Neovim 0.13.0 driven over RPC (`nvim --embed`), so keys were processed exactly as if typed.

## The model

Native multicursor has one real cursor (the **primary**) plus extra cursor positions. You act with the primary. When each action completes, Neovim replays that action at every other cursor (the **cascade**).

- The replayed unit is an **atom**: one complete user action, captured after mappings are resolved, using the same redo buffer as `.`. Examples: `x` is captured as `dl`, an insert session as `1iXY<Esc>`, a Visual edit as `viwcQQ<Esc>`.
- Every atom fires the `CmdAtom` autocmd. `ev.data` has `type` (`excmd`, `insert`, `jump`, `mapping`, `motion`, `mouse`, `normal`, `operator`, `scroll`, `visual`), `keys`, `lhs`, `cmd`, `cmdarg`, `count`, `operator`, `reg`, `text`, `changed`, `moved`, `pos`, `undoseq`, `atoms`. `CmdAtom` is deferred, and is not fired for `:normal`, API calls, or the cascade itself.
- Replay prefers the resolved keys (RHS) over what was typed (LHS). Example: a mapping `<Cmd>cnext<CR>x` replays only `x` at each cursor.
- `v:cascading` is true while an atom is being replayed at a non-primary cursor.

## Cursor-local state

During replay, each cursor's own context is swapped in:

- Registers are per cursor. `yiw` then `P` pastes each cursor's own word. When the session ends, all cursors' yanks are joined linewise into the register. `"*` and `"+` are global.
- Marks `'<` `'>` (so `gv`), `'[` `']`, `'.`, `'^` are per cursor. The jumplist and changelist are global.
- Undo is buffer-global: one cascade is one undo step, and undo/redo itself is not cascaded.

## Built-in commands

| Key | Effect |
|---|---|
| `Q` | Toggle a cursor at the primary (`1Q` add, `2Q` remove) |
| `{Visual}Q` | A cursor on each selected line |
| `zq{motion}` / `{Visual}zq{motion}` | A cursor at every target of a motion (`zqw`, `zq*`, `zqgn`) |
| `<C-LeftMouse>` | Toggle a cursor at the click |
| `q=` | Toggle follow mode (`'follow'`, buffer-local) |
| `]C` / `[C` | Jump to next/previous cursor |
| `CTRL-L` | Clear cursors |
| `gQ` | Restore the last cleared cursors |
| `g<C-a>` | Insert an ascending counter at the cursors |

## Plugin API

The whole API is extmarks plus the event and variable above:

- Namespace `nvim.multicursor`: one extmark per extra cursor (the primary is not in it). Setting an extmark adds a cursor, deleting it removes the cursor, `nvim_buf_clear_namespace` clears all. The extmarks follow edits.
- Namespace `nvim.multicursor.visual`: each extra cursor's current selection while the primary is in Visual mode (`end_row`/`end_col` are exclusive). The primary's own selection is `getpos('v')` to the cursor.
- Namespace `nvim.multicursor.cursor`: during Visual mode, the moving end of each extra cursor's selection.
- Highlights: `MCursor` (cursors), `MCursorVisual` (selections). Kitty's multiple-cursor protocol is used when the terminal supports it.
- There is no event for a session starting or ending, no per-cursor id or data, and no way to read a cursor's registers or marks from outside the cascade.

## Experiment results

Setup unless noted: three lines `foo bar baz`, primary at row 0 col 4, extra cursors at rows 1 and 2 col 4.

### Edits and motions

| Keys | Result |
|---|---|
| `x`, `3x`, `x.`, `qqxq@q` | Replayed at every cursor |
| `ciwX<Esc>`, `iXY<Esc>`, `A!<Esc>`, `o new<Esc>` | Replayed at every cursor |
| `ciw<C-r>=1+1<CR><Esc>` | Captured as `ciw2<Esc>`, replayed |
| `"ayiw"aP` | Each cursor pastes its own word |
| `xu` | One undo reverts all cursors, cursors kept |
| `iX<Esc>`, `ciwLONGER<Esc>`, `x`, `aZ<Esc>` with 4 cursors on one line | All correct |
| `w`, `*` | Only the primary moves |
| `1q=w`, `1q=*` | All cursors move |
| `:s/bar/BAR/<CR>` | Only the primary's line changes |
| `g<C-a>` | Inserts 1, 2, 3 |
| `<C-v>jc#<Esc>` | Correct when the blocks don't overlap; wrong when cursors are on adjacent lines (see [Known native limitations](#known-native-limitations)) |

### Visual mode

| Keys | `nvim.multicursor.visual` contents |
|---|---|
| `v` | `3:6-3:7`, `5:10-5:11` (one char each) |
| `vee`, `vb` | Each cursor's own extent, forwards and backwards |
| `vj` | `3:6-4:7`, `5:10-6:11` |
| `V`, `Vj` | Whole lines, col 0 to end of line |
| `<C-v>jl` | One range per line: two ranges per cursor |
| `veeo`, `vjo` | Ranges unchanged; the moving end moves to the start in `nvim.multicursor.cursor` |
| `gn` with cursors placed through the API at match starts | Each cursor selects its own match, of different lengths |
| `viw<Esc>gv` | Each cursor reselects its own word |
| `viwe<Esc>` | All cursors end at their selection end |

No `CmdAtom` fires while Visual mode is pending. The atom fires once the selection is used or `<Esc>` ends it.

### Lua mappings

| Mapping | Result |
|---|---|
| Lua callback editing through the API | Atom `mapping` with `keys = nil` (lossy): the mapping is re-run at every cursor |
| Same, guarded with `if vim.v.cascading then return end` | Runs once, at the primary |
| `<Cmd>normal! dw<CR>` | Replayed at every cursor |
| `expr` mapping returning `dw` | Captured as `dw`, replayed |
| Lua callback `feedkeys('dw', 'n')` | Captured as `dw`, replayed |
| Lua callback editing only the extra cursors' text | Runs once; extra cursors shift correctly |
| Lua callback that neither edits nor moves the primary | Not replayed at all |
| Lua callback that only sets marks and moves the primary | Not replayed |
| Lua callback that computes a range from its own position and runs `feedkeys('v{n}l', 'nx')` | Re-run at every cursor: each cursor gets its own arbitrary selection |

The last row is how v2.0 creates selections that are not search matches.

## Consequences for v2.0

- Edits, insert mode, operators, dot-repeat, macros, counts, per-cursor registers and undo come from native.
- VM's cursor mode is Normal mode with `'follow'` on. VM's extend mode is native Visual mode.
- Selection ranges are read on demand from `nvim.multicursor.visual` plus the primary's Visual area. Ranges are matched to cursors by sorting both by position. Blockwise selections are grouped per cursor.
- Selections are created with `gn` (search matches) or with a per-cursor Lua mapping that feeds `v{n}l` (arbitrary ranges).
- Whole-buffer commands written in Lua must check `v:cascading` or they run once per cursor.
- Ex commands run only at the primary, so commands that run an Ex command at each cursor loop over the cursors themselves.
- The plugin infers session start and end itself.
- Neovim 0.13+ only.

## Known native limitations

- An action that neither edits nor moves the primary does not cascade.
- In Insert mode, edits made by `<Cmd>`, Lua, the API or autocmds do not cascade; the primary's text is mirrored as-is.
- A cursor is removed when its insert-entering operation fails (`ct;` with no `;`).
- Same-line cursors may be lost or misplaced by edits that shift columns (documented; not reproduced in the simple cases above).
- `g-`, `g+`, `:earlier` clear all cursors.
- Reloading the buffer (`:e!`, `'autoread'`) clears its cursors.
- `Q`, `zq`, `gQ` are not allowed while recording or executing a macro.
- Folds are ignored during replay.
- Overlapping selections are not merged, and editing them gives wrong results. With cursors on adjacent lines of `foo bar` (on the `b`), `<C-v>jc#<Esc>` gives `foo #ar` / `foo ##r` / `foo b#r`: line 2 is changed twice and the second block lands one column off. Non-overlapping blocks (cursors on lines 1 and 3) and blockwise `I` are correct. VM never creates blockwise selections at cursors, so this only affects keys the user types. Candidate for an upstream report.
