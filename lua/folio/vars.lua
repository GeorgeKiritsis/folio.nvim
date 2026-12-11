-- Variable explorer: the kernel's variables in a side panel, refreshed after every run.
local api = vim.api

local M = {}

local panels = {} -- notebook buf -> { buf, win, rows = {[line] = var} }
local NS = api.nvim_create_namespace("folio_vars")
local dw = vim.fn.strdisplaywidth

local COLUMNS = {
  { key = "name", title = "name", max = 24, hl = "Identifier" },
  { key = "type", title = "type", max = 14, hl = "FolioLabel" },
  { key = "shape", title = "shape", max = 18, hl = "FolioCount" },
  { key = "dtype", title = "dtype", max = 14, hl = "FolioMuted" },
  { key = "size", title = "size", max = 9, hl = "FolioMuted", right = true },
  { key = "value", title = "value", max = 60, hl = "FolioOutput" },
}

local function human(n)
  if type(n) ~= "number" then
    return ""
  end
  for _, unit in ipairs({ "B", "KB", "MB", "GB" }) do
    if n < 1024 or unit == "GB" then
      return unit == "B" and ("%d B"):format(n) or ("%.1f %s"):format(n, unit)
    end
    n = n / 1024
  end
end

local function cut(s, w)
  s = tostring(s or "")
  if dw(s) <= w then
    return s
  end
  return vim.fn.strcharpart(s, 0, w - 1) .. "…"
end

local function set_lines(p, lines)
  vim.bo[p.buf].modifiable = true
  api.nvim_buf_set_lines(p.buf, 0, -1, false, lines)
  vim.bo[p.buf].modifiable = false
end

local function render(p, vars)
  local cells = {}
  for i, v in ipairs(vars) do
    v.size_text = human(v.size)
    cells[i] = {}
    for j, c in ipairs(COLUMNS) do
      cells[i][j] = cut(c.key == "size" and v.size_text or v[c.key], c.max)
    end
  end
  local widths = {}
  for j, c in ipairs(COLUMNS) do
    widths[j] = dw(c.title)
    for i = 1, #cells do
      widths[j] = math.max(widths[j], dw(cells[i][j]))
    end
  end
  -- one line, plus the byte span of each column for highlighting
  local function row(values)
    local text, spans = " ", {}
    for j, c in ipairs(COLUMNS) do
      local fill = string.rep(" ", widths[j] - dw(values[j]))
      local cell = c.right and (fill .. values[j]) or (values[j] .. fill)
      spans[j] = { #text, #text + #cell }
      text = text .. cell .. (j < #COLUMNS and "  " or "")
    end
    return text, spans
  end

  local titles = vim.tbl_map(function(c)
    return c.title
  end, COLUMNS)
  local lines, spans = { (row(titles)) }, {}
  p.rows = {}
  for i, v in ipairs(vars) do
    lines[#lines + 1], spans[#lines + 1] = row(cells[i])
    p.rows[#lines] = v
  end
  if #vars == 0 then
    lines[#lines + 1] = " (no variables yet)"
  end
  set_lines(p, lines)

  api.nvim_buf_clear_namespace(p.buf, NS, 0, -1)
  api.nvim_buf_set_extmark(p.buf, NS, 0, 0, { end_col = #lines[1], hl_group = "FolioTableHeader" })
  for l, v in pairs(p.rows) do
    for j, c in ipairs(COLUMNS) do
      local hl = (c.key == "name" and v.viewable) and "FolioCount" or c.hl
      local span = spans[l][j]
      api.nvim_buf_set_extmark(p.buf, NS, l - 1, span[1], { end_col = span[2], hl_group = hl })
    end
  end
end

local function message(p, text)
  set_lines(p, { " " .. text })
end

function M.refresh(nbuf)
  local p = panels[nbuf]
  if not p or not api.nvim_buf_is_valid(p.buf) then
    return
  end
  local bst = require("folio").buffers[nbuf]
  if not (bst and bst.kernel and bst.kernel.started) then
    return message(p, "(start the kernel: run a cell)")
  end
  bst.kernel:eval_json("__import__('folio_kernel')._vars()", function(vars, err)
    if not api.nvim_buf_is_valid(p.buf) then
      return
    end
    if err then
      return message(p, "(" .. err .. ")")
    end
    render(p, vars)
  end)
end

local function open_var(nbuf)
  local p = panels[nbuf]
  local v = p and p.rows[api.nvim_win_get_cursor(0)[1]]
  if not v then
    return
  end
  if v.viewable then
    return require("folio.viewer").open(nbuf, v.name)
  end
  local bst = require("folio").buffers[nbuf]
  bst.kernel:ask("inspect", { code = v.name, cursor_pos = #v.name }, function(r)
    local text = r.found and r.text or v.value
    local lines = vim.split((text or ""):gsub("\27%[[%d;?]*[A-Za-z]", ""), "\n", { plain = true })
    vim.lsp.util.open_floating_preview(lines, "text", { border = "rounded", max_width = 90, max_height = 30 })
  end)
end

--- Open or close the variable panel for notebook `nbuf`.
function M.toggle(nbuf)
  local p = panels[nbuf]
  if p and p.win and api.nvim_win_is_valid(p.win) then
    api.nvim_win_close(p.win, true)
    p.win = nil
    return
  end
  local from = api.nvim_get_current_win()
  if not (p and api.nvim_buf_is_valid(p.buf)) then
    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = "hide"
    vim.bo[buf].filetype = "folio_vars"
    vim.bo[buf].modifiable = false
    api.nvim_buf_set_name(buf, "folio://variables/" .. nbuf)
    p = { buf = buf, rows = {} }
    panels[nbuf] = p
    local function key(lhs, fn, desc)
      vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, desc = "folio vars: " .. desc })
    end
    key("q", function()
      M.toggle(nbuf)
    end, "close")
    key("r", function()
      M.refresh(nbuf)
    end, "refresh")
    key("<CR>", function()
      open_var(nbuf)
    end, "view / inspect")
  end
  vim.cmd("botright vsplit")
  p.win = api.nvim_get_current_win()
  api.nvim_win_set_buf(p.win, p.buf)
  api.nvim_win_set_width(p.win, math.max(50, math.min(80, math.floor(vim.o.columns * 0.4))))
  for opt, val in pairs({ wrap = false, number = false, relativenumber = false, signcolumn = "no",
    winfixwidth = true, cursorline = true, list = false, foldcolumn = "0", spell = false }) do
    vim.wo[p.win][0][opt] = val
  end
  vim.wo[p.win][0].winbar = "%#FolioToolbar# variables %#FolioMuted#%=<CR> open · r · q "
  api.nvim_set_current_win(from)
  M.refresh(nbuf)
end

function M.is_open(nbuf)
  local p = panels[nbuf]
  return p ~= nil and p.win ~= nil and api.nvim_win_is_valid(p.win)
end

return M
