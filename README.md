# folio.nvim

Jupyter notebooks inside Neovim, with a notebook-like UI: cell bars with `In [n]`,
inline outputs, kernel status. You edit with real Vim the whole time (motions,
registers, macros, LSP, treesitter).

```
━━ markdown ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━ python3 ● idle ━━
# folio demo
A **Jupyter** notebook inside Neovim.

━━ In [2] ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
for i in range(3):
    print('hello', i)
│ hello 0
│ hello 1
│ hello 2
```

## How it works

- `nvim foo.ipynb` opens the notebook as one buffer in jupytext "percent" format
  (`# %%` / `# %% [markdown]` lines separate the cells). The buffer stays valid Python,
  so LSP and treesitter keep working. `:w` writes a normal `.ipynb` that Jupyter can open.
- Each cell header is tracked by an extmark, so outputs, execution counts and cell ids
  stay with the cell when you move or edit it, and also through undo.
- Code runs through `python/folio_sidecar.py`, a small bridge that uses `jupyter_client`
  and talks JSON over stdio. There is one kernel per notebook buffer, started on the first run.

## Requirements

- Neovim ≥ 0.10
- A Python that has `jupyter_client` and `ipykernel` installed:
  `pip install jupyter_client ipykernel`

folio picks the first of these: `python` option → `$VIRTUAL_ENV/bin/python` →
`g:python3_host_prog` → `python3`.

## Install (lazy.nvim)

```lua
{
  "giorgoskir/folio.nvim", -- or: dir = "~/Coding/Python/my_jupyter"
  ft = "ipynb", lazy = false,
  opts = {
    -- python = "~/.venvs/jupyter/bin/python",
    max_output_lines = 30,
  },
}
```

## Keys (buffer-local, configurable via `opts.keymaps`)

| Key | Action |
|---|---|
| `<S-CR>` / `<leader>nn` | run cell, go to next (creates one at the end) |
| `<C-CR>` / `<leader>nr` | run cell |
| `<leader>na` | run all |
| `<leader>ni` / `<leader>nR` | interrupt / restart kernel |
| `<leader>nc` | clear cell output |
| `<leader>no` | full output in a split |
| `<leader>nj` / `<leader>nk` | new cell below / above |
| `<leader>nm` | toggle markdown ↔ code |
| `]c` / `[c` | next / previous cell (accepts a count) |
| `ic` / `ac` | cell text objects: `yac`, `dac`, `vic`, `=ic`… |

`<S-CR>` and `<C-CR>` need a terminal that reports them (kitty, WezTerm, Ghostty,
iTerm2 with CSI u). The `<leader>` variants work everywhere.

Commands: `:NbRun`, `:NbRunNext`, `:NbRunAll`, `:NbRunAbove`, `:NbInterrupt`,
`:NbRestart`, `:NbClear`, `:NbClearAll`, `:NbOutput`, `:NbNewBelow`, `:NbNewAbove`,
`:NbToggleType`.

Statusline: `require("folio").status()` returns something like `python3 ● idle`.

## Tests

```sh
python3 -m venv .venv && .venv/bin/pip install jupyter_client ipykernel
FOLIO_PYTHON=.venv/bin/python nvim --headless -u NONE -l tests/run.lua
```

## Roadmap

- [ ] Images (matplotlib) via image.nvim / snacks.image
- [ ] Rendered markdown (render-markdown.nvim integration)
- [ ] Completion and hover from the kernel
- [ ] Kernel picker (`:NbKernel`)
- [ ] Cell-level ops: move cell up/down, merge/split
