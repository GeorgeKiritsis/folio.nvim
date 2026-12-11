-- Data viewer: a DataFrame / Series / array (any expression) in its own tab, as plain text,
-- so search, yank and sideways scrolling just work. Rows come from the kernel page by page.
local api = vim.api

local M = {}

local PAGE = 200
local MAX_CELL = 40
local views = {} -- viewer buf -> view state
local dw = vim.fn.strdisplaywidth

local function cut(s, w)
  if dw(s) <= w then
    return s
  end
  return vim.fn.strcharpart(s, 0, w - 1) .. "…"
end

local function pad(s, w, right)
  local fill = string.rep(" ", math.max(0, w - dw(s)))
  return right and (fill .. s) or (s .. fill)
end

local function py(s)
  return s == nil and "None" or vim.json.encode(s) -- a valid Python string literal
end

-- Columns: index first, then the frame's columns.
local function columns_of(page)
  local cols = { { name = page.index_name or "", index = true } }
  for _, c in ipairs(page.columns) do
    cols[#cols + 1] = { name = c.name, numeric = c.numeric }
  end
  return cols
end

local function line_of(v, values)
  local parts = {}
  for j, c in ipairs(v.cols) do
    parts[j] = pad(cut(values[j] or "", MAX_CELL), c.width, c.numeric)
  end
  return "│ " .. table.concat(parts, " │ ") .. " │"
end

--- Header (column names) in the window bar, scrolled with the text, plus a summary.
local function update_bar(v)
  if not (v.win and api.nvim_win_is_valid(v.win)) then
    return
  end
  local leftcol = api.nvim_win_call(v.win, function()
    return vim.fn.winsaveview().leftcol
  end)
  local info = ("%d × %d"):format(v.total or 0, #v.cols - 1)
  if v.sort then
    info = info .. "  " .. (v.sort == "" and "index" or v.sort) .. (v.asc and " ↑" or " ↓")
  end
  if v.query then
    info = info .. "  filter: " .. v.query
  end
  info = " " .. info .. "  · s sort  f filter  d describe  q close "
  local width = api.nvim_win_get_width(v.win)
  local header = vim.fn.strcharpart(v.header or "", leftcol, math.max(0, width - dw(info)))
  header = header:gsub("%%", "%%%%")
  vim.wo[v.win][0].winbar = "%#FolioTableHeader#" .. header .. "%=%#FolioMuted#" .. info:gsub("%%", "%%%%")
end

local function set_lines(v, first, lines)
  vim.bo[v.buf].modifiable = true
  api.nvim_buf_set_lines(v.buf, first, -1, false, lines)
  vim.bo[v.buf].modifiable = false
end

local function fetch(v, start, cb)
  local bst = require("folio").buffers[v.nbuf]
  if not (bst and bst.kernel and bst.kernel.started) then
    return cb(nil, "the notebook's kernel isn't running")
  end
  local expr = ("__import__('folio_kernel')._page(%s, %d, %d, %s, %s, %s)"):format(
    py(v.expr), start, PAGE, py(v.sort), v.asc and "True" or "False", py(v.query))
  bst.kernel:eval_json(expr, cb)
end

local function load(v, reset)
  if v.loading then
    return
  end
  v.loading = true
  local start = reset and 0 or v.loaded
  fetch(v, start, function(page, err)
    v.loading = false
    if not api.nvim_buf_is_valid(v.buf) then
      return
    end
    if err then
      set_lines(v, 0, { "  " .. err })
      return
    end
    if reset then
      v.cols = columns_of(page)
      for _, c in ipairs(v.cols) do
        c.width = dw(cut(c.name, MAX_CELL))
      end
      for _, r in ipairs(page.rows) do
        v.cols[1].width = math.max(v.cols[1].width, dw(cut(r.index, MAX_CELL)))
        for j, cell in ipairs(r.cells) do
          v.cols[j + 1].width = math.max(v.cols[j + 1].width, dw(cut(cell, MAX_CELL)))
        end
      end
      v.header = line_of(v, vim.tbl_map(function(c)
        return c.name
      end, v.cols))
      v.loaded = 0
    end
    v.total = page.shape[1]
    local lines = {}
    for _, r in ipairs(page.rows) do
      lines[#lines + 1] = line_of(v, { r.index, unpack(r.cells) })
    end
    set_lines(v, start, lines)
    v.loaded = start + #lines
    update_bar(v)
  end)
end

-- Column under the cursor (by display column), as its name; "" for the index.
local function column_at_cursor(v)
  local vcol = vim.fn.virtcol(".")
  local x = 1 -- "│"
  for _, c in ipairs(v.cols) do
    local stop = x + c.width + 3
    if vcol <= stop then
      return c.index and "" or c.name
    end
    x = stop
  end
end

--- Open `expr` (a variable name or any expression) from notebook `nbuf` in a new tab.
function M.open(nbuf, expr)
  local bst = require("folio").buffers[nbuf]
  if not (bst and bst.kernel and bst.kernel.started) then
    return vim.notify("folio: run a cell first, the data lives in the kernel", vim.log.levels.WARN)
  end
  vim.cmd("tabnew")
  local v = {
    nbuf = nbuf,
    buf = api.nvim_get_current_buf(),
    win = api.nvim_get_current_win(),
    expr = expr,
    asc = true,
    loaded = 0,
    cols = {},
  }
  views[v.buf] = v
  vim.bo[v.buf].buftype = "nofile"
  vim.bo[v.buf].bufhidden = "wipe"
  vim.bo[v.buf].swapfile = false
  vim.bo[v.buf].modifiable = false
  vim.bo[v.buf].filetype = "folio_view"
  pcall(api.nvim_buf_set_name, v.buf, "folio://view/" .. expr)
  for opt, val in pairs({ wrap = false, number = false, relativenumber = false, signcolumn = "no",
    cursorline = true, list = false, foldcolumn = "0", spell = false, sidescrolloff = 4 }) do
    vim.wo[v.win][0][opt] = val
  end
  vim.fn.matchadd("FolioBorder", "│", 10, -1, { window = v.win })

  local function key(lhs, fn, desc)
    vim.keymap.set("n", lhs, fn, { buffer = v.buf, nowait = true, desc = "folio view: " .. desc })
  end
  key("q", "<cmd>tabclose<cr>", "close")
  key("r", function()
    load(v, true)
  end, "reload")
  key("s", function()
    local col = column_at_cursor(v)
    if col == nil then
      return
    end
    if v.sort == col and v.asc then
      v.asc = false
    elseif v.sort == col then
      v.sort, v.asc = nil, true
    else
      v.sort, v.asc = col, true
    end
    load(v, true)
  end, "sort by the column under the cursor (asc, desc, off)")
  key("f", function()
    vim.ui.input({ prompt = "filter (pandas query): ", default = v.query or "" }, function(input)
      if input == nil then
        return
      end
      v.query = input ~= "" and input or nil
      load(v, true)
    end)
  end, "filter rows")
  key("d", function()
    M.open(nbuf, "(" .. v.expr .. ").describe()")
  end, "describe()")

  local group = api.nvim_create_augroup("folio_view_" .. v.buf, { clear = true })
  api.nvim_create_autocmd("CursorMoved", {
    group = group,
    buffer = v.buf,
    callback = function()
      -- fetch the next page before the cursor reaches the end
      if v.total and v.loaded < v.total and api.nvim_win_get_cursor(0)[1] > v.loaded - 40 then
        load(v, false)
      end
    end,
  })
  api.nvim_create_autocmd({ "WinScrolled", "WinResized" }, {
    group = group,
    callback = function()
      update_bar(v)
    end,
  })
  api.nvim_create_autocmd("BufWipeout", {
    group = group,
    buffer = v.buf,
    callback = function()
      views[v.buf] = nil
      api.nvim_del_augroup_by_id(group)
    end,
  })
  load(v, true)
  return v
end

M._views = views -- for tests

return M
