-- Decorations: cell header bars, inline outputs, markdown styling.
local api = vim.api
local nb = require("folio.notebook")

local M = {}

M.ns = api.nvim_create_namespace("folio_ui")

local LINKS = {
  FolioBorder = "FloatBorder",
  FolioCount = "Number",
  FolioRunning = "DiagnosticWarn",
  FolioLabel = "Special",
  FolioOutput = "Normal",
  FolioOutputBorder = "FloatBorder",
  FolioStderr = "DiagnosticWarn",
  FolioError = "DiagnosticError",
  FolioMuted = "Comment",
  FolioMarkdown = "Normal",
  FolioMarkdownHeading = "Title",
  FolioKernelIdle = "DiagnosticOk",
  FolioKernelBusy = "DiagnosticWarn",
  FolioKernelDead = "DiagnosticError",
}

function M.highlights()
  for group, link in pairs(LINKS) do
    api.nvim_set_hl(0, group, { link = link, default = true })
  end
end

local KERNEL_HL = {
  idle = "FolioKernelIdle",
  busy = "FolioKernelBusy",
  starting = "FolioKernelBusy",
  restarting = "FolioKernelBusy",
  dead = "FolioKernelDead",
  error = "FolioKernelDead",
}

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

local function data_lines(data)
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

--- Flatten a cell's outputs into { {text, hl}, ... }.
function M.output_lines(outputs)
  local lines = {}
  local function add(texts, hl)
    for _, t in ipairs(texts) do
      lines[#lines + 1] = { t, hl }
    end
  end
  for _, o in ipairs(outputs or {}) do
    local t = o.output_type
    if t == "stream" then
      add(text_lines(nb.join(o.text)), o.name == "stderr" and "FolioStderr" or "FolioOutput")
    elseif t == "execute_result" or t == "display_data" then
      add(data_lines(o.data or {}), "FolioOutput")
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

local function header_chunks(cell, st, width, kernel)
  local chunks, used = {}, 0
  local function push(text, hl)
    chunks[#chunks + 1] = { text, hl }
    used = used + vim.fn.strdisplaywidth(text)
  end
  push("━━ ", "FolioBorder")
  if cell.type == "code" then
    local count = st.running and "*" or (st.execution_count and tostring(st.execution_count) or " ")
    push("In [" .. count .. "]", st.running and "FolioRunning" or "FolioCount")
  else
    push(cell.type, "FolioLabel")
  end
  push(" ", "FolioBorder")

  local right = {}
  if kernel then
    local state = kernel.state
    right = {
      { " " .. kernel.name .. " ", "FolioMuted" },
      { "● " .. state, KERNEL_HL[state] or "FolioMuted" },
      { " ━━", "FolioBorder" },
    }
  end
  local rwidth = 0
  for _, c in ipairs(right) do
    rwidth = rwidth + vim.fn.strdisplaywidth(c[1])
  end
  push(string.rep("━", math.max(3, width - used - rwidth)), "FolioBorder")
  vim.list_extend(chunks, right)
  return chunks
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

--- Redraw every decoration in the buffer.
--- cells: result of folio.cells(), bst: buffer state, opts: config
function M.render(buf, bst, cells, opts)
  if not api.nvim_buf_is_valid(buf) then
    return
  end
  api.nvim_buf_clear_namespace(buf, M.ns, 0, -1)
  local width = text_width(buf)
  local kernel = bst.kernel or { name = bst.kernel_name, state = "stopped" }

  for i, cell in ipairs(cells) do
    local st = cell.key and bst.cells[cell.key] or {}

    if cell.header then
      api.nvim_buf_set_extmark(buf, M.ns, cell.header, 0, {
        virt_text = header_chunks(cell, st, width, i == 1 and kernel or nil),
        virt_text_pos = "overlay",
        hl_mode = "combine",
        virt_lines_above = i > 1 or nil,
        virt_lines = i > 1 and { { { "", "" } } } or nil,
      })
    end

    if cell.type ~= "code" then
      style_markdown(buf, cell)
    elseif st.outputs and #st.outputs > 0 then
      local out = M.output_lines(st.outputs)
      local max = opts.max_output_lines
      local virt = {}
      for j, l in ipairs(out) do
        if j > max then
          virt[#virt + 1] = {
            { "│ ", "FolioOutputBorder" },
            { ("… %d more lines (:NbOutput)"):format(#out - max), "FolioMuted" },
          }
          break
        end
        virt[#virt + 1] = { { "│ ", "FolioOutputBorder" }, { l[1], l[2] } }
      end
      if #virt > 0 then
        local row = math.max(cell.last, cell.header or cell.first)
        api.nvim_buf_set_extmark(buf, M.ns, row, 0, { virt_lines = virt })
      end
    end
  end
end

return M
