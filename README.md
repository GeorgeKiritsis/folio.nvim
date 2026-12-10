# folio.nvim

Jupyter notebooks inside Neovim, with a notebook-like UI: rounded cell frames with
`In [n]`, inline outputs, kernel status, and plots drawn in braille right in the buffer.
You edit with real Vim the whole time (motions, registers, macros, LSP, treesitter).

![a matplotlib plot rendered in braille under its cell](docs/screenshots/plot.png)

<table>
  <tr>
    <td><img src="docs/screenshots/overview.png" alt="cells with inline outputs"></td>
    <td><img src="docs/screenshots/scatter.png" alt="scatter plot and a traceback"></td>
  </tr>
</table>

## How it works

- `nvim foo.ipynb` opens the notebook as one buffer in jupytext "percent" format
  (`# %%` / `# %% [markdown]` lines separate the cells). The buffer stays valid Python,
  so LSP and treesitter keep working. `:w` writes a normal `.ipynb` that Jupyter can open.
- Each cell header is tracked by an extmark, so outputs, execution counts and cell ids
  stay with the cell when you move or edit it, and also through undo.
- Code runs through `python/folio_sidecar.py`, a small bridge that uses `jupyter_client`
  and talks JSON over stdio. There is one kernel per notebook buffer, started on the first run.

## Plots

Image outputs are drawn with braille characters (each one is a 2×4 grid of dots), so
they work in any terminal, over ssh and inside tmux.

- **matplotlib figures** are drawn as vectors: lines with Bresenham, real tick labels,
  title and legend, in the line colors. This covers `plot`, `scatter`, `bar`/`hist`,
  `errorbar`, `vlines`/`hlines`, `axhline`/`axvline`, `text`/`annotate`, subplots and
  log scales. folio adds a `text/x-folio-braille` output next to the usual `image/png`.
  Jupyter ignores it, so the notebook stays compatible.
- Figures with anything else (`imshow`, `pie`, `fill_between`, `contour`, 3D, polar…)
  are rasterized instead, so nothing goes missing.
- **Any other image** (seaborn, PIL, PNGs already saved in the notebook) is rasterized
  to braille. This needs `pillow` and `numpy` next to `jupyter_client`.
- Saved plots show up as soon as you open the notebook, without starting a kernel.

```lua
opts = {
  style = "box",      -- rounded frames like Jupyter; "bar" for a bar above each cell
  images = "braille", -- or "placeholder" to show just [image/png]
  plot = {
    width = 80,       -- max width in characters, shrinks with the window
    max_height = 24,  -- max height in lines
    mode = "auto",    -- "auto": vectors for matplotlib, raster for the rest; "raster": always raster
  },
}
```

## Requirements

- Neovim ≥ 0.10
- A Python that has `jupyter_client` and `ipykernel` installed (plus `pillow` and `numpy`
  for raster plots): `pip install jupyter_client ipykernel pillow numpy`

folio picks the first of these: `python` option → `$VIRTUAL_ENV/bin/python` →
`g:python3_host_prog` → `python3`.

## Install (lazy.nvim)

```lua
{
  "GeorgeKiritsis/folio.nvim",
  lazy = false, -- it has to handle *.ipynb before the file is read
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

Tip: outputs of the very last cell sit below the last line, and Neovim stops scrolling
there. Use `<C-e>` to scroll them into view, or `:NbOutput`.

## Tests

```sh
python3 -m venv .venv && .venv/bin/pip install jupyter_client ipykernel matplotlib
.venv/bin/python tests/test_braille.py
FOLIO_PYTHON=.venv/bin/python nvim --headless -u NONE -l tests/run.lua
```

`tests/fixtures/sine.c` is the C braille plotter the Python port came from. The test
checks that the port draws byte-for-byte the same sine wave.

Screenshots are generated with `scripts/screenshots.sh` (needs tmux and
[freeze](https://github.com/charmbracelet/freeze)).

## License

[MIT](LICENSE)

## Roadmap

- [x] Braille plots (vector for matplotlib, raster for everything else)
- [ ] Real images via image.nvim / snacks.image (kitty / iTerm2 / sixel)
- [ ] Rendered markdown (render-markdown.nvim integration)
- [ ] Completion and hover from the kernel
- [ ] Kernel picker (`:NbKernel`)
- [ ] Cell-level ops: move cell up/down, merge/split
