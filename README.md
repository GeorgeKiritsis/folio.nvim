<div align="center">
<pre>
███████╗ ██████╗ ██╗     ██╗ ██████╗    ███╗   ██╗██╗   ██╗██╗███╗   ███╗
██╔════╝██╔═══██╗██║     ██║██╔═══██╗   ████╗  ██║██║   ██║██║████╗ ████║
█████╗  ██║   ██║██║     ██║██║   ██║   ██╔██╗ ██║██║   ██║██║██╔████╔██║
██╔══╝  ██║   ██║██║     ██║██║   ██║   ██║╚██╗██║╚██╗ ██╔╝██║██║╚██╔╝██║
██║     ╚██████╔╝███████╗██║╚██████╔╝██╗██║ ╚████║ ╚████╔╝ ██║██║ ╚═╝ ██║
╚═╝      ╚═════╝ ╚══════╝╚═╝ ╚═════╝ ╚═╝╚═╝  ╚═══╝  ╚═══╝  ╚═╝╚═╝     ╚═╝
</pre>
</div>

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
  <a href="#examples">Examples</a> ·
  <a href="#install-lazynvim">Install</a> ·
  <a href="#keys">Keys</a> ·
  <a href="#toolbar">Toolbar</a> ·
  <a href="#plots">Plots</a> ·
  <a href="#tables">Tables</a> ·
  <a href="#gallery">Gallery</a> ·
  <a href="#configuration">Configuration</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#roadmap">Roadmap</a>
</p>

![four matplotlib subplots (waves, bars, scatter, histogram) drawn in braille under their notebook cell](docs/screenshots/hero-subplots.png)

<p align="center"><sub>Four subplots from <a href="examples/subplots.ipynb"><code>examples/subplots.ipynb</code></a>, drawn with braille characters right under their cell.</sub></p>

## Features

- **Open `.ipynb` directly.** `nvim foo.ipynb` shows the cells, and `:w` writes a normal
  notebook that Jupyter opens without complaints.
- **Real Vim the whole time.** Motions, registers, macros, LSP and treesitter work, and
  cells are text objects (`dac`, `yic`, `]c`).
- **Looks like a notebook.** Rounded cell frames with `In [n]`, outputs under each cell,
  the cell you're in highlighted, and the kernel status in the corner.
- **Runs on real Jupyter kernels.** Streaming output, tracebacks, interrupt and restart.
- **A Jupyter-style toolbar.** Clickable Run, Run all, Stop, Restart, Clear, + Cell and
  cell type buttons, plus a kernel menu.
- **Plots in any terminal.** matplotlib figures are drawn in braille right under their
  cell, also over ssh and inside tmux.
- **Real tables.** pandas DataFrames and Series as aligned, box-drawn tables, cut to
  the first and last rows and columns when they're big.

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

## Examples

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/example-lorenz.png" alt="the Lorenz attractor in braille, colored along time"></td>
    <td width="50%"><img src="docs/screenshots/example-histogram.png" alt="a two-population histogram with bars colored left to right"></td>
  </tr>
  <tr>
    <td align="center"><a href="examples/lorenz.ipynb"><code>examples/lorenz.ipynb</code></a>: the Lorenz attractor, colored along time</td>
    <td align="center"><a href="examples/histogram.ipynb"><code>examples/histogram.ipynb</code></a>: two populations in one histogram</td>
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

## Toolbar

```
 ▶ Run  ▶▶ Run all  ■ Stop  ↻ Restart  ✕ Clear  + Cell  Code ▾          python3 ● idle
```

The window bar of every notebook window. Each button runs the same action as its key,
`Code ▾` switches the cell type, and clicking the kernel status opens a menu (interrupt,
restart, restart & run all, clear all outputs, shut down). In narrow windows only the
icons are shown. Turn it off with `toolbar = false`.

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

## Tables

pandas `DataFrame`s and `Series` are drawn as tables: numbers right-aligned with the same
decimals per column (like pandas), the index dimmed, long cells cut with `…`.

- **Too many rows:** the first and last rows, with a `┆` row in between.
- **Too many columns:** as many columns as fit the window, a `…` column, then the last one.
- Big tables get a `5000 rows × 60 columns` line underneath.
- `:NbOutput` (`<leader>no`) opens the whole table the kernel sent in a split that
  doesn't wrap, so you can scroll sideways through every column.

Like plots, this is an extra `text/x-folio-table` output next to pandas' own HTML and
text, so Jupyter still shows the usual table.

## Gallery

Everything in [`examples/gallery.ipynb`](examples/gallery.ipynb), as it looks in the terminal:

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/gallery-line.png" alt="line plot + legend"></td>
    <td width="50%"><img src="docs/screenshots/gallery-scatter.png" alt="scatter with a colormap"></td>
  </tr>
  <tr>
    <td align="center">line plot + legend</td>
    <td align="center">scatter with a colormap</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/gallery-bar.png" alt="bar chart"></td>
    <td width="50%"><img src="docs/screenshots/gallery-hist.png" alt="histogram"></td>
  </tr>
  <tr>
    <td align="center">bar chart</td>
    <td align="center">histogram</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/gallery-errorbar.png" alt="errorbar, axhline, annotate"></td>
    <td width="50%"><img src="docs/screenshots/gallery-subplots.png" alt="subplots"></td>
  </tr>
  <tr>
    <td align="center">errorbar, axhline, annotate</td>
    <td align="center">subplots</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/gallery-log.png" alt="log scale"></td>
    <td width="50%"><img src="docs/screenshots/gallery-imshow.png" alt="imshow (raster)"></td>
  </tr>
  <tr>
    <td align="center">log scale</td>
    <td align="center">imshow (raster)</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/gallery-pie.png" alt="pie (raster)"></td>
    <td width="50%"><img src="docs/screenshots/gallery-fill-between.png" alt="fill_between (raster)"></td>
  </tr>
  <tr>
    <td align="center">pie (raster)</td>
    <td align="center">fill_between (raster)</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/gallery-contour.png" alt="contour (raster)"></td>
    <td width="50%"><img src="docs/screenshots/gallery-table.png" alt="small DataFrame"></td>
  </tr>
  <tr>
    <td align="center">contour (raster)</td>
    <td align="center">small DataFrame</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/gallery-table-tall.png" alt="1000 rows: first and last rows"></td>
    <td width="50%"><img src="docs/screenshots/gallery-table-wide.png" alt="40 columns: what fits, then the last"></td>
  </tr>
  <tr>
    <td align="center">1000 rows: first and last rows</td>
    <td align="center">40 columns: what fits, then the last</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/gallery-table-big.png" alt="5000 × 60: cut both ways"></td>
  </tr>
  <tr>
    <td align="center">5000 × 60: cut both ways</td>
  </tr>
</table>

## Requirements

- Neovim ≥ 0.10
- A Python that has `jupyter_client` and `ipykernel` installed (plus `pillow` and `numpy`
  for raster plots): `pip install jupyter_client ipykernel pillow numpy`
- Tables need nothing extra; they show up whenever the notebook uses pandas.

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
  toolbar = true,         -- clickable buttons in the window bar
  max_output_lines = 30,  -- longer text output is cut (see :NbOutput)
  images = "braille",     -- "braille" | "placeholder" (just [image/png])
  plot = {
    width = 80,           -- max width in characters, shrinks with the window
    max_height = 24,      -- max height in lines
    mode = "auto",        -- "auto": vectors for matplotlib, raster for the rest; "raster": always raster
  },
  tables = {              -- or false for pandas' own text output
    max_rows = 20,        -- longer frames: first and last rows around a ┆ row
    max_cols = 30,        -- wider frames: first and last columns (the window may fit fewer)
    max_cell_width = 30,
  },
  keymaps = { ... },      -- see Keys; set one to false to disable it
})
```

Highlight groups (all `default`, so your colorscheme can override them): `FolioBorder`,
`FolioBorderActive`, `FolioCount`, `FolioRunning`, `FolioLabel`, `FolioOutput`, `FolioOutputBorder`,
`FolioStderr`, `FolioError`, `FolioMuted`, `FolioMarkdown`, `FolioMarkdownHeading`,
`FolioKernelIdle`, `FolioKernelBusy`, `FolioKernelDead`, `FolioPlot`, `FolioTableHeader`,
`FolioToolbar`, `FolioToolbarButton`.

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
`:NbRestart`, `:NbRestartRunAll`, `:NbShutdown`, `:NbClear`, `:NbClearAll`, `:NbOutput`,
`:NbNewBelow`, `:NbNewAbove`, `:NbToggleType`.

Statusline: `require("folio").status()` returns something like `python3 ● idle`.

Tip: outputs of the very last cell sit below the last line, and Neovim stops scrolling
there. Use `<C-e>` to scroll them into view, or `:NbOutput`.

## Tests

```sh
python3 -m venv .venv && .venv/bin/pip install jupyter_client ipykernel matplotlib pandas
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
