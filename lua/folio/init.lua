local api = vim.api
local nb = require("folio.notebook")
local ui = require("folio.ui")
local Kernel = require("folio.kernel")
local toolbar = require("folio.toolbar")

local M = {}

M.config = {
  python = nil, -- python with jupyter_client; defaults to $VIRTUAL_ENV, g:python3_host_prog, python3
  max_output_lines = 30,
  style = "box", -- "box": rounded frames like Jupyter, "bar": a bar above each cell
  toolbar = true, -- clickable Run / Stop / Restart / ... buttons in the window bar
  -- "braille": plots drawn with braille characters, in any terminal;
  -- "kitty": real images in kitty / Ghostty (also in tmux with allow-passthrough on);
  -- "auto": "kitty" when the terminal supports it, else "braille"; "placeholder": [image/png]
  images = "braille",
  strip_outputs = false, -- :w saves the notebook without outputs (they stay on screen)
  plot = {
    width = 80, -- max plot width in characters (shrinks with the window)
    max_height = 24, -- max plot height in lines
    -- "auto": matplotlib figures drawn as vectors (sharp lines, real tick labels),
    -- everything else rasterized; "raster": rasterize everything
    mode = "auto",
  },
  -- pandas DataFrames / Series as tables; false to show pandas' own text instead
  tables = {
    max_rows = 20, -- longer frames show the first and last rows around a ┆
    max_cols = 30, -- wider frames show the first and last columns around a …
    max_cell_width = 30,
  },
  completion = true, -- kernel completions in nvim-cmp (or 'omnifunc' without cmp)
  markdown = true, -- render markdown cells (and LaTeX math) while the cursor is elsewhere
  -- Scribe projects (a folder with .scribe/): saving a notebook that makes figures or values for
  -- the paper runs it with `scribe --run-notebook`. cmd: the scribe command (found on PATH or in
  -- /Applications by default), a string or a list
  scribe = { enabled = true, cmd = nil },
  keymaps = {
    -- "<prefix>" in any key below stands for this, so one line moves them all
    prefix = "<leader>n",
    run_and_next = { "<S-CR>", "<prefix>n" },
    run = { "<C-CR>", "<prefix>r" },
    run_all = "<prefix>a",
    interrupt = "<prefix>i",
    restart = "<prefix>R",
    clear = "<prefix>c",
    output = "<prefix>o",
    new_below = "<prefix>j",
    new_above = "<prefix>k",
    toggle_type = "<prefix>m",
    run_below = "<prefix>b",
    move_up = "<prefix>K",
    move_down = "<prefix>J",
    split = "<prefix>s",
    merge = "<prefix>M",
    variables = "<prefix>v",
    pick_kernel = "<prefix>P",
    hover = "K", -- the kernel's docs for the name under the cursor, else LSP hover
    next_cell = "]c",
    prev_cell = "[c",
    textobj_inner = "ic",
    textobj_around = "ac",
  },
}

-- Per-buffer state: { nb, cells = {[mark] = cell_state}, pending = {[req] = mark}, kernel, ... }
M.buffers = {}

-- Extmarks that identify cells: one per header line, carrying per-cell state across edits.
local KEY_NS = api.nvim_create_namespace("folio_cells")

local function python()
  if M.config.python then
    return M.config.python
  end
  local venv = vim.env.VIRTUAL_ENV
  if venv and vim.fn.executable(venv .. "/bin/python") == 1 then
    return venv .. "/bin/python"
  end
  return vim.g.python3_host_prog or "python3"
end

local function new_key(buf, row, st, bst)
  local id = api.nvim_buf_set_extmark(buf, KEY_NS, row, 0, { invalidate = true, undo_restore = true })
  bst.cells[id] = st or {}
  return id
end

local function key_at(buf, row, bst, seen)
  local marks = api.nvim_buf_get_extmarks(buf, KEY_NS, { row, 0 }, { row, -1 }, { details = true })
  for _, m in ipairs(marks) do
    if not m[4].invalid and not seen[m[1]] and bst.cells[m[1]] then
      return m[1]
    end
  end
  return new_key(buf, row, nil, bst)
end

--- Parse the buffer into cells: { header = row|nil, first, last, type, key }.
--- Rows are 0-based; `last < first` means an empty cell.
function M.cells(buf)
  buf = (buf == nil or buf == 0) and api.nvim_get_current_buf() or buf
  local bst = M.buffers[buf]
  local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
  local cells, cur, seen = {}, nil, {}
  local function close(last)
    if cur then
      cur.last = last
      cells[#cells + 1] = cur
    end
  end
  for i, line in ipairs(lines) do
    local row = i - 1
    if nb.is_header(line) then
      close(row - 1)
      local key = key_at(buf, row, bst, seen)
      seen[key] = true
      cur = { header = row, first = row + 1, type = nb.header_type(line), key = key }
    elseif not cur then
      cur = { first = row, type = "code" } -- lines before the first header
    end
  end
  close(#lines - 1)
  return cells
end

local function cell_at(cells, row)
  for i, c in ipairs(cells) do
    if row <= math.max(c.last, c.header or c.first) then
      return c, i
    end
  end
  return cells[#cells], #cells
end

--- Index of the cell under the cursor of a window showing `buf` (nil if none),
--- remembering its row range so cursor moves inside it don't redraw.
function M.active_cell(buf, cells)
  local bst = M.buffers[buf]
  local win = api.nvim_get_current_win()
  if api.nvim_win_get_buf(win) ~= buf then
    win = vim.fn.win_findbuf(buf)[1]
  end
  if not win then
    bst.active_rows = nil
    return nil
  end
  local cell, idx = cell_at(cells, api.nvim_win_get_cursor(win)[1] - 1)
  bst.active_rows = cell and { cell.header or cell.first, math.max(cell.last, cell.header or cell.first) }
  bst.active_type = cell and cell.type
  return idx
end

local function current(buf)
  local cells = M.cells(buf)
  local row = api.nvim_win_get_cursor(0)[1] - 1
  local cell, idx = cell_at(cells, row)
  return cell, idx, cells
end

local function content(buf, cell)
  if cell.last < cell.first then
    return {}
  end
  return api.nvim_buf_get_lines(buf, cell.first, cell.last + 1, false)
end

--- The current cell's code and the cursor offset in it (in characters, as Jupyter counts).
function M.cell_code_at_cursor(buf)
  local cell = current(buf)
  local lines = content(buf, cell)
  local row, col = unpack(api.nvim_win_get_cursor(0))
  row = row - 1 - cell.first
  if row < 0 or row >= #lines then
    return nil
  end
  local pos = 0
  for i = 1, row do
    pos = pos + vim.fn.strchars(lines[i]) + 1
  end
  pos = pos + vim.fn.strchars(lines[row + 1]:sub(1, col))
  return table.concat(lines, "\n"), pos, cell, lines
end

--- Buffer (row, byte col) of a character offset inside a cell's code.
function M.offset_to_pos(cell, lines, offset)
  for i, line in ipairs(lines) do
    local n = vim.fn.strchars(line)
    if offset <= n then
      return cell.first + i - 1, #vim.fn.strcharpart(line, 0, offset)
    end
    offset = offset - n - 1
  end
  return cell.last, #(lines[#lines] or "")
end

local kernel -- defined below

-- Hash of each image, keyed by its output `data` table (weak: never saved, never recomputed).
local image_hash = setmetatable({}, { __mode = "k" })
local vectors = setmetatable({}, { __mode = "k" })

--- Cached braille plot for an image, or nil while it's rendered in the background.
local function get_plot(buf, data, mime, width)
  if mime == ui.VECTOR then
    if vectors[data] == nil then
      local ok, plot = pcall(vim.json.decode, nb.join(data[mime]))
      vectors[data] = ok and type(plot) == "table" and plot.segments and plot or false
    end
    local plot = vectors[data]
    local raster = data["image/png"] and "image/png" or data["image/jpeg"] and "image/jpeg"
    -- drawn at a fixed width in the kernel: rasterize instead if the window got narrower
    if plot and (plot.width <= width or not raster) then
      return plot
    elseif not raster then
      return { error = "unreadable plot" }
    end
    mime = raster
  end
  local bst = M.buffers[buf]
  local png = nb.join(data[mime])
  image_hash[data] = image_hash[data] or vim.fn.sha256(png)
  local key = image_hash[data] .. ":" .. width
  if bst.plots[key] then
    return bst.plots[key]
  end
  if not bst.plots_pending[key] then
    bst.plots_pending[key] = true
    kernel(buf):braille(png, width, M.config.plot.max_height, function(ev)
      bst.plots_pending[key] = nil
      if ev.error ~= "bridge exited" then
        bst.plots[key] = ev.error and { error = ev.error } or { segments = ev.segments }
      end
      M.render(buf)
    end)
  end
  return bst.plots[key]
end

-- Rendering is debounced: output events can arrive in bursts.
function M.render(buf)
  local bst = M.buffers[buf]
  if not bst or bst.render_queued then
    return
  end
  bst.render_queued = true
  vim.defer_fn(function()
    bst.render_queued = false
    if api.nvim_buf_is_valid(buf) and M.buffers[buf] == bst then
      local cells = M.cells(buf)
      local active = M.active_cell(buf, cells)
      ui.render(buf, bst, cells, M.config, function(data, mime, width)
        return get_plot(buf, data, mime, width)
      end, active)
      if M.config.toolbar then
        vim.cmd.redrawstatus({ bang = true }) -- kernel state / cell type in the toolbar
      end
    end
  end, 15)
end

---------------------------------------------------------------------------
-- Kernel
---------------------------------------------------------------------------

-- What a terminal shows after carriage returns (tqdm and friends redraw one line).
local function collapse_cr(text)
  return (text:gsub("[^\n]*\r([^\n\r])", "%1"))
end

--- While cells run, redraw every second so their headers show the elapsed time.
local function tick(buf)
  local bst = M.buffers[buf]
  if not bst or bst.ticker then
    return
  end
  bst.ticker = vim.uv.new_timer()
  bst.ticker:start(1000, 1000, vim.schedule_wrap(function()
    local running = false
    for _, st in pairs(bst.cells) do
      running = running or (st.running and st.started_at ~= nil)
    end
    if running and M.buffers[buf] == bst then
      M.render(buf)
    elseif bst.ticker then
      bst.ticker:stop()
      bst.ticker:close()
      bst.ticker = nil
    end
  end))
end

local function on_event(buf, ev)
  local bst = M.buffers[buf]
  if not bst then
    return
  end
  local st = ev.req and bst.cells[bst.pending[ev.req]]
  if ev.type == "output" and st then
    if st.clear_pending then -- clear_output(wait=True): clear right before the next output
      st.outputs, st.clear_pending = {}, nil
    end
    local outs, o = st.outputs, ev.output
    local last = outs[#outs]
    if o.output_type == "stream" and last and last.output_type == "stream" and last.name == o.name then
      last.text = collapse_cr(nb.join(last.text) .. o.text)
    else
      if o.output_type == "stream" then
        o.text = collapse_cr(o.text)
      end
      outs[#outs + 1] = o
    end
    if ev.display_id then -- remembered for update_display_data, never saved
      bst.displays[ev.display_id] = bst.displays[ev.display_id] or {}
      table.insert(bst.displays[ev.display_id], o)
    end
  elseif ev.type == "update" then
    for _, o in ipairs(bst.displays[ev.display_id] or {}) do
      o.data, o.metadata = ev.output.data, ev.output.metadata
    end
  elseif ev.type == "clear" and st then
    if ev.wait then
      st.clear_pending = true
    else
      st.outputs = {}
    end
  elseif ev.type == "started" and st then
    st.started_at = vim.uv.now()
    tick(buf)
  elseif ev.type == "notice" then
    vim.notify("folio: " .. ev.message, vim.log.levels.WARN)
  elseif ev.type == "done" then
    if st then
      st.running, st.started_at, st.clear_pending = false, nil, nil
      if type(ev.elapsed) == "number" then
        st.elapsed = ev.elapsed
      end
      if ev.status ~= "aborted" and ev.execution_count ~= vim.NIL then
        st.execution_count = ev.execution_count
      end
    end
    if next(bst.pending, next(bst.pending)) == nil then -- this was the last one
      require("folio.vars").refresh(buf)
    end
    bst.pending[ev.req] = nil
    if api.nvim_buf_is_valid(buf) then
      vim.bo[buf].modified = true
    end
  elseif ev.type == "fatal" or ev.type == "exit" then
    for req, key in pairs(bst.pending) do
      if bst.cells[key] then
        bst.cells[key].running = false
      end
      bst.pending[req] = nil
    end
    if ev.type == "fatal" then
      vim.notify("folio: " .. ev.message, vim.log.levels.ERROR)
    elseif ev.code ~= 0 and not bst.closing then
      vim.notify("folio: kernel bridge exited (" .. ev.code .. ")\n" .. ev.stderr, vim.log.levels.ERROR)
    end
  end
  M.render(buf)
end

function kernel(buf)
  local bst = M.buffers[buf]
  if not bst.kernel then
    bst.kernel = Kernel.new({
      python = python(),
      name = bst.kernel_name,
      kernel_python = bst.kernel_python,
      cwd = require("folio.scribe").kernel_cwd(vim.fn.fnamemodify(bst.path, ":p"), M.config.scribe),
      display = {
        plot = M.config.images ~= "placeholder" and M.config.plot.mode ~= "raster" and {
          width = M.config.plot.width,
          max_height = M.config.plot.max_height,
        } or vim.NIL,
        table = M.config.tables and {
          max_rows = M.config.tables.max_rows,
          max_cols = M.config.tables.max_cols,
        } or vim.NIL,
        scribe = M.config.scribe.enabled ~= false and require("folio.scribe").project(bst.path) ~= nil,
      },
      on_event = function(ev)
        on_event(buf, ev)
      end,
    })
  end
  return bst.kernel
end

local function run_cell(buf, cell)
  if cell.type ~= "code" then
    return
  end
  local bst = M.buffers[buf]
  bst.closing = false
  local code = table.concat(content(buf, cell), "\n")
  if vim.trim(code) == "" then
    return -- like Jupyter: an empty cell doesn't run
  end
  if not cell.key then
    return vim.notify("folio: add a `# %%` header above this code to run it", vim.log.levels.WARN)
  end
  local st = bst.cells[cell.key]
  st.outputs = {}
  st.running = true
  st.elapsed, st.started_at, st.clear_pending = nil, nil, nil
  bst.pending[kernel(buf):execute(code)] = cell.key
end

local function goto_cell(cell)
  local row = cell.last >= cell.first and cell.first or (cell.header or cell.first)
  api.nvim_win_set_cursor(0, { row + 1, 0 })
end

local function insert_cell(buf, row, cell_type)
  api.nvim_buf_set_lines(buf, row, row, false, { nb.header_for(cell_type or "code"), "" })
  api.nvim_win_set_cursor(0, { row + 2, 0 })
  M.render(buf)
end

---------------------------------------------------------------------------
-- Actions (all operate on the current buffer)
---------------------------------------------------------------------------

local A = {}

function A.run()
  local buf = api.nvim_get_current_buf()
  run_cell(buf, (current(buf)))
  M.render(buf)
end

function A.run_and_next()
  local buf = api.nvim_get_current_buf()
  local cell, idx, cells = current(buf)
  run_cell(buf, cell)
  if cells[idx + 1] then
    goto_cell(cells[idx + 1])
  else
    insert_cell(buf, cell.last + 1)
  end
  M.render(buf)
end

function A.run_all()
  local buf = api.nvim_get_current_buf()
  for _, cell in ipairs(M.cells(buf)) do
    run_cell(buf, cell)
  end
  M.render(buf)
end

function A.run_above()
  local buf = api.nvim_get_current_buf()
  local _, idx, cells = current(buf)
  for i = 1, idx - 1 do
    run_cell(buf, cells[i])
  end
  M.render(buf)
end

function A.run_below()
  local buf = api.nvim_get_current_buf()
  local _, idx, cells = current(buf)
  for i = idx, #cells do
    run_cell(buf, cells[i])
  end
  M.render(buf)
end

function A.interrupt()
  local bst = M.buffers[api.nvim_get_current_buf()]
  if bst.kernel then
    bst.kernel:interrupt()
  end
end

function A.restart()
  local buf = api.nvim_get_current_buf()
  local bst = M.buffers[buf]
  for _, st in pairs(bst.cells) do
    st.running = false
  end
  kernel(buf):restart()
  M.render(buf)
end

function A.restart_run_all()
  -- the bridge handles requests in order, so the cells run on the fresh kernel
  A.restart()
  A.run_all()
end

function A.shutdown()
  local bst = M.buffers[api.nvim_get_current_buf()]
  if bst.kernel then
    bst.closing = true -- no "bridge exited" error for this one
    bst.kernel:shutdown(1000)
  end
end

function A.clear()
  local buf = api.nvim_get_current_buf()
  local cell = current(buf)
  if cell.key then
    local st = M.buffers[buf].cells[cell.key]
    st.outputs, st.execution_count = {}, nil
    vim.bo[buf].modified = true
  end
  M.render(buf)
end

function A.clear_all()
  local buf = api.nvim_get_current_buf()
  for _, st in pairs(M.buffers[buf].cells) do
    st.outputs, st.execution_count = {}, nil
  end
  vim.bo[buf].modified = true
  M.render(buf)
end

--- Show the full output of the current cell in a scratch split.
function A.output()
  local buf = api.nvim_get_current_buf()
  local cell = current(buf)
  local st = cell.key and M.buffers[buf].cells[cell.key] or {}
  local lines = {}
  for _, l in ipairs(ui.output_lines(st.outputs, M.config)) do
    if l.table then
      -- every column the kernel sent; the split doesn't wrap, so scroll sideways
      for _, chunks in ipairs(ui.table_lines(l.table, math.huge, math.huge)) do
        lines[#lines + 1] = table.concat(vim.tbl_map(function(c)
          return c[1]
        end, chunks))
      end
    elseif l.image then
      local plot = get_plot(buf, l.image, l.mime, ui.plot_width(buf, M.config))
      for _, row in ipairs(plot and plot.segments or { { { "[plot rendering…]" } } }) do
        lines[#lines + 1] = table.concat(vim.tbl_map(function(seg)
          return seg[1]
        end, row))
      end
    elseif l.chunks then
      lines[#lines + 1] = table.concat(vim.tbl_map(function(c)
        return c[1]
      end, l.chunks))
    else
      lines[#lines + 1] = l[1]
    end
  end
  if #lines == 0 then
    return vim.notify("folio: cell has no output")
  end
  vim.cmd("botright new")
  local out = api.nvim_get_current_buf()
  api.nvim_buf_set_lines(out, 0, -1, false, lines)
  vim.bo[out].buftype, vim.bo[out].bufhidden, vim.bo[out].modifiable = "nofile", "wipe", false
  vim.wo.wrap = false
  api.nvim_buf_set_name(out, ("folio://output/%d/%d"):format(buf, cell.key))
  vim.keymap.set("n", "q", "<cmd>close<cr>", { buffer = out })
end

function A.new_below()
  local buf = api.nvim_get_current_buf()
  local cell = current(buf)
  insert_cell(buf, math.max(cell.last, cell.header or cell.first) + 1)
  vim.cmd.startinsert()
end

function A.new_above()
  local buf = api.nvim_get_current_buf()
  local cell = current(buf)
  insert_cell(buf, cell.header or cell.first)
  vim.cmd.startinsert()
end

function A.toggle_type()
  local buf = api.nvim_get_current_buf()
  local cell = current(buf)
  local to = cell.type == "code" and "markdown" or "code"
  local lines = vim.tbl_map(to == "code" and nb.uncomment or nb.comment, content(buf, cell))
  if cell.last >= cell.first then
    api.nvim_buf_set_lines(buf, cell.first, cell.last + 1, false, lines)
  end
  if cell.header then
    -- Edit after "# %%" only: replacing the whole line would drop the cell's extmark (and state).
    local line = api.nvim_buf_get_lines(buf, cell.header, cell.header + 1, false)[1]
    api.nvim_buf_set_text(buf, cell.header, 4, cell.header, #line, { nb.header_for(to):sub(5) })
  else
    api.nvim_buf_set_lines(buf, cell.first, cell.first, false, { nb.header_for(to) })
  end
  M.render(buf)
end

--- Move the current cell past its neighbour (dir = -1 up, 1 down). :move keeps the
--- extmarks, so outputs travel with the cell, and it's a single undo step.
--- Mark the current code cell as a figure of the Scribe paper (`\nbfig{id}` shows it), change its
--- id, or with no id unmark it.
function A.figure(id)
  local buf = api.nvim_get_current_buf()
  local bst = M.buffers[buf]
  local cell = current(buf)
  if cell.type ~= "code" or not cell.key then
    return vim.notify("folio: :NbFigure works on a code cell under a # %% header", vim.log.levels.WARN)
  end
  local st = bst.cells[cell.key]
  local function set(new)
    local meta = type(st.metadata) == "table" and st.metadata or {}
    local scribe = type(meta.scribe) == "table" and meta.scribe or {}
    scribe.figure = new
    meta.scribe = next(scribe) and scribe or nil
    st.metadata = next(meta) and meta or vim.empty_dict()
    vim.bo[buf].modified = true
    M.render(buf)
  end
  if id and id ~= "" then
    return set(id)
  end
  if require("folio.scribe").figure(st.metadata) then
    return set(nil)
  end
  vim.ui.input({ prompt = "Figure id (\\nbfig{id} in the paper): " }, function(input)
    if input and vim.trim(input) ~= "" then
      set(vim.trim(input))
    end
  end)
end

local function move(dir)
  local buf = api.nvim_get_current_buf()
  local cell, idx, cells = current(buf)
  local other = cells[idx + dir]
  if not cell.header or not other or not other.header then
    return
  end
  local first, last = cell.header + 1, math.max(cell.last, cell.header) + 1
  local cursor_offset = api.nvim_win_get_cursor(0)[1] - first
  local target = dir < 0 and other.header or math.max(other.last, other.header) + 1
  vim.cmd(("silent %d,%dmove %d"):format(first, last, target))
  local new_first = dir < 0 and other.header + 1 or target - (last - first)
  api.nvim_win_set_cursor(0, { new_first + cursor_offset, 0 })
  M.render(buf)
end

function A.move_up()
  move(-1)
end

function A.move_down()
  move(1)
end

--- Split the current cell above the cursor line.
function A.split()
  local buf = api.nvim_get_current_buf()
  local cell = current(buf)
  local row = api.nvim_win_get_cursor(0)[1] - 1
  if row <= (cell.header or -1) or row == cell.first then
    return vim.notify("folio: put the cursor on the line that should start the new cell")
  end
  api.nvim_buf_set_lines(buf, row, row, false, { nb.header_for(cell.type) })
  M.render(buf)
end

--- Merge the next cell into the current one (its outputs are dropped, like Jupyter).
function A.merge()
  local buf = api.nvim_get_current_buf()
  local cell, idx, cells = current(buf)
  local other = cells[idx + 1]
  if not other or not other.header then
    return
  end
  if other.type ~= cell.type then
    return vim.notify("folio: can't merge a " .. other.type .. " cell into a " .. cell.type .. " cell")
  end
  api.nvim_buf_set_lines(buf, other.header, other.header + 1, false, {})
  M.render(buf)
end

local ANSI = "\27%[[%d;?]*[A-Za-z]"

--- The kernel's help for the name under the cursor (docstring, signature, type, value);
--- falls back to LSP hover when the kernel has nothing (or isn't running).
function A.hover()
  local buf = api.nvim_get_current_buf()
  local bst = M.buffers[buf]
  local function lsp()
    if #vim.lsp.get_clients({ bufnr = buf }) > 0 then
      vim.lsp.buf.hover()
    end
  end
  local code, pos, cell = M.cell_code_at_cursor(buf)
  if not code or cell.type ~= "code" or not (bst.kernel and bst.kernel.started) then
    return lsp()
  end
  bst.kernel:ask("inspect", { code = code, cursor_pos = pos }, function(r)
    if not r.found then
      return lsp()
    end
    local lines = vim.split((r.text or ""):gsub(ANSI, ""), "\n", { plain = true })
    vim.lsp.util.open_floating_preview(lines, "text", {
      border = "rounded",
      max_width = math.min(100, vim.o.columns - 4),
      max_height = math.floor(vim.o.lines / 2),
      focus_id = "folio_hover",
    })
  end)
end

--- Pick the kernel (kernelspec, conda env or venv) for this notebook.
function A.pick_kernel()
  local buf = api.nvim_get_current_buf()
  local bst = M.buffers[buf]
  kernel(buf):ask("kernels", {}, function(r)
    if r.error or not r.kernels or #r.kernels == 0 then
      return vim.notify("folio: no kernels found " .. (r.error or ""), vim.log.levels.WARN)
    end
    for _, item in ipairs(r.kernels) do
      if item.python == vim.NIL then -- JSON null: a kernelspec, not an env
        item.python = nil
      end
    end
    vim.ui.select(r.kernels, {
      prompt = "Kernel for this notebook",
      format_item = function(item)
        local current = item.kernel == bst.kernel_name and item.python == bst.kernel_python
        return (current and "● " or "  ") .. item.label
      end,
    }, function(choice)
      if not choice then
        return
      end
      bst.kernel_name, bst.kernel_python = choice.kernel, choice.python
      local meta = bst.nb.metadata or {}
      bst.nb.metadata = meta
      if not choice.python then
        meta.kernelspec = { name = choice.kernel, display_name = choice.label, language = choice.language }
      end
      meta.folio = choice.python and { python = choice.python } or nil
      vim.bo[buf].modified = true
      for _, st in pairs(bst.cells) do
        st.running = false
      end
      bst.pending = {}
      kernel(buf):switch(choice.kernel, choice.python)
      M.render(buf)
    end)
  end)
end

--- Use a kernel that's already running: a connection file, "host:/path/kernel-1.json"
--- over ssh, or (no argument) one of the kernels running on this machine.
function A.connect(arg)
  local buf = api.nvim_get_current_buf()
  local bst = M.buffers[buf]
  local function attach(path, ssh)
    for _, st in pairs(bst.cells) do
      st.running = false
    end
    bst.pending = {}
    kernel(buf):attach(path, ssh)
    M.render(buf)
  end
  if arg and arg ~= "" then
    local host, remote = arg:match("^([^/:]+):(.+)$")
    if host then
      return attach(remote, host)
    end
    return attach(vim.fn.fnamemodify(vim.fn.expand(arg), ":p"))
  end
  kernel(buf):ask("running", {}, function(r)
    if r.error or not r.running or #r.running == 0 then
      return vim.notify("folio: no running kernels found " .. (r.error or ""), vim.log.levels.WARN)
    end
    vim.ui.select(r.running, {
      prompt = "Connect to kernel",
      format_item = function(item)
        local age = item.age < 3600 and ("%dm ago"):format(item.age / 60) or ("%dh ago"):format(item.age / 3600)
        return vim.fn.fnamemodify(item.path, ":t") .. "  (" .. age .. ")"
      end,
    }, function(choice)
      if choice then
        attach(choice.path)
      end
    end)
  end)
end

function A.variables()
  require("folio.vars").toggle(api.nvim_get_current_buf())
end

function A.view(expr)
  require("folio.viewer").open(api.nvim_get_current_buf(), expr)
end

function A.next_cell()
  local _, idx, cells = current(0)
  local target = cells[math.min(idx + vim.v.count1, #cells)]
  goto_cell(target)
end

function A.prev_cell()
  local _, idx, cells = current(0)
  goto_cell(cells[math.max(idx - vim.v.count1, 1)])
end

--- Linewise cell text object: inner = cell body, around = header + body.
function M.textobj(around)
  local cell = current(0)
  local first = around and (cell.header or cell.first) or cell.first
  local last = cell.last
  if not around then
    local lines = content(0, cell)
    while last >= first and lines[last - first + 1]:match("^%s*$") do
      last = last - 1
    end
  end
  if last < first then
    return
  end
  api.nvim_win_set_cursor(0, { first + 1, 0 })
  vim.cmd("normal! V")
  api.nvim_win_set_cursor(0, { last + 1, 0 })
end

M.actions = A

---------------------------------------------------------------------------
-- Buffer lifecycle
---------------------------------------------------------------------------

M.EXPORT_FORMATS = { "html", "pdf", "webpdf", "py", "script", "markdown", "latex", "rst", "ipynb" }

--- Export the notebook (as it is in the buffer, saved or not) next to the file.
--- "py" is the buffer itself (jupytext percent format); "ipynb" is a copy without
--- outputs; everything else goes through nbconvert.
function A.export(fmt)
  local buf = api.nvim_get_current_buf()
  local bst = M.buffers[buf]
  fmt = (fmt and fmt ~= "") and fmt or "html"
  local path = vim.fn.fnamemodify(bst.path, ":p")
  local dir, stem = vim.fn.fnamemodify(path, ":h"), vim.fn.fnamemodify(path, ":t:r")
  if fmt == "py" then
    local out = dir .. "/" .. stem .. ".py"
    local lines = { "# ---", "# jupyter:", "#   jupytext:", "#     formats: ipynb,py:percent", "# ---", "" }
    vim.list_extend(lines, api.nvim_buf_get_lines(buf, 0, -1, false))
    vim.fn.writefile(lines, out)
    return vim.notify("folio: exported " .. vim.fn.fnamemodify(out, ":~:."))
  end
  if fmt == "ipynb" then
    local out = dir .. "/" .. stem .. ".stripped.ipynb"
    nb.write(out, M.document(buf, true))
    return vim.notify("folio: exported " .. vim.fn.fnamemodify(out, ":~:."))
  end
  -- nbconvert reads a file: write the buffer's current state to a temp copy with the same name
  local tmpdir = vim.fn.tempname()
  vim.fn.mkdir(tmpdir, "p")
  local src = tmpdir .. "/" .. stem .. ".ipynb"
  nb.write(src, M.document(buf, false))
  local pythons = { python() }
  if bst.kernel_python then
    pythons[#pythons + 1] = bst.kernel_python
  end
  vim.notify(("folio: exporting to %s…"):format(fmt))
  local function try(i)
    local py = pythons[i]
    if not py then
      return vim.notify("folio: nbconvert not found; pip install nbconvert", vim.log.levels.ERROR)
    end
    vim.system({ py, "-m", "nbconvert", "--to", fmt, "--output-dir", dir, src }, { text = true }, function(r)
      vim.schedule(function()
        if r.code ~= 0 and (r.stderr or ""):find("No module named nbconvert", 1, true) then
          return try(i + 1)
        end
        vim.fn.delete(tmpdir, "rf")
        if r.code ~= 0 then
          local err = vim.trim(r.stderr or "")
          local last = vim.split(err, "\n")
          local hint = fmt == "pdf" and "\n(pdf needs xelatex; :NbExport webpdf needs pip install 'nbconvert[webpdf]')" or ""
          return vim.notify("folio: export failed: " .. (last[#last] or err) .. hint, vim.log.levels.ERROR)
        end
        local written = (r.stderr or ""):match("[Ww]riting %d+ bytes to ([^\n]+)")
        vim.notify("folio: exported " .. vim.fn.fnamemodify(vim.trim(written or (dir .. "/" .. stem)), ":~:."))
      end)
    end)
  end
  try(1)
end

--- Switch how images are drawn: braille / kitty (no argument: toggle).
function A.images(mode)
  if not mode or mode == "" then
    mode = M.config.images == "kitty" and "braille" or "kitty"
  end
  if mode == "kitty" and not vim.o.termguicolors then
    return vim.notify("folio: kitty images need 'termguicolors'", vim.log.levels.WARN)
  end
  M.config.images = mode
  for b in pairs(M.buffers) do
    M.render(b)
  end
  vim.notify("folio: images: " .. mode)
end

local COMMANDS = {
  NbRun = A.run,
  NbRunNext = A.run_and_next,
  NbRunAll = A.run_all,
  NbRunAbove = A.run_above,
  NbInterrupt = A.interrupt,
  NbRestart = A.restart,
  NbClear = A.clear,
  NbClearAll = A.clear_all,
  NbRestartRunAll = A.restart_run_all,
  NbShutdown = A.shutdown,
  NbOutput = A.output,
  NbNewBelow = A.new_below,
  NbNewAbove = A.new_above,
  NbToggleType = A.toggle_type,
  NbRunBelow = A.run_below,
  NbMoveUp = A.move_up,
  NbMoveDown = A.move_down,
  NbSplit = A.split,
  NbMerge = A.merge,
  NbKernel = A.pick_kernel,
  NbVars = A.variables,
}

local function map(modes, lhs, rhs, buf, desc)
  if not lhs then
    return
  end
  modes = type(modes) == "table" and modes or { modes }
  local prefix = M.config.keymaps.prefix or "<leader>n"
  for _, l in ipairs(type(lhs) == "table" and lhs or { lhs }) do
    local prefixed = l:lower():find("^<prefix>") ~= nil
    l = prefixed and prefix .. l:sub(9) or l
    -- Leader / prefix mappings in insert mode would fire while typing text.
    local m = (prefixed or l:lower():find("leader>", 1, true)) and vim.tbl_filter(function(x)
      return x ~= "i"
    end, modes) or modes
    vim.keymap.set(m, l, rhs, { buffer = buf, desc = "folio: " .. desc, silent = true })
  end
end

local function attach(buf)
  for name, fn in pairs(COMMANDS) do
    api.nvim_buf_create_user_command(buf, name, function()
      fn()
    end, {})
  end
  api.nvim_buf_create_user_command(buf, "NbConnect", function(o)
    A.connect(o.args)
  end, { nargs = "?", complete = "file", desc = "connection file, host:/path, or pick a running kernel" })
  api.nvim_buf_create_user_command(buf, "NbExport", function(o)
    A.export(o.args)
  end, {
    nargs = "?",
    complete = function()
      return M.EXPORT_FORMATS
    end,
    desc = "export to html / pdf / webpdf / py / markdown / ... (default html)",
  })
  api.nvim_buf_create_user_command(buf, "NbImages", function(o)
    A.images(o.args)
  end, {
    nargs = "?",
    complete = function()
      return { "braille", "kitty", "placeholder" }
    end,
    desc = "draw images as braille or as real images (kitty protocol)",
  })
  api.nvim_buf_create_user_command(buf, "NbFigure", function(o)
    A.figure(o.args)
  end, { nargs = "?", desc = "mark the cell as a figure of the Scribe paper, or unmark it" })
  api.nvim_buf_create_user_command(buf, "NbView", function(o)
    A.view(o.args ~= "" and o.args or vim.fn.expand("<cword>"))
  end, { nargs = "?", desc = "open a DataFrame / array (any expression) in the data viewer" })

  local k = M.config.keymaps
  map({ "n", "i" }, k.run_and_next, function()
    vim.cmd.stopinsert()
    A.run_and_next()
  end, buf, "run cell and go to next")
  map({ "n", "i" }, k.run, function()
    vim.cmd.stopinsert()
    A.run()
  end, buf, "run cell")
  map("n", k.run_all, A.run_all, buf, "run all cells")
  map("n", k.interrupt, A.interrupt, buf, "interrupt kernel")
  map("n", k.restart, A.restart, buf, "restart kernel")
  map("n", k.clear, A.clear, buf, "clear cell output")
  map("n", k.output, A.output, buf, "show cell output")
  map("n", k.new_below, A.new_below, buf, "new cell below")
  map("n", k.new_above, A.new_above, buf, "new cell above")
  map("n", k.toggle_type, A.toggle_type, buf, "toggle markdown/code")
  map({ "n", "x", "o" }, k.next_cell, A.next_cell, buf, "next cell")
  map({ "n", "x", "o" }, k.prev_cell, A.prev_cell, buf, "previous cell")
  map({ "x", "o" }, k.textobj_inner, ":<C-u>lua require('folio').textobj(false)<CR>", buf, "inner cell")
  map({ "x", "o" }, k.textobj_around, ":<C-u>lua require('folio').textobj(true)<CR>", buf, "around cell")
  map("n", k.run_below, A.run_below, buf, "run this cell and the ones below")
  map("n", k.move_up, A.move_up, buf, "move cell up")
  map("n", k.move_down, A.move_down, buf, "move cell down")
  map("n", k.split, A.split, buf, "split cell at the cursor")
  map("n", k.merge, A.merge, buf, "merge with the next cell")
  map("n", k.variables, A.variables, buf, "variable explorer")
  map("n", k.pick_kernel, A.pick_kernel, buf, "pick kernel / env")
  map("n", k.hover, A.hover, buf, "kernel help for the name under the cursor")
  if k.hover then
    -- LSP clients attach after us and map K too; take it back for notebooks
    api.nvim_create_autocmd("LspAttach", {
      buffer = buf,
      callback = function()
        vim.schedule(function()
          map("n", k.hover, A.hover, buf, "kernel help for the name under the cursor")
        end)
      end,
    })
  end
  if M.config.completion then
    require("folio.cmp").attach(buf)
  end

  local group = api.nvim_create_augroup("folio_buf_" .. buf, { clear = true })
  api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "WinResized", "VimResized" }, {
    group = group,
    buffer = buf,
    callback = function()
      M.render(buf)
    end,
  })
  -- highlight the frame of the cell under the cursor
  api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
    group = group,
    buffer = buf,
    callback = function()
      local rows = M.buffers[buf] and M.buffers[buf].active_rows
      local row = api.nvim_win_get_cursor(0)[1] - 1
      if not rows or row < rows[1] or row > rows[2] then
        M.render(buf)
      end
    end,
  })
  api.nvim_create_autocmd("BufWinEnter", {
    group = group,
    buffer = buf,
    callback = function()
      vim.wo.conceallevel = 2
      vim.wo.concealcursor = ""
      if M.config.toolbar then
        toolbar.attach(api.nvim_get_current_win())
      end
      M.render(buf)
    end,
  })
  api.nvim_create_autocmd({ "BufWipeout", "BufDelete" }, {
    group = group,
    buffer = buf,
    callback = function()
      local bst = M.buffers[buf]
      if bst and bst.kernel then
        bst.closing = true
        bst.kernel:shutdown(1000)
      end
      if bst and bst.ticker then
        bst.ticker:stop()
        bst.ticker:close()
      end
      M.buffers[buf] = nil
      api.nvim_del_augroup_by_id(group)
    end,
  })
end

--- BufReadCmd handler: load a notebook into `buf`.
function M.open(buf, path)
  path = vim.fn.fnamemodify(path, ":p")
  local ok, doc = pcall(nb.read, path)
  if not ok then
    vim.notify(doc, vim.log.levels.ERROR)
    return
  end
  local lines, rows, cells = nb.to_lines(doc)
  local meta = doc.metadata or {}
  local old = M.buffers[buf] -- :e! reload keeps the running kernel
  local bst = {
    nb = doc,
    path = path,
    cells = {},
    plots = old and old.plots or {},
    plots_pending = old and old.plots_pending or {},
    pending = old and old.pending or {},
    kernel = old and old.kernel,
    kernel_name = (meta.kernelspec or {}).name or "python3",
    kernel_python = type(meta.folio) == "table" and type(meta.folio.python) == "string" and meta.folio.python or nil,
    displays = old and old.displays or {},
    with_id = (doc.nbformat_minor or 0) >= 5,
  }
  doc.cells = nil
  M.buffers[buf] = bst

  api.nvim_buf_clear_namespace(buf, KEY_NS, 0, -1)
  local undolevels = vim.bo[buf].undolevels
  vim.bo[buf].undolevels = -1
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].undolevels = undolevels

  for i, row in ipairs(rows) do
    local c = cells[i]
    new_key(buf, row, {
      id = c.id,
      metadata = c.metadata,
      attachments = c.attachments,
      outputs = c.outputs or {},
      execution_count = c.execution_count ~= vim.NIL and c.execution_count or nil,
    }, bst)
  end

  vim.bo[buf].buftype = "acwrite"
  vim.bo[buf].swapfile = false
  vim.bo[buf].modified = false
  bst.filetype = (meta.language_info or {}).name or (meta.kernelspec or {}).language or "python"
  vim.bo[buf].filetype = bst.filetype
  if not old then
    attach(buf)
  end
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    vim.wo[win].conceallevel = 2
    vim.wo[win].concealcursor = ""
    if M.config.toolbar then
      toolbar.attach(win)
    end
  end
  M.render(buf)
end

--- The buffer as an nbformat document. strip: without outputs and execution counts.
function M.document(buf, strip)
  local bst = M.buffers[buf]
  local doc = {}
  for k, v in pairs(bst.nb) do
    doc[k] = v
  end
  doc.cells = {}
  for _, cell in ipairs(M.cells(buf)) do
    local st = cell.key and bst.cells[cell.key] or {}
    if strip then
      st = vim.tbl_extend("force", st, { outputs = {}, execution_count = vim.NIL })
    end
    doc.cells[#doc.cells + 1] = nb.make_cell(cell.type, content(buf, cell), st, bst.with_id)
  end
  doc.nbformat = doc.nbformat or 4
  doc.nbformat_minor = doc.nbformat_minor or 5
  doc.metadata = doc.metadata or vim.empty_dict()
  return doc
end

--- BufWriteCmd handler: serialize the buffer back to .ipynb.
function M.write(buf, path)
  if not M.buffers[buf] then
    return
  end
  path = vim.fn.fnamemodify(path, ":p")
  local doc = M.document(buf, M.config.strip_outputs)

  local ok, err = pcall(nb.write, path, doc)
  if not ok then
    return vim.notify(err, vim.log.levels.ERROR)
  end
  if path == vim.fn.fnamemodify(api.nvim_buf_get_name(buf), ":p") then
    vim.bo[buf].modified = false
  end
  vim.notify(("folio: wrote %s (%d cells%s)"):format(
    vim.fn.fnamemodify(path, ":~:."),
    #doc.cells,
    M.config.strip_outputs and ", outputs stripped" or ""
  ))
  if path == vim.fn.fnamemodify(api.nvim_buf_get_name(buf), ":p") then
    require("folio.scribe").on_save(M.buffers[buf], path, doc, M.config.scribe, function()
      vim.cmd.redrawstatus({ bang = true })
    end)
  end
end

--- Statusline helper: "python3 ● idle" for notebook buffers, "" otherwise.
function M.status(buf)
  local bst = M.buffers[buf or api.nvim_get_current_buf()]
  if not bst then
    return ""
  end
  local state = bst.kernel and bst.kernel.state or "stopped"
  return bst.kernel_name .. " ● " .. state
end

function M.init()
  if M._initialized then
    return
  end
  M._initialized = true
  ui.highlights()
  -- Neovim detects .ipynb as json; a later :filetype detect / :syntax on would undo our filetype.
  vim.filetype.add({
    extension = {
      ipynb = function(_, buf)
        local bst = M.buffers[buf]
        return bst and bst.filetype or "json"
      end,
    },
  })
  local group = api.nvim_create_augroup("folio", { clear = true })
  api.nvim_create_autocmd("BufReadCmd", {
    group = group,
    pattern = "*.ipynb",
    callback = function(ev)
      M.open(ev.buf, ev.match)
    end,
  })
  api.nvim_create_autocmd({ "BufWriteCmd", "FileWriteCmd" }, {
    group = group,
    pattern = "*.ipynb",
    callback = function(ev)
      M.write(ev.buf, ev.match)
    end,
  })
  api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = function()
      ui.highlights()
      for buf in pairs(M.buffers) do
        M.render(buf)
      end
    end,
  })
  api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function()
      for _, bst in pairs(M.buffers) do
        if bst.kernel then
          bst.closing = true
          bst.kernel:shutdown(1500)
        end
      end
    end,
  })
end

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})
  if M.config.images == "auto" then
    M.config.images = require("folio.images").supported() and vim.o.termguicolors and "kitty" or "braille"
  end
  M.init()
end

return M
