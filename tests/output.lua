-- Real images (kitty protocol), export and strip-outputs (no kernel needed):
--   FOLIO_PYTHON=.venv/bin/python nvim --headless -u NONE -l tests/output.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local folio = require("folio")
folio.setup({ python = vim.env.FOLIO_PYTHON or "python3" })
local images = require("folio.images")
local ui = require("folio.ui")

local failures = 0
local function check(name, cond, extra)
  print((cond and "ok   " or "FAIL ") .. name .. (cond and "" or ("  " .. vim.inspect(extra))))
  if not cond then
    failures = failures + 1
  end
end

-- escape sequences go here instead of the terminal
local sent = {}
images.write = function(data)
  sent[#sent + 1] = data
end

-- a saved matplotlib plot
local demo = vim.json.decode(table.concat(vim.fn.readfile("tests/fixtures/plot.ipynb"), "\n"))
local png
for _, cell in ipairs(demo.cells) do
  for _, o in ipairs(cell.outputs or {}) do
    if o.data and o.data["image/png"] then
      png = png or o.data
    end
  end
end
check("fixture has a saved png", png ~= nil)

-- 1. placeholders ----------------------------------------------------------------
local PH = "\u{10EEEE}"
local lines = images.lines(png, 40, 30, { "  ", "Normal" })
check("image lines returned", lines and #lines > 3, lines and #lines)
local first = lines[1][2]
local n = select(2, first[1]:gsub(PH, ""))
check("40 placeholder cells per line", n == 40, n)
check("row/column diacritics on each cell", first[1]:sub(1, 8) == PH .. "\u{305}" .. "\u{305}", first[1]:sub(1, 12))
check("second row uses the second diacritic", lines[2][2][1]:sub(1, 6) == PH .. "\u{30D}")
local id = tonumber(first[2]:match("FolioImage(%d+)"))
local fg = vim.api.nvim_get_hl(0, { name = first[2] }).fg
check("foreground color is the image id", id and fg == id, { id = id, fg = fg })
local all = table.concat(sent)
check("png transmitted once, chunked", all:find("\27_Ga=t,f=100,q=2,i=" .. id .. ",m=1;", 1, true) ~= nil, all:sub(1, 60))
check("virtual placement with its size", all:find(("a=p,U=1,i=%d,c=40,r=%d"):format(id, #lines), 1, true) ~= nil)
local before = #sent
images.lines(png, 40, 30, { "  ", "Normal" })
check("same image, same size: nothing sent again", #sent == before)
images.lines(png, 20, 30, { "  ", "Normal" })
check("new size: placed again, not sent again", #sent == before + 2 and sent[#sent]:find("c=20", 1, true))
local tall = images.lines(png, 200, 5, { "", "Normal" })
check("max rows respected (width shrinks to keep the shape)", #tall == 5 and select(2, tall[1][2][1]:gsub(PH, "")) < 200)

-- in tmux every sequence is wrapped in a passthrough (a fresh module, writing to a fake tty)
vim.env.TMUX = "/tmp/tmux-1/default,1,0"
local term = vim.env.TERM
vim.env.TERM = "tmux-256color"
do
  local captured
  local orig = vim.uv.fs_write
  vim.uv.fs_write = function(fd, d)
    captured = fd == 1 and (captured or d) or captured
    return #d
  end
  package.loaded["folio.images"] = nil
  local fresh = require("folio.images")
  fresh.lines({ ["image/png"] = png["image/png"] }, 10, 10, { "", "Normal" })
  check("tmux passthrough with doubled ESCs", captured and captured:sub(1, 8) == "\27Ptmux;\27"
    and captured:sub(-2) == "\27\\" and captured:find("\27\27_G", 1, true), captured and captured:sub(1, 30))
  vim.uv.fs_write = orig
  package.loaded["folio.images"] = images
end
vim.env.TMUX = nil
vim.env.TERM = term

-- the terminal is non-blocking: writes can be partial or fail with EAGAIN; nothing may be lost
do
  local got, calls = {}, 0
  local orig = vim.uv.fs_write
  vim.uv.fs_write = function(_, d)
    calls = calls + 1
    if calls % 3 == 0 then
      return nil, "EAGAIN"
    end
    local n = math.min(#d, 1000)
    got[#got + 1] = d:sub(1, n)
    return n
  end
  package.loaded["folio.images"] = nil
  local fresh = require("folio.images")
  local data = string.rep("0123456789", 1000)
  fresh.write(data)
  vim.uv.fs_write = orig
  package.loaded["folio.images"] = images
  check("partial writes are completed", table.concat(got) == data, #table.concat(got))
end

-- 2. in a notebook ---------------------------------------------------------------
vim.o.termguicolors = true
local tmp = vim.fn.tempname() .. ".ipynb"
vim.fn.writefile(vim.fn.readfile("tests/fixtures/plot.ipynb"), tmp)
vim.g.maplocalleader = ","
folio.config.keymaps.prefix = "<localleader>j"
folio.config.keymaps.clear = "<leader>xc"
vim.cmd("edit " .. tmp)
local buf = vim.api.nvim_get_current_buf()

-- keymaps: one prefix moves the <prefix> keys, full keys stay as given
local function mapped(lhs, mode)
  return vim.fn.maparg(lhs, mode or "n", false, true).desc
end
check("keymap prefix applied", mapped(",ja") == "folio: run all cells" and mapped(",jn") ~= nil, mapped(",ja"))
check("old prefix not mapped", mapped("<leader>na") == nil)
check("full keys kept", mapped("<leader>xc") == "folio: clear cell output" and mapped("<S-CR>") ~= nil)
check("prefix keys not in insert mode", mapped(",jn", "i") == nil and mapped("<S-CR>", "i") ~= nil)
local function count(pattern)
  local c = 0
  for _, mk in ipairs(vim.api.nvim_buf_get_extmarks(buf, ui.ns, 0, -1, { details = true })) do
    for _, vl in ipairs(mk[4].virt_lines or {}) do
      for _, chunk in ipairs(vl) do
        if chunk[1]:find(pattern) then
          c = c + 1
          break
        end
      end
    end
  end
  return c
end
vim.cmd("NbImages kitty")
vim.wait(300)
check("plots shown as kitty placeholders", count(PH) > 5, count(PH))
check("no braille for them", count("\226[\160-\163]") == 0, count("\226[\160-\163]"))
vim.cmd("NbImages braille")
check("back to braille", vim.wait(15000, function()
  return count("\226[\160-\163]") > 5
end, 50) and count(PH) == 0)

-- 3. strip outputs on save -------------------------------------------------------
folio.config.strip_outputs = true
vim.cmd("silent write")
local saved = vim.json.decode(table.concat(vim.fn.readfile(tmp), "\n"))
local outputs, counts = 0, 0
for _, cell in ipairs(saved.cells) do
  outputs = outputs + #(cell.outputs or {})
  counts = counts + ((cell.execution_count ~= nil and cell.execution_count ~= vim.NIL) and 1 or 0)
end
check("saved without outputs or counts", outputs == 0 and counts == 0, { outputs, counts })
local kept = 0
for _, st in pairs(folio.buffers[buf].cells) do
  kept = kept + #(st.outputs or {})
end
check("outputs still in the buffer", kept > 0, kept)
folio.config.strip_outputs = false

-- 4. export ----------------------------------------------------------------------
local stem = vim.fn.fnamemodify(tmp, ":r")
vim.cmd("NbExport py")
local py = vim.fn.readfile(stem .. ".py")
check("export py: percent format", py[3] == "#   jupytext:" and vim.tbl_contains(py, "# %%"), py[1])
vim.cmd("NbExport ipynb")
local stripped = vim.json.decode(table.concat(vim.fn.readfile(stem .. ".stripped.ipynb"), "\n"))
check("export ipynb: stripped copy", #stripped.cells == #saved.cells and #(stripped.cells[2].outputs or {}) == 0)
local has_nbconvert = vim.system({ folio.config.python, "-c", "import nbconvert" }):wait().code == 0
if has_nbconvert then
  vim.cmd("NbExport html")
  -- the file shows up before nbconvert has finished writing it
  local html = ""
  check("export html via nbconvert", vim.wait(60000, function()
    html = vim.fn.filereadable(stem .. ".html") == 1 and table.concat(vim.fn.readfile(stem .. ".html"), "\n") or ""
    return html:find("</html>", 1, true) ~= nil
  end, 100))
  check("html has the plots", html:find("data:image/png;base64", 1, true) ~= nil)
else
  print("skip export html (no nbconvert)")
end

print(failures == 0 and "ALL PASSED" or (failures .. " FAILED"))
vim.cmd(failures == 0 and "qa!" or "cq!")
