<h1 align="center">folio.nvim</h1>

<p align="center">
  Jupyter notebooks inside Neovim, with a notebook-like UI.
</p>

<p align="center">
  <img alt="Neovim 0.10+" src="https://img.shields.io/badge/Neovim-0.10%2B-57A143?logo=neovim&logoColor=white">
  <img alt="Lua" src="https://img.shields.io/badge/Lua-2C2D72?logo=lua&logoColor=white">
  <img alt="Jupyter" src="https://img.shields.io/badge/Jupyter-kernels-F37626?logo=jupyter&logoColor=white">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-blue"></a>
</p>

<p align="center">
  <a href="#features">Features</a> ·
  <a href="#screenshots">Screenshots</a> ·
  <a href="#install-lazynvim">Install</a> ·
  <a href="#keys">Keys</a> ·
  <a href="#plots">Plots</a> ·
  <a href="#configuration">Configuration</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#roadmap">Roadmap</a>
</p>

![a matplotlib plot rendered in braille under its cell](docs/screenshots/plot.png)

## Features

- **Open `.ipynb` directly.** `nvim foo.ipynb` shows the cells, and `:w` writes a normal
  notebook that Jupyter opens without complaints.
- **Real Vim the whole time.** Motions, registers, macros, LSP and treesitter work, and
  cells are text objects (`dac`, `yic`, `]c`).
- **Looks like a notebook.** Rounded cell frames with `In [n]`, outputs under each cell,
  the cell you're in highlighted, and the kernel status in the corner.
- **Runs on real Jupyter kernels.** Streaming output, tracebacks, interrupt and restart.
- **Plots in any terminal.** matplotlib figures are drawn in braille right under their
  cell, also over ssh and inside tmux.

## Screenshots

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/overview.png" alt="markdown and code cells with inline outputs"></td>
    <td width="50%"><img src="docs/screenshots/scatter.png" alt="a scatter plot and a traceback"></td>
  </tr>
  <tr>
    <td align="center">Cells, outputs and the active cell</td>
    <td align="center">Scatter plot (vector braille) and a traceback</td>
  </tr>
</table>

Two cell styles, `style = "box"` (default) and `style = "bar"`:

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/style-box.png" alt="box style: rounded frames"></td>
    <td width="50%"><img src="docs/screenshots/style-bar.png" alt="bar style: a bar above each cell"></td>
  </tr>
  <tr>
    <td align="center"><code>box</code></td>
    <td align="center"><code>bar</code></td>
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

## Configuration

All options with their defaults:

```lua
require("folio").setup({
  python = nil,           -- python with jupyter_client; default: $VIRTUAL_ENV, g:python3_host_prog, python3
  style = "box",          -- "box": rounded frames like Jupyter, "bar": a bar above each cell
  max_output_lines = 30,  -- longer text output is cut (see :NbOutput)
  images = "braille",     -- "braille" | "placeholder" (just [image/png])
  plot = {
    width = 80,           -- max width in characters, shrinks with the window
    max_height = 24,      -- max height in lines
    mode = "auto",        -- "auto": vectors for matplotlib, raster for the rest; "raster": always raster
  },
  keymaps = { ... },      -- see Keys; set one to false to disable it
})
```

Highlight groups (all `default`, so your colorscheme can override them): `FolioBorder`,
`FolioBorderActive`, `FolioCount`, `FolioRunning`, `FolioLabel`, `FolioOutput`, `FolioOutputBorder`,
`FolioStderr`, `FolioError`, `FolioMuted`, `FolioMarkdown`, `FolioMarkdownHeading`,
`FolioKernelIdle`, `FolioKernelBusy`, `FolioKernelDead`, `FolioPlot`.

## Keys

Buffer-local, configurable via `opts.keymaps`.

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
