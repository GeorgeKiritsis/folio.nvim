-- Headless tests for the data science features:
--   FOLIO_PYTHON=.venv/bin/python nvim --headless -u NONE -l tests/features.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.cmd("runtime plugin/folio.lua")
local folio = require("folio")
folio.setup({ python = vim.env.FOLIO_PYTHON })
local api = vim.api

local failures = 0
local function check(name, cond, extra)
  print((cond and "ok   " or "FAIL ") .. name .. (cond and "" or ("  " .. vim.inspect(extra))))
  if not cond then
    failures = failures + 1
  end
end

local function wait_idle(buf, ms)
  return vim.wait(ms or 30000, function()
    local bst = folio.buffers[buf]
    return bst.kernel and bst.kernel.state == "idle" and next(bst.pending) == nil
  end, 50)
end

local function virt_text(buf)
  local all = {}
  for _, m in ipairs(api.nvim_buf_get_extmarks(buf, require("folio.ui").ns, 0, -1, { details = true })) do
    local d = m[4]
    for _, vl in ipairs(d.virt_lines or {}) do
      all[#all + 1] = table.concat(vim.tbl_map(function(c)
        return c[1]
      end, vl))
    end
    if d.virt_text then
      all[#all + 1] = table.concat(vim.tbl_map(function(c)
        return c[1]
      end, d.virt_text))
    end
  end
  return table.concat(all, "\n")
end

local function goto_cell(buf, marker)
  for i, line in ipairs(api.nvim_buf_get_lines(buf, 0, -1, false)) do
    if line:find(marker, 1, true) then
      api.nvim_win_set_cursor(0, { i, #line })
      return i
    end
  end
  error("no line with " .. marker)
end

local function cell_state(buf, marker)
  local row = goto_cell(buf, marker) - 1
  for _, c in ipairs(folio.cells(buf)) do
    if row >= c.first and row <= c.last then
      return folio.buffers[buf].cells[c.key], c
    end
  end
end

-- a notebook written from scratch
local tmp = vim.fn.tempname() .. ".ipynb"
local function code(src)
  return { cell_type = "code", metadata = vim.empty_dict(), execution_count = vim.NIL, outputs = {}, source = src }
end
local nbdoc = {
  cells = {
    code("import numpy as np, pandas as pd\ndf = pd.DataFrame({'alpha': range(500), 'beta': [i % 7 for i in range(500)]})"),
    code("big = np.random.default_rng(0).normal(size=(1000, 3)).astype('float32')\nbig"),
    code("from IPython.display import display\nh = display('step 0', display_id=True)\nh.update('step 2')"),
    code("from tqdm.auto import tqdm\nfor _ in tqdm(range(50)): pass"),
    code("import time; time.sleep(1.2)  # timed"),
    code("df.al"), -- for completion; last, since running it raises and stops "run all"
  },
  metadata = { kernelspec = { name = "python3", display_name = "Python 3", language = "python" } },
  nbformat = 4,
  nbformat_minor = 5,
}
vim.fn.writefile({ vim.json.encode(nbdoc) }, tmp)
vim.cmd("edit " .. tmp)
local buf = api.nvim_get_current_buf()

folio.actions.run_all()
check("all cells ran", wait_idle(buf, 60000))
vim.wait(200)

-- M1: timing -------------------------------------------------------------------------
local st = cell_state(buf, "# timed")
check("elapsed time recorded", st.elapsed and st.elapsed > 1.1 and st.elapsed < 5, st.elapsed)
check("elapsed time in the header", virt_text(buf):find("· 1%.%ds") ~= nil)

-- M1: completion ------------------------------------------------------------------------
goto_cell(buf, "df.al")
local items
require("folio.cmp")._complete(buf, function(it)
  items = it
end)
vim.wait(3000, function()
  return items ~= nil
end)
local words = vim.tbl_map(function(i)
  return i.word
end, items or {})
check("kernel completion offers the column", vim.tbl_contains(words, "alpha"), words)

-- M1: hover -------------------------------------------------------------------------------
goto_cell(buf, "df.al")
api.nvim_win_set_cursor(0, { api.nvim_win_get_cursor(0)[1], 0 }) -- on "df"
local wins_before = #api.nvim_list_wins()
folio.actions.hover()
vim.wait(3000, function()
  return #api.nvim_list_wins() > wins_before
end)
local float_text = ""
for _, w in ipairs(api.nvim_list_wins()) do
  if api.nvim_win_get_config(w).relative ~= "" then
    float_text = table.concat(api.nvim_buf_get_lines(api.nvim_win_get_buf(w), 0, -1, false), "\n")
    api.nvim_win_close(w, true)
  end
end
check("hover shows the kernel's help", float_text:find("DataFrame", 1, true) ~= nil, float_text:sub(1, 200))

-- M3: arrays, live updates, tqdm -------------------------------------------------------------
local vt = virt_text(buf)
check("array summary", vt:find("ndarray float32 (1000, 3)", 1, true) ~= nil)
check("array stats", vt:find("· min %-?%d") ~= nil)
st = cell_state(buf, "h.update")
local shown = st.outputs[1] and st.outputs[1].data and st.outputs[1].data["text/plain"]
check("display handle updated in place", #st.outputs == 1 and folio and tostring(shown):find("step 2") ~= nil, st.outputs)
check("tqdm progress bar", vt:find("100%", 1, true) ~= nil and vt:find("50/50", 1, true) ~= nil)
local progress_hl = false
for _, m in ipairs(api.nvim_buf_get_extmarks(buf, require("folio.ui").ns, 0, -1, { details = true })) do
  for _, vl in ipairs(m[4].virt_lines or {}) do
    for _, c in ipairs(vl) do
      progress_hl = progress_hl or c[2] == "FolioProgress"
    end
  end
end
check("tqdm bar is colored", progress_hl)

-- M1: cell ops --------------------------------------------------------------------------------
local function order()
  return vim.tbl_map(function(c)
    return (api.nvim_buf_get_lines(buf, c.first, c.first + 1, false)[1] or ""):sub(1, 12)
  end, folio.cells(buf))
end
local before = order()
goto_cell(buf, "big = np")
vim.cmd("let &undolevels = &undolevels")
folio.actions.move_up()
local after = order()
check("move up swaps with the previous cell", after[1] == before[2] and after[2] == before[1], after)
st = cell_state(buf, "big = np")
check("moved cell keeps its outputs", #st.outputs > 0)
check("cursor stays in the moved cell", api.nvim_get_current_line():find("big", 1, true) ~= nil)
vim.cmd("let &undolevels = &undolevels")
vim.cmd("silent normal u")
check("undo restores the order", vim.deep_equal(order(), before), order())
local n = #folio.cells(buf)
goto_cell(buf, "h.update")
folio.actions.split()
check("split adds a cell", #folio.cells(buf) == n + 1)
goto_cell(buf, "from IPython.display")
folio.actions.merge()
check("merge removes it again", #folio.cells(buf) == n)

-- M2: variables ---------------------------------------------------------------------------------
folio.actions.variables()
local vars_buf = vim.fn.bufnr("folio://variables/" .. buf)
vim.wait(5000, function()
  return table.concat(api.nvim_buf_get_lines(vars_buf, 0, -1, false), "\n"):find("DataFrame", 1, true) ~= nil
end)
local vars_text = table.concat(api.nvim_buf_get_lines(vars_buf, 0, -1, false), "\n")
check("variables panel lists df", vars_text:find("df%s+DataFrame%s+500 × 2") ~= nil, vars_text)
check("variables panel lists big", vars_text:find("big%s+ndarray%s+1000 × 3%s+float32") ~= nil)
check("modules hidden from the panel", vars_text:find("\n np ", 1, true) == nil)
folio.actions.variables() -- close

-- M2: data viewer ---------------------------------------------------------------------------------
local v = require("folio.viewer").open(buf, "df")
vim.wait(5000, function()
  return v.total ~= nil
end)
check("viewer loads the first page", v.total == 500 and api.nvim_buf_line_count(v.buf) == 200, v.total)
check("viewer header in the winbar", vim.wo[v.win].winbar:find("alpha", 1, true) ~= nil)
api.nvim_win_set_cursor(v.win, { 190, 0 })
vim.api.nvim_exec_autocmds("CursorMoved", { buffer = v.buf })
vim.wait(5000, function()
  return v.loaded == 400
end)
check("viewer loads the next page near the end", v.loaded == 400, v.loaded)
-- sort by beta: put the cursor on that column and press s, then s again for descending
local header = v.header
local beta_col = vim.fn.strdisplaywidth(header:sub(1, header:find("beta", 1, true)))
api.nvim_win_set_cursor(v.win, { 1, #(api.nvim_buf_get_lines(v.buf, 0, 1, false)[1]:sub(1, 1)) })
vim.cmd("normal! 0" .. (beta_col - 1) .. "l")
vim.cmd("normal s")
vim.wait(5000, function()
  return not v.loading and v.sort == "beta"
end)
vim.cmd("normal s")
vim.wait(5000, function()
  return not v.loading and v.asc == false
end)
vim.wait(200)
local first = api.nvim_buf_get_lines(v.buf, 0, 1, false)[1]
check("viewer sorts descending", v.sort == "beta" and first:find("│%s+6 │$") ~= nil, first)
v.query = "beta == 3"
vim.cmd("normal r")
vim.wait(5000, function()
  return not v.loading and v.total == 71
end)
check("viewer filters with a pandas query", v.total == 71, v.total)
vim.cmd("tabclose")

-- M4: a second notebook attached to the same kernel --------------------------------------------------
local cf
folio.buffers[buf].kernel:eval_json("__import__('json').dumps(__import__('ipykernel').get_connection_file())", function(val)
  cf = val
end)
vim.wait(5000, function()
  return cf ~= nil
end)
local tmp2 = vim.fn.tempname() .. ".ipynb"
vim.fn.writefile({ vim.json.encode({ cells = { code("print(df.shape)") }, metadata = vim.empty_dict(), nbformat = 4, nbformat_minor = 5 }) }, tmp2)
vim.cmd("edit " .. tmp2)
local buf2 = api.nvim_get_current_buf()
folio.actions.connect(cf)
vim.wait(15000, function()
  return folio.buffers[buf2].kernel.state == "idle"
end)
goto_cell(buf2, "print(df.shape)")
folio.actions.run()
wait_idle(buf2)
st = cell_state(buf2, "print(df.shape)")
check("attached notebook sees the same kernel", st.outputs[1] and st.outputs[1].text == "(500, 2)\n", st.outputs)
check("toolbar shows the attached kernel", folio.buffers[buf2].kernel:label() == vim.fn.fnamemodify(cf, ":t:r"))
vim.cmd("bwipeout!")
vim.wait(1500)
vim.cmd("buffer " .. buf)
goto_cell(buf, "# timed")
folio.actions.run()
check("closing the attached notebook leaves the kernel running", wait_idle(buf, 15000))

-- M1: switching kernels -------------------------------------------------------------------------------
local real_select = vim.ui.select
local picked = false
vim.ui.select = function(items, _, on_choice)
  picked = true
  local pick
  for _, it in ipairs(items) do
    pick = pick or (it.kernel == "python3" and it.python == nil and it)
  end
  on_choice(pick or items[1])
end
folio.actions.pick_kernel()
vim.wait(10000, function()
  return picked
end)
vim.wait(20000, function()
  local k = folio.buffers[buf].kernel
  return k.state == "idle" and k.started
end)
vim.ui.select = real_select
goto_cell(buf, "df.al")
folio.actions.run()
wait_idle(buf)
st = cell_state(buf, "df.al")
check("switched kernel is fresh", st.outputs[1] and st.outputs[1].ename == "NameError", st.outputs)
local meta = folio.buffers[buf].nb.metadata
check("a kernelspec choice leaves no env in the metadata", meta.folio == nil and meta.kernelspec.name == "python3", meta)

folio.buffers[buf].kernel:shutdown(3000)
print(failures == 0 and "ALL PASSED" or (failures .. " FAILED"))
vim.cmd(failures == 0 and "qa!" or "cq!")
