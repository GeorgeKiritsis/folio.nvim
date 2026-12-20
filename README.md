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
  Jupyter notebooks inside Neovim, built for data science and ML.
</p>

<p align="center">
  <img alt="Neovim 0.10+" src="https://img.shields.io/badge/Neovim-0.10%2B-57A143?logo=neovim&logoColor=white">
  <img alt="Lua" src="https://img.shields.io/badge/Lua-2C2D72?logo=lua&logoColor=white">
  <img alt="Jupyter" src="https://img.shields.io/badge/Jupyter-kernels-F37626?logo=jupyter&logoColor=white">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-blue"></a>
  <a href="https://github.com/GeorgeKiritsis/folio.nvim/actions/workflows/test.yml"><img alt="tests" src="https://github.com/GeorgeKiritsis/folio.nvim/actions/workflows/test.yml/badge.svg"></a>
</p>

<p align="center">
  <a href="#features">Features</a> ·
  <a href="#screenshots">Screenshots</a> ·
  <a href="#data-science">Data science</a> ·
  <a href="#markdown-and-math">Markdown and math</a> ·
  <a href="#examples">Examples</a> ·
  <a href="#install-lazynvim">Install</a> ·
  <a href="#keys">Keys</a> ·
  <a href="#toolbar">Toolbar</a> ·
  <a href="#plots">Plots</a> ·
  <a href="#export">Export</a> ·
  <a href="#papers-with-scribe">Papers with Scribe</a> ·
  <a href="#tables">Tables</a> ·
  <a href="#gallery">Gallery</a> ·
  <a href="#configuration">Configuration</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#roadmap">Roadmap</a>
</p>

![four matplotlib subplots (waves, bars, scatter, histogram) drawn in braille under their notebook cell](docs/screenshots/hero-subplots.png)

<p align="center"><sub>Four subplots from <a href="examples/subplots.ipynb"><code>examples/subplots.ipynb</code></a>, drawn with braille characters right under their cell.</sub></p>

<p align="center"><img src="docs/screenshots/example-training.gif" alt="a loss curve updating while a training loop runs, with a tqdm bar and an array summary" width="80%"></p>
<p align="center"><sub><a href="examples/training.ipynb"><code>examples/training.ipynb</code></a>: the loss curve redraws in place while the loop runs.</sub></p>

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
  cell, also over ssh and inside tmux. In kitty / Ghostty, real images if you want them.
- **Export.** `:NbExport` to html, pdf, markdown or a `# %%` .py file, and an option to
  strip outputs on save for clean git diffs.
- **Rendered markdown and LaTeX.** Headings, lists, tables and code blocks, with math
  laid out in 2D (fractions, sums, matrices), in cells and in outputs (sympy, `Math`).
- **Real tables.** pandas / polars frames as aligned, box-drawn tables, cut to the first
  and last rows and columns when they're big.
- **Completion and docs from the kernel.** `df.` offers the frame's real columns (in
  nvim-cmp), and `K` shows the kernel's help for live objects.
- **Variable explorer and data viewer.** Every variable with its type, shape and size;
  open a DataFrame or array full screen, then sort, filter and `describe()` it.
- **Made for training loops.** Live-updating plots, tqdm progress bars, array/tensor
  summaries (shape, dtype, device, min/max/mean) and the run time of every cell.
- **Any kernel.** Pick a kernelspec, conda env or venv per notebook, or attach to a
  kernel that's already running, locally or on a GPU box over ssh.
- **Notebooks behind a paper.** In a [Scribe](https://github.com/Scribe-IDE/Scribe)
  project, `:w` puts the notebook's figures and numbers into the LaTeX paper.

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

## Data science

### Completion and help from the kernel

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/feature-completion.png" alt="completion of a DataFrame's attributes from the kernel"></td>
    <td width="50%"><img src="docs/screenshots/feature-hover.png" alt="the kernel's help for a DataFrame in a floating window"></td>
  </tr>
  <tr>
    <td align="center">Completions come from the running kernel</td>
    <td align="center"><code>K</code>: the kernel's help for the live object</td>
  </tr>
</table>

The language server only sees source code; the kernel knows what `df` actually is. folio
asks the kernel (Jupyter's `complete_request` / `inspect_request`) and shows the answers in
**nvim-cmp** as the `folio` source, listed before your other sources (or through
`'omnifunc'`, `<C-x><C-o>`, without cmp). `K` shows the kernel's help and falls back to LSP
hover when the kernel has nothing to say. While a cell runs, the kernel can't answer, so
completion quietly waits for it.

### Variable explorer and data viewer

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/feature-vars.png" alt="the variables panel next to the notebook"></td>
    <td width="50%"><img src="docs/screenshots/feature-viewer.png" alt="a DataFrame in the viewer, sorted and filtered"></td>
  </tr>
  <tr>
    <td align="center"><code>:NbVars</code>: every variable, its type, shape and size</td>
    <td align="center"><code>:NbView tall</code>, sorted by <code>noise</code> ↓, filtered by <code>x > 500</code></td>
  </tr>
</table>

- **`:NbVars`** (`<leader>nv`, or `≡ Vars` in the toolbar) opens a side panel with the
  kernel's variables: name, type, shape, dtype, memory and value. Modules and functions are
  left out. It refreshes after every run. `<CR>` opens a frame or array in the viewer, or
  shows the value of anything else.
- **`:NbView {expr}`** opens a DataFrame, Series, polars frame, numpy array or torch tensor
  (any expression, e.g. `:NbView df[df.y > 0]`) in its own tab, as plain text, so `/`, `y`
  and sideways scrolling just work. The column names stay in the window bar. Rows come
  from the kernel 200 at a time while you scroll, so even a frame with millions of rows
  opens without copying it into the editor. In the viewer: `s` sorts by the column under the cursor (↑, ↓, off),
  `f` filters with a pandas query (`price > 10 and city == "Athens"`), `d` opens
  `describe()`, `r` reloads and `q` closes.

### Training loops

- **Live outputs.** `h = display(fig, display_id=True)` and then `h.update(fig)` redraws
  the plot in place, and `clear_output(wait=True)` works too, without flicker.
- **Progress bars.** `tqdm` / `tqdm.auto` draw a colored bar under the cell instead of an
  ipywidget that a terminal can't show.
- **Array summaries.** Big numpy arrays and torch tensors show their shape, dtype, device,
  `requires_grad` and min / max / mean above a short preview.
- **Cell timing.** Every cell shows how long it took (`In [3] · 1.2s`); a running cell
  counts up live (`In [*] · 12s`).

### Kernels and environments

- **`:NbKernel`** (`<leader>nP`, or the kernel menu in the toolbar) lists your Jupyter
  kernels, your **conda envs** and the active venv that have `ipykernel`. Pick one and the
  notebook restarts on it. Nothing gets installed: an env runs through a temporary
  kernelspec. The choice is saved in the notebook's metadata, so it reopens with the same env.
- **`:NbConnect`** attaches the notebook to a kernel that's already running: with no
  argument, pick one of this machine's kernels (from `jupyter --runtime-dir`); or give a
  connection file; or **`:NbConnect user@gpu-box:/path/to/kernel-1234.json`** to copy the
  connection file over `scp` and forward the kernel's ports with `ssh -L`. Outputs, plots,
  completion and the variable explorer then work on the remote kernel like on a local one.
  An attached kernel isn't folio's to restart or shut down, so closing the notebook leaves
  it running. Key-based ssh login is required.

## Markdown and math

<p align="center"><img src="docs/screenshots/feature-markdown.png" alt="markdown cells with headings, lists, a table and equations, rendered" width="80%"></p>
<p align="center"><sub>Markdown cells, rendered while you're elsewhere</sub></p>

<p align="center"><img src="docs/screenshots/feature-latex-output.png" alt="sympy results and a markdown table as cell outputs" width="80%"></p>
<p align="center"><sub>sympy, <code>Math()</code> and <code>Markdown()</code> outputs</sub></p>

Like in Jupyter, a markdown cell shows its source while the cursor is in it and turns
into formatted text when you leave it: headings, **bold** / *italic* / `code`, links,
lists and task lists, quotes, rules, tables (box-drawn, with alignment) and fenced code
blocks (colored with treesitter).

Math is drawn with unicode, no LaTeX install needed:

- **Inline** `$...$` stays on its line: `$\hat{y} = \sigma(W^T x + b)$` reads
  `ŷ = σ(Wᵀx + b)`, `$\frac{1}{n}$` reads `¹⁄ₙ`.
- **Display** `$$...$$` (and bare `\begin{align}`...) is laid out in 2D, centered:
  stacked fractions, roots, `\sum` / `\prod` / `\lim` with limits above and below,
  integrals, `\left( \right)` that grow with their content, `pmatrix` / `bmatrix` /
  `cases` / `aligned`, accents, `\mathbb`, `\text` and ~200 symbols.
- **Outputs** `text/markdown` and `text/latex` render the same way, so `sympy` results,
  `IPython.display.Math` / `Latex` / `Markdown` look like they do in Jupyter. A formula
  with a command folio doesn't know falls back to the plain text output.

Try [`examples/math.ipynb`](examples/math.ipynb). Math looks best with a font that has
the math symbols (Iosevka, JuliaMono, DejaVu Sans Mono); `markdown = false` turns all of
this off.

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
 ▶ Run  ▶▶ Run all  ■ Stop  ↻ Restart  ✕ Clear  + Cell  ≡ Vars  Code ▾        python3 ● idle
```

The window bar of every notebook window. Each button runs the same action as its key,
`≡ Vars` opens the variable explorer, `Code ▾` switches the cell type, and clicking the
kernel name opens a menu: change kernel / env, connect to a running kernel, interrupt,
restart, restart & run all, clear all outputs, shut down. In narrow windows only the icons
are shown. Turn it off with `toolbar = false`.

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

### Real images (optional)

Braille is the default because it works everywhere. If your terminal speaks the kitty
graphics protocol (**kitty**, **Ghostty**), folio can show the real PNG instead:

```lua
require("folio").setup({ images = "kitty" })  -- or "auto": kitty when supported, else braille
```

or switch at any time with `:NbImages kitty` / `:NbImages braille` (`:NbImages` toggles).
Images use kitty's [unicode placeholders](https://sw.kovidgoyal.net/kitty/graphics-protocol/#unicode-placeholders):
the image is sent once, then shown by special characters that sit in folio's output lines
like any other text, so it scrolls with the buffer, follows the cell when you move it and
works **inside tmux** (with `set -g allow-passthrough on`). It needs `termguicolors`; no
image.nvim or other plugin is required. Terminals without the protocol (iTerm2, sixel-only
ones, plain ssh) keep the braille plots. `:checkhealth folio` tells you what works where
you are.

![the same subplots notebook twice: drawn in braille on the left, as the real PNG in kitty on the right](docs/screenshots/images-braille-kitty.png)
<p align="center"><sub>The same cell with <code>images = "braille"</code> (left) and <code>images = "kitty"</code> (right).</sub></p>

## Export

`:NbExport {format}` writes the notebook next to the `.ipynb`, as it is in the buffer
(saved or not):

| format | what you get | needs |
|---|---|---|
| `html` (default) | `notebook.html`, plots included | `nbconvert` |
| `pdf` / `webpdf` | `notebook.pdf` | `nbconvert` + xelatex / `nbconvert[webpdf]` |
| `markdown`, `latex`, `rst`, `script` | the usual nbconvert outputs | `nbconvert` |
| `py` | `notebook.py` in jupytext percent format (`# %%` cells) | nothing |
| `ipynb` | `notebook.stripped.ipynb`, without outputs | nothing |

**Strip outputs on save.** With `strip_outputs = true`, `:w` saves the notebook without
outputs and execution counts, so git diffs only show code. The outputs stay on screen
until you close the buffer.

## Papers with Scribe

[Scribe](https://github.com/Scribe-IDE/Scribe) is a LaTeX editor where the figures and
numbers of a paper come from its notebooks: `\nbfig{fig-loss}` includes the figure a cell
draws, and `\nbval{best-acc}` prints a value the notebook exported with
`nbval("best-acc", acc)`. folio is the Neovim side of that.

When a notebook inside a Scribe project (a folder with `.scribe/`) makes something for
the paper, `:w` runs it with `scribe --run-notebook`: the figures are saved, the values
updated, and a Scribe window that has the project open compiles, so the PDF follows the
notebook while you stay in Neovim. The toolbar shows `Scribe ● running`, then `ok` or
`failed` (the reason is in the message).

- `:NbFigure fig-loss` marks the cell under the cursor as a figure of the paper (its
  header shows `→ fig-loss`); `:NbFigure` with no id unmarks it. Scribe saves what the
  cell draws as `figures/fig-loss.pdf`.
- The kernel starts in the project's folder, as Scribe's runs do, so a path like
  `data/results.csv` means the same file in both.
- `nbval`, `nbtable` and `nbmath` exist in folio's kernel too, as in Scribe's: running a cell
  prints the value, and `:w` is what sends it to the paper.
- folio finds `scribe` on your `PATH` or in `/Applications/Scribe.app`; set
  `scribe = { cmd = "/path/to/scribe" }` otherwise, or `scribe = { enabled = false }` to
  turn it off.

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
- Tables need nothing extra; they show up whenever the notebook uses pandas or polars.
- Optional: `nvim-cmp` (completion menu), `tqdm` (progress bars), `nbconvert` (`:NbExport`),
  kitty or Ghostty for real images.

Run `:checkhealth folio` to see what folio found.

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
  completion = true,      -- kernel completions in nvim-cmp (or 'omnifunc' without cmp)
  markdown = true,        -- render markdown cells, LaTeX math and markdown / latex outputs
  max_output_lines = 30,  -- longer text output is cut (see :NbOutput)
  images = "braille",     -- "braille" | "kitty" (real images) | "auto" | "placeholder" (just [image/png])
  strip_outputs = false,  -- :w saves without outputs / execution counts (they stay on screen)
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
  scribe = { enabled = true, cmd = nil }, -- see Papers with Scribe
  keymaps = { prefix = "<leader>n", ... }, -- see Keys; false disables one
})
```

Highlight groups (all `default`, so your colorscheme can override them): `FolioBorder`,
`FolioBorderActive`, `FolioCount`, `FolioRunning`, `FolioLabel`, `FolioOutput`, `FolioOutputBorder`,
`FolioStderr`, `FolioError`, `FolioMuted`, `FolioMarkdown`, `FolioMarkdownHeading`,
`FolioKernelIdle`, `FolioKernelBusy`, `FolioKernelDead`, `FolioPlot`, `FolioTableHeader`,
`FolioToolbar`, `FolioToolbarButton`, `FolioProgress`, `FolioTag`, and for rendered markdown
`FolioMarkdownH1`…`H6`, `FolioMarkdownBold`, `FolioMarkdownItalic`, `FolioMarkdownCode`,
`FolioMarkdownLink`, `FolioMarkdownQuote`, `FolioMarkdownBullet`, `FolioMarkdownMath`,
`FolioMarkdownRule`.

## Keys

Buffer-local, configurable via `opts.keymaps`. The `<leader>n` part is one setting,
`keymaps.prefix`, so you can move all of them at once:

```lua
opts = { keymaps = { prefix = "<localleader>j" } }  -- <localleader>jr runs a cell, ...
```

Any single key can still be set to a full mapping (`clear = "<leader>xc"`) or to
`false`, and `"<prefix>"` inside a key stands for the prefix (`run_all = "<prefix>A"`).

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
| `<leader>nb` | run this cell and every cell below |
| `<leader>nK` / `<leader>nJ` | move cell up / down (outputs move with it) |
| `<leader>ns` / `<leader>nM` | split the cell at the cursor / merge with the next one |
| `K` | the kernel's help for the name under the cursor (else LSP hover) |
| `<leader>nv` | variable explorer |
| `<leader>nP` | pick kernel / conda env / venv |
| `]c` / `[c` | next / previous cell (accepts a count) |
| `ic` / `ac` | cell text objects: `yac`, `dac`, `vic`, `=ic`… |

`<S-CR>` and `<C-CR>` need a terminal that reports them (kitty, WezTerm, Ghostty,
iTerm2 with CSI u). The `<leader>` variants work everywhere.

Commands: `:NbRun`, `:NbRunNext`, `:NbRunAll`, `:NbRunAbove`, `:NbRunBelow`,
`:NbInterrupt`, `:NbRestart`, `:NbRestartRunAll`, `:NbShutdown`, `:NbClear`, `:NbClearAll`,
`:NbOutput`, `:NbNewBelow`, `:NbNewAbove`, `:NbToggleType`, `:NbMoveUp`, `:NbMoveDown`,
`:NbSplit`, `:NbMerge`, `:NbVars`, `:NbView [expr]`, `:NbKernel`, `:NbConnect [file | host:file]`,
`:NbExport [format]`, `:NbImages [braille | kitty]`.

Statusline: `require("folio").status()` returns something like `python3 ● idle`.

Tip: outputs of the very last cell sit below the last line, and Neovim stops scrolling
there. Use `<C-e>` to scroll them into view, or `:NbOutput`.

## Tests

```sh
python3 -m venv .venv && .venv/bin/pip install jupyter_client ipykernel matplotlib pandas pillow numpy tqdm polars
.venv/bin/python tests/test_braille.py      # braille plots, tables
.venv/bin/python tests/test_sidecar.py      # the kernel bridge, over its JSON protocol
FOLIO_PYTHON=.venv/bin/python nvim --headless -u NONE -l tests/run.lua       # editing notebooks
FOLIO_PYTHON=.venv/bin/python nvim --headless -u NONE -l tests/features.lua  # data science features
nvim --headless -u NONE -l tests/markdown.lua                                # markdown + LaTeX
FOLIO_PYTHON=.venv/bin/python nvim --headless -u NONE -l tests/output.lua    # images, export, strip
FOLIO_PYTHON=.venv/bin/python nvim --headless -u NONE -l tests/scribe.lua    # Scribe papers
```

All seven run in CI on every push (Neovim stable and nightly).

`tests/fixtures/sine.c` is the C braille plotter the Python port came from. The test
checks that the port draws byte-for-byte the same sine wave.

Screenshots are generated with `scripts/screenshots.sh` (needs tmux and
[freeze](https://github.com/charmbracelet/freeze)). The braille / kitty comparison comes
from `scripts/images-shot.sh`; freeze only draws text, so the script puts the real PNG
into the cells where kitty would draw it.

## License

[MIT](LICENSE)

## Roadmap

- [x] Braille plots (vector for matplotlib, raster for everything else)
- [x] Completion and hover from the kernel
- [x] Variable explorer and data viewer
- [x] Kernel / conda env picker, attach to running kernels (also over ssh)
- [x] Live outputs, tqdm, array summaries, cell timing
- [x] Cell ops: move up/down, split, merge
- [x] Rendered markdown and LaTeX math (cells and outputs)
- [ ] Jupyter Server / JupyterHub kernels (REST + websocket, with a token)
- [x] Real images in kitty / Ghostty (unicode placeholders, works in tmux), braille everywhere else
- [x] Export (`:NbExport` html / pdf / py / ...) and strip outputs on save
- [ ] Real images in iTerm2 / sixel terminals
