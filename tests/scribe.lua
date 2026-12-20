-- Notebooks of a Scribe project run with `scribe --run-notebook` on save (no kernel needed):
--   FOLIO_PYTHON=.venv/bin/python nvim --headless -u NONE -l tests/scribe.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.cmd("runtime plugin/folio.lua")
local folio = require("folio")
folio.setup({ python = vim.env.FOLIO_PYTHON, scribe = { cmd = vim.fn.getcwd() .. "/tests/fake_scribe/scribe" } })
local api = vim.api

local failures = 0
local function check(name, cond, extra)
  print((cond and "ok   " or "FAIL ") .. name .. (cond and "" or ("  " .. vim.inspect(extra))))
  if not cond then
    failures = failures + 1
  end
end

local function virt_text(buf)
  local all = {}
  for _, m in ipairs(api.nvim_buf_get_extmarks(buf, require("folio.ui").ns, 0, -1, { details = true })) do
    for _, c in ipairs(m[4].virt_text or {}) do
      all[#all + 1] = c[1]
    end
  end
  return table.concat(all)
end

local log = vim.fn.tempname()
vim.env.FAKE_SCRIBE_LOG = log
local root = vim.fn.resolve(vim.fn.tempname())
vim.fn.mkdir(root .. "/.scribe", "p")
vim.fn.mkdir(root .. "/notebooks", "p")

local function notebook(path, cells)
  local doc = { nbformat = 4, nbformat_minor = 5, metadata = { kernelspec = { name = "python3" } }, cells = {} }
  for _, c in ipairs(cells) do
    doc.cells[#doc.cells + 1] = { cell_type = "code", source = c.source, metadata = c.metadata or vim.empty_dict(), outputs = {}, execution_count = vim.NIL }
  end
  vim.fn.writefile({ vim.json.encode(doc) }, path)
end

local function saved_cells(path)
  return vim.json.decode(table.concat(vim.fn.readfile(path), "\n")).cells
end

local function ran()
  return vim.fn.filereadable(log) == 1 and vim.fn.readfile(log) or nil
end

local function save_and_wait(buf)
  vim.fn.delete(log)
  vim.cmd.write()
  vim.wait(5000, function()
    local bst = folio.buffers[buf]
    return bst.scribe and bst.scribe ~= "running"
  end, 20)
end

-- 1. a figure cell and a value: saving runs the notebook with Scribe ------------------
local path = root .. "/notebooks/a.ipynb"
notebook(path, {
  { source = "import matplotlib.pyplot as plt\nplt.plot([1, 2])", metadata = { scribe = { figure = "fig-a" } } },
  { source = "nbval('answer', 42)" },
})
vim.cmd.edit(path)
local buf = api.nvim_get_current_buf()
vim.wait(200)
check("figure cell shows its id", virt_text(buf):find("→ fig-a", 1, true) ~= nil, virt_text(buf))

save_and_wait(buf)
check("ran with scribe", vim.deep_equal(ran(), { "--run-notebook", path, "--project", root }), ran())
check("status ok", folio.buffers[buf].scribe == "ok", folio.buffers[buf].scribe)
check("toolbar shows it", require("folio.toolbar").render():find("Scribe", 1, true) ~= nil)
check("figure metadata kept", saved_cells(path)[1].metadata.scribe.figure == "fig-a", saved_cells(path)[1].metadata)

-- 2. :NbFigure marks, renames and unmarks ------------------------------------------
api.nvim_win_set_cursor(0, { api.nvim_buf_line_count(buf), 0 }) -- the nbval cell
vim.cmd("NbFigure fig-b")
vim.wait(200)
check(":NbFigure marks the cell", vim.bo[buf].modified and virt_text(buf):find("→ fig-b", 1, true) ~= nil, virt_text(buf))
save_and_wait(buf)
check("marked cell saved", saved_cells(path)[2].metadata.scribe.figure == "fig-b", saved_cells(path)[2].metadata)
vim.cmd("NbFigure")
save_and_wait(buf)
local meta = saved_cells(path)[2].metadata
check(":NbFigure with no id unmarks", meta.scribe == nil, meta)

-- 3. a failing run ----------------------------------------------------------------
vim.env.FAKE_SCRIBE_FAIL = "1"
local errors = {}
local notify = vim.notify
vim.notify = function(msg, level)
  if level == vim.log.levels.ERROR then
    errors[#errors + 1] = msg
  end
end
save_and_wait(buf)
vim.notify = notify
vim.env.FAKE_SCRIBE_FAIL = nil
check("status failed", folio.buffers[buf].scribe == "failed", folio.buffers[buf].scribe)
check("says why", errors[1] and errors[1]:find("ValueError: bad data", 1, true) ~= nil, errors)

-- 4. nothing for the paper, or not a Scribe project: no run -------------------------
local plain = root .. "/notebooks/plain.ipynb"
notebook(plain, { { source = "x = 1" } })
vim.cmd.edit(plain)
vim.fn.delete(log)
vim.cmd.write()
vim.wait(300)
check("no run when nothing goes to the paper", ran() == nil, ran())

local outside = vim.fn.tempname() .. ".ipynb"
notebook(outside, { { source = "nbval('answer', 42)" } })
vim.cmd.edit(outside)
vim.fn.delete(log)
vim.cmd.write()
vim.wait(300)
check("no run outside a Scribe project", ran() == nil, ran())

local scribe = require("folio.scribe")
check("kernel starts in the project", scribe.kernel_cwd(path, folio.config.scribe) == root, scribe.kernel_cwd(path, folio.config.scribe))
check("outside a project: beside the notebook", scribe.kernel_cwd(outside, folio.config.scribe) == vim.fs.dirname(outside))
check("turned off: beside the notebook", scribe.kernel_cwd(path, { enabled = false }) == root .. "/notebooks")

-- 5. the kernel: started in the project, with nbval printing (needs FOLIO_PYTHON) --------
if vim.env.FOLIO_PYTHON then
  local kpath = root .. "/notebooks/kernel.ipynb"
  vim.fn.writefile({ "x" }, root .. "/marker.txt")
  notebook(kpath, { { source = "import os\nprint(os.path.exists('marker.txt'))\nnbval('answer', 42, unit='m')" } })
  vim.cmd.edit(kpath)
  local kbuf = api.nvim_get_current_buf()
  api.nvim_win_set_cursor(0, { 2, 0 })
  vim.cmd("NbRun")
  local text = ""
  vim.wait(60000, function()
    local bst = folio.buffers[kbuf]
    for _, st in pairs(bst.cells) do
      for _, o in ipairs(st.outputs or {}) do
        text = text .. (type(o.text) == "table" and table.concat(o.text) or o.text or "")
      end
    end
    return text:find("answer", 1, true) ~= nil or text:find("Error", 1, true) ~= nil
  end, 100)
  check("kernel runs in the project folder", text:find("True", 1, true) ~= nil, text)
  check("nbval prints in the kernel", text:find("answer = 42 m", 1, true) ~= nil, text)
  vim.cmd("NbShutdown")
else
  print("skip kernel checks (no FOLIO_PYTHON)")
end

local exports = require("folio.scribe").exports
check("my_nbval( isn't nbval(", not exports({ cells = { { cell_type = "code", source = "my_nbval('x', 1)" } } }))
check("source as a list of lines", exports({ cells = { { cell_type = "code", source = { "x = 1\n", "nbtable('t', rows)" } } } }))

print(failures == 0 and "ALL PASSED" or (failures .. " FAILED"))
vim.cmd(failures == 0 and "qa!" or "cq!")
