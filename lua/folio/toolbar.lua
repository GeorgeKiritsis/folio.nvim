-- Jupyter-like toolbar in the window bar, with clickable buttons.
local api = vim.api

local M = {}

-- id is passed back by the click handler (the %N@ "minwid").
local BUTTONS = {
  { id = 1, icon = "▶", label = "Run", action = "run_and_next" },
  { id = 2, icon = "▶▶", label = "Run all", action = "run_all" },
  { id = 3, icon = "■", label = "Stop", action = "interrupt" },
  { id = 4, icon = "↻", label = "Restart", action = "restart" },
  { id = 5, icon = "✕", label = "Clear", action = "clear" },
  { id = 6, icon = "+", label = "Cell", action = "new_below" },
  { id = 9, icon = "≡", label = "Vars", action = "variables" },
}
local TYPE_BUTTON, KERNEL_BUTTON = 7, 8

local KERNEL_MENU = {
  { "Change kernel / env…", "pick_kernel" },
  { "Connect to a running kernel…", "connect" },
  { "Interrupt", "interrupt" },
  { "Restart", "restart" },
  { "Restart & run all", "restart_run_all" },
  { "Clear all outputs", "clear_all" },
  { "Shut down kernel", "shutdown" },
}

local function button(id, text, hl)
  return ("%%%d@v:lua.FolioToolbarClick@%%#%s# %s %%X%%#FolioToolbar# "):format(id, hl or "FolioToolbarButton", text)
end

--- 'winbar' expression for notebook windows.
function M.render()
  -- statusline_winid isn't set when :redrawstatus evaluates the bar
  local win = vim.g.statusline_winid or api.nvim_get_current_win()
  local folio = require("folio")
  local bst = folio.buffers[api.nvim_win_get_buf(win)]
  if not bst then
    return ""
  end
  local cell_type = bst.active_type == "markdown" and "Markdown" or "Code"
  local state = bst.kernel and bst.kernel.state or "stopped"
  local label = bst.kernel and bst.kernel:label() or bst.kernel_name

  -- when it doesn't fit, the kernel name goes first, then the button labels
  local full = 1 + #"Markdown ▾" + 3 + vim.fn.strdisplaywidth(" ● " .. state) + 1
  for _, b in ipairs(BUTTONS) do
    full = full + vim.fn.strdisplaywidth(b.icon .. " " .. b.label) + 3
  end
  local width = api.nvim_win_get_width(win)
  local compact = width < full
  if compact or width < full + vim.fn.strdisplaywidth(label) then
    label = ""
  end

  local parts = { "%#FolioToolbar# " }
  for _, b in ipairs(BUTTONS) do
    parts[#parts + 1] = button(b.id, compact and b.icon or (b.icon .. " " .. b.label))
  end
  parts[#parts + 1] = button(TYPE_BUTTON, (compact and cell_type:sub(1, 2) or cell_type) .. " ▾")

  if bst.scribe then
    local hl = ({ running = "FolioKernelBusy", ok = "FolioKernelIdle" })[bst.scribe] or "FolioKernelDead"
    parts[#parts + 1] = ("%%#FolioMuted# Scribe %%#%s#● %s "):format(hl, bst.scribe)
  end
  parts[#parts + 1] = "%="
  parts[#parts + 1] = ("%%%d@v:lua.FolioToolbarClick@%%#FolioMuted#%s %%#%s#● %s %%X"):format(
    KERNEL_BUTTON,
    label,
    require("folio.ui").kernel_hl(state),
    state
  )
  return table.concat(parts)
end

M.EXPR = "%{%v:lua.require'folio.toolbar'.render()%}"

--- Run a toolbar action on the current buffer.
function M.press(id)
  local A = require("folio").actions
  for _, b in ipairs(BUTTONS) do
    if b.id == id then
      return A[b.action]()
    end
  end
  if id == TYPE_BUTTON then
    return A.toggle_type()
  elseif id == KERNEL_BUTTON then
    vim.ui.select(KERNEL_MENU, {
      prompt = "Kernel",
      format_item = function(item)
        return item[1]
      end,
    }, function(item)
      if item then
        A[item[2]]()
      end
    end)
  end
end

-- Click handler for the %@ regions; clicks go to the window whose bar was clicked.
function _G.FolioToolbarClick(id, _, _, _)
  local pos = vim.fn.getmousepos()
  if pos.winid ~= 0 and pos.winid ~= api.nvim_get_current_win() then
    api.nvim_set_current_win(pos.winid)
  end
  M.press(id)
end

--- Show the toolbar in `win` for the notebook buffer only (window-local to that buffer).
function M.attach(win)
  vim.wo[win][0].winbar = M.EXPR
end

return M
