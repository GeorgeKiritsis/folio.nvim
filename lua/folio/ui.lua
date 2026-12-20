-- Decorations: cell header bars, inline outputs, markdown styling.
local api = vim.api
local nb = require("folio.notebook")
local markdown = require("folio.markdown")
local latex = require("folio.latex")

local M = {}

M.ns = api.nvim_create_namespace("folio_ui")

local LINKS = {
  FolioBorder = "FloatBorder", -- fg only, see M.highlights()
  FolioBorderActive = "DiagnosticInfo", -- fg only; the cell under the cursor
  FolioCount = "Number",
  FolioRunning = "DiagnosticWarn",
  FolioLabel = "Special",
  FolioTag = "Special",
  FolioOutput = "Normal",
  FolioOutputBorder = "FloatBorder", -- fg only
  FolioStderr = "DiagnosticWarn",
  FolioError = "DiagnosticError",
  FolioMuted = "Comment",
  FolioMarkdown = "Normal",
  FolioMarkdownHeading = "Title",
  FolioKernelIdle = "DiagnosticOk",
  FolioKernelBusy = "DiagnosticWarn",
  FolioKernelDead = "DiagnosticError",
  FolioPlot = "Normal",
  FolioToolbar = "WinBar",
  FolioProgress = "DiagnosticInfo",
  FolioToolbarButton = "TabLine",
}

local color_groups = {}

-- Borders take only FloatBorder's color: its background would paint blocks behind cells.
local FG_ONLY = { FolioBorder = true, FolioBorderActive = true, FolioOutputBorder = true }

function M.highlights()
  for group, link in pairs(LINKS) do
    local fg = FG_ONLY[group] and api.nvim_get_hl(0, { name = link, link = false }).fg
    if fg then
      api.nvim_set_hl(0, group, { fg = fg, default = true })
    else
      api.nvim_set_hl(0, group, { link = FG_ONLY[group] and "Comment" or link, default = true })
    end
  end
  api.nvim_set_hl(0, "FolioTableHeader", { bold = true, default = true })
  markdown.highlights()
  color_groups = {}
end

--- Highlight group for a plot color ("#rrggbb"), created on first use.
local function color_hl(hex)
  if not hex or hex == vim.NIL then
    return "FolioPlot"
  end
  local name = color_groups[hex]
  if not name then
    name = "FolioPlot_" .. hex:sub(2)
    api.nvim_set_hl(0, name, { fg = hex })
    color_groups[hex] = name
  end
  return name
end

local RASTER = { "image/png", "image/jpeg" }
M.VECTOR = "text/x-folio-braille" -- added by python/folio_kernel.py for matplotlib figures
M.TABLE = "text/x-folio-table" -- added by python/folio_kernel.py for pandas objects
M.ARRAY = "text/x-folio-array" -- added by python/folio_kernel.py for big arrays / tensors

local decoded_tables = setmetatable({}, { __mode = "k" })

local function decode_table(data)
  if decoded_tables[data] == nil then
    local ok, t = pcall(vim.json.decode, nb.join(data[M.TABLE]))
    decoded_tables[data] = ok and type(t) == "table" and t.rows and t or false
  end
  return decoded_tables[data] or nil
end

local dw = vim.fn.strdisplaywidth

local function cut(s, w)
  if dw(s) <= w then
    return s
  end
  return vim.fn.strcharpart(s, 0, w - 1) .. "…"
end

local function pad(s, w, right)
  local fill = string.rep(" ", w - dw(s))
  return right and (fill .. s) or (s .. fill)
end

--- Box-drawn table as virtual lines (chunks), fitted to `width` columns.
--- Columns that don't fit are replaced by one "…" column before the last one.
function M.table_lines(t, width, max_cell)
  local cols = { { name = t.index_name, index = true, cells = {} } }
  for k, row in ipairs(t.rows) do
    cols[1].cells[k] = row.index
  end
  for j, c in ipairs(t.columns) do
    local col = c == vim.NIL and { name = "…", ellipsis = true, cells = {} }
      or { name = c.name, numeric = c.numeric, cells = {} }
    for k, row in ipairs(t.rows) do
      col.cells[k] = row.cells[j]
    end
    cols[#cols + 1] = col
  end
  for _, col in ipairs(cols) do
    col.name = cut(col.name, max_cell)
    col.width = dw(col.name)
    for k, v in ipairs(col.cells) do
      col.cells[k] = cut(v, max_cell)
      col.width = math.max(col.width, dw(col.cells[k]))
    end
  end

  local function total(list)
    local n = 1
    for _, c in ipairs(list) do
      n = n + c.width + 3
    end
    return n
  end
  local function with(list, ...)
    return vim.list_extend(vim.list_slice(list), { ... })
  end

  local shown, clipped = cols, false
  if total(cols) > width and #cols > 2 then
    clipped = true
    local last = cols[#cols]
    local gap = { name = "…", ellipsis = true, width = 1, cells = {} }
    for k in ipairs(t.rows) do
      gap.cells[k] = "…"
    end
    shown = { cols[1] }
    for j = 2, #cols - 1 do
      if total(with(shown, cols[j], gap, last)) > width then
        break
      end
      shown[#shown + 1] = cols[j]
    end
    if not shown[#shown].ellipsis then
      shown[#shown + 1] = gap
    end
    if total(with(shown, last)) <= width then
      shown[#shown + 1] = last
    end
  end

  local B = "FolioBorder"
  local function rule(l, m, r)
    local parts = {}
    for i, c in ipairs(shown) do
      parts[i] = string.rep("─", c.width + 2)
    end
    return { { l .. table.concat(parts, m) .. r, B } }
  end
  local function line(get)
    local chunks = { { "│", B } }
    for _, c in ipairs(shown) do
      local text, hl, right = get(c)
      chunks[#chunks + 1] = { " " .. pad(text, c.width, right) .. " ", hl }
      chunks[#chunks + 1] = { "│", B }
    end
    return chunks
  end

  local out = {
    rule("╭", "┬", "╮"),
    line(function(c)
      return c.name, "FolioTableHeader", c.numeric
    end),
    rule("├", "┼", "┤"),
  }
  for k, row in ipairs(t.rows) do
    out[#out + 1] = line(function(c)
      local muted = c.index or c.ellipsis or row.skip
      return c.cells[k], muted and "FolioMuted" or "FolioOutput", c.numeric
    end)
  end
  out[#out + 1] = rule("╰", "┴", "╯")

  local n_rows, n_cols = t.shape[1], t.shape[2]
  if clipped or n_rows > #t.rows or n_cols > #t.columns then
    out[#out + 1] = { { ("%d rows × %d columns"):format(n_rows, n_cols), "FolioMuted" } }
  end
  return out
end

local KERNEL_HL = {
  idle = "FolioKernelIdle",
  busy = "FolioKernelBusy",
  starting = "FolioKernelBusy",
  restarting = "FolioKernelBusy",
  dead = "FolioKernelDead",
  error = "FolioKernelDead",
}

function M.kernel_hl(state)
  return KERNEL_HL[state] or "FolioMuted"
end

--- Turn raw output text into display lines (strip ANSI, honour \r, expand tabs).
local function text_lines(s)
  s = s:gsub("\27%[[%d;?]*[A-Za-z]", "")
  local out = {}
  for _, l in ipairs(vim.split(s, "\n", { plain = true })) do
    l = l:match("([^\r]*)\r*$")
    out[#out + 1] = (l:gsub("\t", "    "))
  end
  if out[#out] == "" then
    out[#out] = nil
  end
  return out
end

local function data_lines(data, opts, width)
  if opts.tables and data[M.TABLE] then
    local t = decode_table(data)
    if t then
      return { { table = t } }
    end
  end
  if data[M.ARRAY] then
    local ok, a = pcall(vim.json.decode, nb.join(data[M.ARRAY]))
    if ok and type(a) == "table" and a.shape then
      return M.array_lines(a)
    end
  end
  if opts.images == "kitty" and data["image/png"] and vim.o.termguicolors then
    return { { kitty = data } }
  end
  if opts.images == "braille" or opts.images == "kitty" then
    if data[M.VECTOR] and opts.plot.mode ~= "raster" then
      return { { image = data, mime = M.VECTOR } }
    end
    for _, mime in ipairs(RASTER) do
      if data[mime] then
        return { { image = data, mime = mime } }
      end
    end
  end
  if data["text/markdown"] and opts.markdown ~= false then
    return vim.tbl_map(function(chunks)
      return { chunks = chunks }
    end, markdown.lines(nb.join(data["text/markdown"]), width))
  end
  if data["text/latex"] and opts.markdown ~= false then
    -- sympy, IPython.display.Math / Latex; fall back to text/plain on unknown commands
    local lines, clean = latex.display(latex.strip(nb.join(data["text/latex"])))
    if clean or not data["text/plain"] then
      return vim.tbl_map(function(l)
        return { l, "FolioMarkdownMath" }
      end, lines)
    end
  end
  if data["text/plain"] and not (data["image/png"] or data["image/jpeg"] or data["image/svg+xml"]) then
    return text_lines(nb.join(data["text/plain"]))
  end
  for _, mime in ipairs({ "image/png", "image/jpeg", "image/svg+xml", "text/html", "text/markdown" }) do
    if data[mime] then
      return { "[" .. mime .. "]" }
    end
  end
  local mime = next(data)
  return { "[" .. tostring(mime) .. "]" }
end

--- tqdm-style progress line ("desc: 42%|████▏     | 42/100 [00:01<00:02, 30it/s]") as
--- colored chunks, or nil for any other line.
function M.progress_chunks(line)
  local desc, pct, bar, rest = line:match("^(.-)(%d+%%)|([^|]*)|(.*)$")
  if not pct then
    return nil
  end
  return {
    chunks = {
      { desc, "FolioMuted" },
      { pct, "FolioProgress" },
      { " ", "FolioMuted" },
      { bar, "FolioProgress" },
      { " " .. vim.trim(rest), "FolioMuted" },
    },
  }
end

local function fmt_number(x)
  if x == math.floor(x) and math.abs(x) < 1e15 then
    return tostring(math.floor(x))
  end
  return ("%.4g"):format(x)
end

--- Summary of a big numpy array / torch tensor: one header line, then a preview.
function M.array_lines(a)
  local header = {
    { a.kind .. " ", "FolioLabel" },
    { a.dtype .. " ", "FolioOutput" },
    { "(" .. table.concat(vim.tbl_map(tostring, a.shape), ", ") .. ")", "FolioCount" },
  }
  if a.device then
    header[#header + 1] = { " · " .. a.device, "FolioMuted" }
  end
  if a.requires_grad then
    header[#header + 1] = { " · requires_grad", "FolioMuted" }
  end
  if type(a.stats) == "table" then
    header[#header + 1] = {
      (" · min %s · max %s · mean %s"):format(fmt_number(a.stats.min), fmt_number(a.stats.max), fmt_number(a.stats.mean)),
      "FolioMuted",
    }
  end
  local out = { { chunks = header } }
  for _, l in ipairs(a.preview or {}) do
    out[#out + 1] = { l, "FolioOutput" }
  end
  return out
end

--- Flatten a cell's outputs into { {text, hl} | {image = data, mime = mime}, ... }.
--- `width`: room for markdown outputs (rules, centered math).
function M.output_lines(outputs, opts, width)
  width = width or 80
  local lines = {}
  local function add(texts, hl)
    for _, t in ipairs(texts) do
      lines[#lines + 1] = { t, hl }
    end
  end
  for _, o in ipairs(outputs or {}) do
    local t = o.output_type
    if t == "stream" then
      local hl = o.name == "stderr" and "FolioStderr" or "FolioOutput"
      for _, line in ipairs(text_lines(nb.join(o.text))) do
        lines[#lines + 1] = M.progress_chunks(line) or { line, hl }
      end
    elseif t == "execute_result" or t == "display_data" then
      for _, l in ipairs(data_lines(o.data or {}, opts, width)) do
        lines[#lines + 1] = type(l) == "table" and l or { l, "FolioOutput" }
      end
    elseif t == "error" then
      local tb = o.traceback and #o.traceback > 0 and table.concat(o.traceback, "\n")
        or (tostring(o.ename) .. ": " .. tostring(o.evalue))
      add(text_lines(tb), "FolioError")
    end
  end
  return lines
end

local function text_width(buf)
  local win = vim.fn.win_findbuf(buf)[1]
  if not win then
    return 80
  end
  local info = vim.fn.getwininfo(win)[1]
  return api.nvim_win_get_width(win) - (info and info.textoff or 0)
end

-- Border pieces per style.
local STYLES = {
  bar = { left = "━━ ", fill = "━", kernel_end = " ━━", corner = "" },
  box = { left = "╭─ ", fill = "─", kernel_end = " ─╮", corner = "╮", bottom = { "╰", "─", "╯" } },
}

--- 0.42s, 3.1s, 12s, 2m05s
function M.duration(secs)
  if secs < 10 then
    return ("%.1fs"):format(secs)
  elseif secs < 60 then
    return ("%ds"):format(secs)
  end
  return ("%dm%02ds"):format(secs / 60, secs % 60)
end

local function header_chunks(cell, st, width, kernel, style, hl)
  local chunks, used = {}, 0
  local function push(text, group)
    chunks[#chunks + 1] = { text, group }
    used = used + vim.fn.strdisplaywidth(text)
  end
  push(style.left, hl)
  if cell.type == "code" then
    local count = st.running and "*" or (st.execution_count and tostring(st.execution_count) or " ")
    push("In [" .. count .. "]", st.running and "FolioRunning" or "FolioCount")
    local secs = st.running and st.started_at and (vim.uv.now() - st.started_at) / 1000 or st.elapsed
    if secs then
      push(" · " .. M.duration(secs), st.running and "FolioRunning" or "FolioMuted")
    end
    local figure = require("folio.scribe").figure(st.metadata)
    if figure then
      push(" → " .. figure, "FolioTag") -- a figure of the Scribe paper
    end
  else
    push(cell.type, "FolioLabel")
  end
  push(" ", hl)

  local right = { { style.corner, hl } }
  if kernel then
    local state = kernel.state
    right = {
      { " " .. (kernel.label and kernel:label() or kernel.name) .. " ", "FolioMuted" },
      { "● " .. state, KERNEL_HL[state] or "FolioMuted" },
      { style.kernel_end, hl },
    }
  end
  local rwidth = 0
  for _, c in ipairs(right) do
    rwidth = rwidth + vim.fn.strdisplaywidth(c[1])
  end
  push(string.rep(style.fill, math.max(3, width - used - rwidth)), hl)
  vim.list_extend(chunks, right)
  return chunks
end

local md_cache, md_cache_size = {}, 0

--- A markdown cell the cursor isn't in, rendered: every source line shows its rendered
--- text instead; extra rendered lines become virtual lines.
local function render_markdown(buf, cell, width, padding, total)
  if cell.last < cell.first then
    return
  end
  local lines = api.nvim_buf_get_lines(buf, cell.first, cell.last + 1, false)
  local bodies = {}
  for i, line in ipairs(lines) do
    bodies[i] = line:sub(#(line:match("^# ?") or "") + 1)
  end
  local key = width .. "\0" .. table.concat(bodies, "\n")
  local blocks = md_cache[key]
  if not blocks then
    if md_cache_size > 500 then
      md_cache, md_cache_size = {}, 0
    end
    blocks = markdown.render(bodies, width)
    md_cache[key] = blocks
    md_cache_size = md_cache_size + 1
  end
  local pw = dw(padding)
  local function chunks_width(chunks)
    local w = pw
    for _, c in ipairs(chunks or {}) do
      w = w + dw(c[1])
    end
    return w
  end
  for _, b in ipairs(blocks) do
    local n = b.last - b.first + 1
    -- does every source line fit on one screen line, both as written and rendered?
    local fits = true
    for k = 1, n do
      if dw(lines[b.first + k - 1]) > total or chunks_width(b.lines[k]) > total then
        fits = false
      end
    end
    -- a block of several screen lines (an equation, a table) stays in one piece:
    -- if it doesn't fit line by line, all of it goes into virtual lines below
    local inline = (fits or #b.lines == 1) and b.lines or {}
    for k = 1, n do
      local row = cell.first + b.first + k - 2
      local line = lines[b.first + k - 1]
      local chunks = { { padding, "Normal" }, unpack(inline[k] or {}) }
      if fits then
        -- draw over the source line, padded to cover all of it
        local cover = dw(line) - chunks_width(inline[k])
        if cover > 0 then
          chunks[#chunks + 1] = { string.rep(" ", cover), "Normal" }
        end
        api.nvim_buf_set_extmark(buf, M.ns, row, 0, { virt_text = chunks, virt_text_pos = "overlay" })
      else
        -- a source line that wraps: hide it and put the text in front. Hidden text still
        -- takes room when wrapping, so it must come after the rendered text.
        api.nvim_buf_set_extmark(buf, M.ns, row, 0, {
          virt_text = chunks,
          virt_text_pos = "inline",
          right_gravity = false,
        })
        if #line > 0 then
          api.nvim_buf_set_extmark(buf, M.ns, row, 0, { end_col = #line, conceal = "" })
        end
      end
    end
    local extra = {}
    for k = #inline > 0 and n + 1 or 1, #b.lines do
      extra[#extra + 1] = { { padding, "Normal" }, unpack(b.lines[k]) }
    end
    if #extra > 0 then
      api.nvim_buf_set_extmark(buf, M.ns, cell.first + b.last - 1, 0, { virt_lines = extra })
    end
  end
end

local function style_markdown(buf, cell)
  if cell.last < cell.first then
    return
  end
  local lines = api.nvim_buf_get_lines(buf, cell.first, cell.last + 1, false)
  for i, line in ipairs(lines) do
    local row = cell.first + i - 1
    local prefix = line:match("^# ?") or ""
    if #prefix > 0 then
      api.nvim_buf_set_extmark(buf, M.ns, row, 0, { end_col = #prefix, conceal = "" })
    end
    local body = line:sub(#prefix + 1)
    if #body > 0 then
      api.nvim_buf_set_extmark(buf, M.ns, row, #prefix, {
        end_col = #line,
        hl_group = body:match("^#+ ") and "FolioMarkdownHeading" or "FolioMarkdown",
        priority = 200,
      })
    end
  end
end

--- Plot width in characters for a buffer.
function M.plot_width(buf, opts)
  return math.max(10, math.min(opts.plot.width, text_width(buf) - 2))
end

--- Virtual lines for one plot. `plot` is { segments } | { error } | nil (still rendering).
function M.plot_lines(plot, gutter)
  local border = gutter or { "│ ", "FolioOutputBorder" }
  if not plot then
    return { { border, { "⠿ rendering plot…", "FolioMuted" } } }
  elseif plot.error then
    return { { border, { "[plot: " .. plot.error .. "]", "FolioMuted" } } }
  end
  local virt = {}
  for _, row in ipairs(plot.segments) do
    local line = { border }
    for _, seg in ipairs(row) do
      line[#line + 1] = { seg[1], color_hl(seg[2]) }
    end
    virt[#virt + 1] = line
  end
  return virt
end

--- Box style: "│ " before every content line and "│" at the right edge.
local function box_sides(buf, cell, width, boxed, hl)
  if cell.last < cell.first then
    return
  end
  local lines = api.nvim_buf_get_lines(buf, cell.first, cell.last + 1, false)
  for i, line in ipairs(lines) do
    local row = cell.first + i - 1
    -- right_gravity = false: text typed at column 0 goes after the border, not before it
    api.nvim_buf_set_extmark(buf, M.ns, row, 0, {
      virt_text = { { boxed and "│ " or "  ", hl } },
      virt_text_pos = "inline",
      right_gravity = false,
    })
    local concealed = cell.type ~= "code" and #(line:match("^# ?") or "") or 0
    -- skip the right edge on lines that reach it instead of covering their text
    if boxed and vim.fn.strdisplaywidth(line) - concealed + 2 < width - 1 then
      api.nvim_buf_set_extmark(buf, M.ns, row, 0, {
        virt_text = { { "│", hl } },
        virt_text_win_col = width - 1,
      })
    end
  end
end

--- Redraw every decoration in the buffer.
--- cells: result of folio.cells(), bst: buffer state, opts: config,
--- get_plot(data, mime, width): cached plot or nil (requests it in the background),
--- active: index of the cell under the cursor
function M.render(buf, bst, cells, opts, get_plot, active)
  if not api.nvim_buf_is_valid(buf) then
    return
  end
  api.nvim_buf_clear_namespace(buf, M.ns, 0, -1)
  local width = text_width(buf)
  local kernel = bst.kernel or { name = bst.kernel_name, state = "stopped" }
  local style = STYLES[opts.style] or STYLES.box
  local box = style.bottom ~= nil
  -- the toolbar already shows the kernel state
  local status_cell = not opts.toolbar and 1 or nil

  for i, cell in ipairs(cells) do
    local st = cell.key and bst.cells[cell.key] or {}
    local hl = i == active and "FolioBorderActive" or "FolioBorder"
    -- like Jupyter, markdown cells only get a frame while you're in them
    local boxed = box and (cell.type == "code" or i == active)

    if cell.header then
      local virt_text
      if box and not boxed then
        -- frameless: blank out the "# %%" line, but keep the kernel status on the first one
        virt_text = {}
        local used = 0
        if i == status_cell then
          virt_text = {
            { " " .. (kernel.label and kernel:label() or kernel.name) .. " ", "FolioMuted" },
            { "● " .. kernel.state, KERNEL_HL[kernel.state] or "FolioMuted" },
          }
          used = vim.fn.strdisplaywidth(virt_text[1][1] .. virt_text[2][1])
        end
        table.insert(virt_text, 1, { string.rep(" ", math.max(0, width - used)), "Normal" })
      else
        virt_text = header_chunks(cell, st, width, i == status_cell and kernel or nil, style, hl)
      end
      api.nvim_buf_set_extmark(buf, M.ns, cell.header, 0, {
        virt_text = virt_text,
        virt_text_pos = "overlay",
        hl_mode = "combine",
        virt_lines_above = i > 1 or nil,
        virt_lines = i > 1 and { { { "", "" } } } or nil,
      })
    end

    local below = {} -- virtual lines under the cell: bottom border, then outputs
    local rendered = cell.type ~= "code" and opts.markdown ~= false and i ~= active
    if box and not rendered then
      box_sides(buf, cell, width, boxed, hl)
      if boxed then
        local b = style.bottom
        below[1] = { { b[1] .. string.rep(b[2], width - 2) .. b[3], hl } }
      end
    end
    local gutter = box and { "  ", "Normal" } or { "│ ", "FolioOutputBorder" }

    if cell.type ~= "code" then
      if rendered then
        render_markdown(buf, cell, width - (box and 3 or 1), box and "  " or "", width)
      else
        style_markdown(buf, cell)
      end
    elseif st.outputs and #st.outputs > 0 then
      local out = M.output_lines(st.outputs, opts, width - 3)
      local max, shown, hidden = opts.max_output_lines, 0, 0
      local virt = below
      for _, l in ipairs(out) do
        if l.table then
          -- tables are already cut to max_rows, so they don't count towards max_output_lines
          for _, tl in ipairs(M.table_lines(l.table, text_width(buf) - 2, opts.tables.max_cell_width)) do
            table.insert(tl, 1, gutter)
            virt[#virt + 1] = tl
          end
        elseif l.kitty then
          local img = require("folio.images").lines(l.kitty, M.plot_width(buf, opts), opts.plot.max_height, gutter)
          vim.list_extend(virt, img or { { gutter, { "[image/png]", "FolioMuted" } } })
        elseif l.image then
          -- plots don't count towards max_output_lines
          vim.list_extend(virt, M.plot_lines(get_plot(l.image, l.mime, M.plot_width(buf, opts)), gutter))
        elseif shown < max then
          shown = shown + 1
          if l.chunks then
            virt[#virt + 1] = { gutter, unpack(l.chunks) }
          else
            virt[#virt + 1] = { gutter, { l[1], l[2] } }
          end
        else
          hidden = hidden + 1
        end
      end
      if hidden > 0 then
        virt[#virt + 1] = {
          gutter,
          { ("… %d more lines (:NbOutput)"):format(hidden), "FolioMuted" },
        }
      end
    end
    if #below > 0 then
      local row = math.max(cell.last, cell.header or cell.first)
      api.nvim_buf_set_extmark(buf, M.ns, row, 0, { virt_lines = below })
    end
  end
end

return M
