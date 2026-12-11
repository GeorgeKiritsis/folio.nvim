-- Headless integration test:
--   FOLIO_PYTHON=.venv/bin/python nvim --headless -u NONE -l tests/run.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.cmd("runtime plugin/folio.lua")
local folio = require("folio")
folio.setup({ python = vim.env.FOLIO_PYTHON })

local failures = 0
local function check(name, cond, extra)
  print((cond and "ok   " or "FAIL ") .. name .. (cond and "" or ("  " .. vim.inspect(extra))))
  if not cond then
    failures = failures + 1
  end
end

-- Rows of virtual text that contain braille (U+2800..U+28FF is "\226\160\128".."\226\163\191").
local function braille_rows(buf)
  local n = 0
  for _, m in ipairs(vim.api.nvim_buf_get_extmarks(buf, require("folio.ui").ns, 0, -1, { details = true })) do
    for _, vl in ipairs(m[4].virt_lines or {}) do
      for _, chunk in ipairs(vl) do
        if chunk[1]:find("\226[\160-\163]") then
          n = n + 1
          break
        end
      end
    end
  end
  return n
end

local function wait_idle(buf, ms)
  return vim.wait(ms or 30000, function()
    local bst = folio.buffers[buf]
    return bst.kernel and bst.kernel.state == "idle" and next(bst.pending) == nil
  end, 50)
end

local tmp = vim.fn.tempname() .. ".ipynb"
vim.fn.writefile(vim.fn.readfile("examples/demo.ipynb"), tmp)

-- 1. open ---------------------------------------------------------------
vim.cmd("edit " .. tmp)
local buf = vim.api.nvim_get_current_buf()
local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
check("buffer starts with markdown header", lines[1] == "# %% [markdown]", lines[1])
check("markdown is commented", lines[2] == "# # folio demo", lines[2])
check("filetype python", vim.bo.filetype == "python")
vim.cmd("filetype on | filetype detect")
check("filetype survives :filetype detect", vim.bo.filetype == "python", vim.bo.filetype)
check("8 cells parsed", #folio.cells(buf) == 8)
local ERR = 8 -- the ZeroDivisionError cell is last in the demo

-- 2. round trip without edits is byte-identical to Jupyter's own format ----
vim.cmd("silent write")
local same = table.concat(vim.fn.readfile(tmp), "\n") == table.concat(vim.fn.readfile("examples/demo.ipynb"), "\n")
check("round trip is byte-identical", same)
check("not modified after write", not vim.bo.modified)

-- 3. run a cell with execute_result ----------------------------------------
local cells = folio.cells(buf)
vim.api.nvim_win_set_cursor(0, { cells[2].first + 1, 0 })
folio.actions.run_and_next()
check("cursor moved to cell 3", vim.api.nvim_win_get_cursor(0)[1] == cells[3].first + 1)
check("kernel became idle", wait_idle(buf))
local st = folio.buffers[buf].cells[cells[2].key]
check("execution count set", st.execution_count == 1, st)
check("execute_result captured", st.outputs[1] and st.outputs[1].output_type == "execute_result", st.outputs)

-- 4. streaming output is merged into one stream output ---------------------
folio.actions.run()
wait_idle(buf)
st = folio.buffers[buf].cells[cells[3].key]
check("stream merged", #st.outputs == 1 and st.outputs[1].text == "hello 0\nhello 1\nhello 2\n", st.outputs)

-- 5. virtual lines render ----------------------------------------------------
vim.wait(100)
local marks = vim.api.nvim_buf_get_extmarks(buf, require("folio.ui").ns, 0, -1, { details = true })
local virt = 0
for _, m in ipairs(marks) do
  if m[4].virt_lines and #m[4].virt_lines > 1 then
    virt = virt + 1
  end
end
check("output virt_lines rendered", virt >= 1, virt)

-- 6. run all: the error cell aborts the cells after it, earlier cells run ----
vim.api.nvim_buf_set_lines(buf, -1, -1, false, { "# %%", "print('never')" })
folio.actions.run_all()
wait_idle(buf)
cells = folio.cells(buf)
local err = folio.buffers[buf].cells[cells[ERR].key]
local after = folio.buffers[buf].cells[cells[ERR + 1].key]
check("error captured", err.outputs[1] and err.outputs[1].ename == "ZeroDivisionError", err.outputs)
check("cell after error aborted", #after.outputs == 0 and not after.running and after.execution_count == nil, after)

-- 6b. matplotlib plots render as braille ------------------------------------
local plot_st = folio.buffers[buf].cells[cells[6].key]
local has_png = plot_st.outputs[1] and plot_st.outputs[1].data and plot_st.outputs[1].data["image/png"]
check("plot cell produced image/png", has_png ~= nil, plot_st.outputs)
check("plot cell has the vector braille too", plot_st.outputs[1].data["text/x-folio-braille"] ~= nil)
check("both plots drawn in braille", vim.wait(15000, function()
  return braille_rows(buf) > 20
end, 50), braille_rows(buf))

-- 7. interrupt ----------------------------------------------------------------
vim.api.nvim_buf_set_lines(buf, cells[ERR + 1].first, cells[ERR + 1].first + 1, false, { "import time; time.sleep(30)" })
vim.api.nvim_win_set_cursor(0, { cells[ERR + 1].first + 1, 0 })
folio.actions.run()
vim.wait(1500)
folio.actions.interrupt()
check("interrupt finishes quickly", wait_idle(buf, 5000))
after = folio.buffers[buf].cells[cells[ERR + 1].key]
check("KeyboardInterrupt shown", after.outputs[1] and after.outputs[1].ename == "KeyboardInterrupt", after.outputs)

-- 8. toggle type + text objects ----------------------------------------------
vim.api.nvim_win_set_cursor(0, { cells[3].first + 1, 0 })
folio.actions.toggle_type()
lines = vim.api.nvim_buf_get_lines(buf, cells[3].header, cells[3].header + 2, false)
check("toggled to markdown", lines[1] == "# %% [markdown]" and lines[2] == "# for i in range(3):", lines)
folio.actions.toggle_type()
vim.api.nvim_win_set_cursor(0, { cells[3].first + 1, 0 })
vim.cmd("normal yic")
check("yic yanks cell body", vim.fn.getreg('"') == "for i in range(3):\n    print('hello', i)\n", vim.fn.getreg('"'))
local n = #folio.cells(buf)
vim.cmd("let &undolevels = &undolevels") -- close the undo block like typed input would
vim.cmd("normal dac")
check("dac deletes a cell", #folio.cells(buf) == n - 1)
vim.cmd("normal u")
check("undo restores the cell", #folio.cells(buf) == n)
-- the restored header should still own its outputs
cells = folio.cells(buf)
st = folio.buffers[buf].cells[cells[3].key]
check("undo keeps cell outputs", #st.outputs == 1, st)

-- 9. save with outputs, reload ---------------------------------------------------
vim.cmd("silent write")
local saved = vim.json.decode(table.concat(vim.fn.readfile(tmp), "\n"))
check("saved outputs", saved.cells[2].outputs[1].data["text/plain"] ~= nil, saved.cells[2])
check("saved execution_count", type(saved.cells[2].execution_count) == "number", saved.cells[2].execution_count)
check("saved ids kept", saved.cells[2].id == "a2")
vim.cmd("edit!")
cells = folio.cells(buf)
check("reload keeps outputs", #folio.buffers[buf].cells[cells[2].key].outputs == 1)

-- 9b. toolbar ---------------------------------------------------------------
local function winbar()
  return vim.api.nvim_eval_statusline(vim.wo.winbar, { winid = 0, use_winbar = true, maxwidth = 120 }).str
end
vim.o.columns = 120
-- full labels or (narrow window) icons only
check("toolbar shows its buttons", winbar():find("▶▶", 1, true) ~= nil, winbar())
check("toolbar shows the kernel state", winbar():find("idle", 1, true) ~= nil, winbar())
local n_before = #folio.cells(buf)
FolioToolbarClick(6, 1, "l", "    ") -- "+ Cell"
vim.cmd("stopinsert")
check("toolbar + Cell adds a cell", #folio.cells(buf) == n_before + 1)
vim.cmd("silent undo")

-- 9c. pandas tables ------------------------------------------------------------
vim.api.nvim_buf_set_lines(buf, -1, -1, false, { "# %%", "import pandas as pd", "pd.DataFrame({'a': range(100), 'b': 0.5})" })
vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(buf), 0 })
folio.actions.run()
wait_idle(buf)
local function virt_text()
  local all = {}
  for _, m in ipairs(vim.api.nvim_buf_get_extmarks(buf, require("folio.ui").ns, 0, -1, { details = true })) do
    for _, vl in ipairs(m[4].virt_lines or {}) do
      all[#all + 1] = table.concat(vim.tbl_map(function(c) return c[1] end, vl))
    end
  end
  return table.concat(all, "\n")
end
check("DataFrame drawn as a table", vim.wait(3000, function()
  return virt_text():find("╭", 1, true) ~= nil and virt_text():find("100 rows × 2 columns", 1, true) ~= nil
end), virt_text():sub(-400))
check("long frame cut with ┆", virt_text():find("┆", 1, true) ~= nil)

-- 10. saved plots show up in a fresh buffer without starting a kernel -------
vim.cmd("bwipeout!")
vim.cmd("edit " .. tmp)
buf = vim.api.nvim_get_current_buf()
check("saved plots render without running anything", vim.wait(15000, function()
  return braille_rows(buf) > 20
end, 50), braille_rows(buf))
local k = folio.buffers[buf].kernel
check("no kernel was started for that", not (k and k.started))

if k then
  k:shutdown(3000)
end
print(failures == 0 and "ALL PASSED" or (failures .. " FAILED"))
vim.cmd(failures == 0 and "qa!" or "cq!")
