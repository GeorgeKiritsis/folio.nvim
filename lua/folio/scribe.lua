-- Scribe projects (https://github.com/Scribe-IDE/Scribe, a LaTeX editor whose papers take their
-- figures and numbers from notebooks). A notebook saved inside one (a folder with .scribe/) that
-- makes something for the paper (a cell marked with :NbFigure, or nbval / nbtable / nbmath) is
-- run with `scribe --run-notebook`: its figures and values reach the paper, and an open Scribe
-- compiles it.
local M = {}

--- The Scribe project `path` is in, or nil.
function M.project(path)
  local found = vim.fs.find(".scribe", { upward = true, type = "directory", path = vim.fs.dirname(path) })[1]
  return found and vim.fs.dirname(found) or nil
end

--- Where the kernel of the notebook at `path` starts: the project's folder in a Scribe project,
--- as in Scribe (its runs and its kernel start there, so `data/x.csv` means the same file in
--- both), else the notebook's own folder.
function M.kernel_cwd(path, config)
  local root = config and config.enabled ~= false and M.project(path)
  return root or vim.fs.dirname(path)
end

local APP = "Scribe.app/Contents/MacOS/scribe"

--- The scribe command as a list, or nil: `cmd` from the config, else on PATH, else the macOS app.
function M.command(cmd)
  if cmd then
    return type(cmd) == "table" and cmd or { cmd }
  end
  for _, c in ipairs({ "scribe", "/Applications/" .. APP, vim.fn.expand("~/Applications/") .. APP }) do
    if vim.fn.executable(c) == 1 then
      return { c }
    end
  end
end

--- The figure id of a cell's metadata, or nil.
function M.figure(metadata)
  local scribe = type(metadata) == "table" and metadata.scribe
  return type(scribe) == "table" and type(scribe.figure) == "string" and scribe.figure or nil
end

local function source(cell)
  return type(cell.source) == "table" and table.concat(cell.source) or cell.source or ""
end

--- True if the nbformat document makes something for the paper.
function M.exports(doc)
  for _, cell in ipairs(doc.cells or {}) do
    if cell.cell_type == "code" then
      if M.figure(cell.metadata) then
        return true
      end
      local text = "\n" .. source(cell)
      for _, call in ipairs({ "nbval", "nbtable", "nbmath" }) do
        if text:find("[^%w_.]" .. call .. "%s*%(") then
          return true
        end
      end
    end
  end
  return false
end

local warned = false

--- After `path` was written from `bst` as `doc`: run it with Scribe if it is for a paper.
--- `config`: the `scribe` table of folio's config; `redraw()` shows the new status.
function M.on_save(bst, path, doc, config, redraw)
  if not config or config.enabled == false then
    return
  end
  local root = M.project(path)
  if not root or not M.exports(doc) then
    return
  end
  local cmd = M.command(config.cmd)
  if not cmd then
    if not warned then
      warned = true
      vim.notify("folio: this notebook is in a Scribe project, but the scribe command wasn't found; set scribe.cmd in folio's setup()", vim.log.levels.WARN)
    end
    return
  end
  local run = bst.scribe_run or {}
  bst.scribe_run = run
  if run.busy then
    run.again = true -- saved while it ran: once more when it's done, with the newest file
    return
  end
  run.busy = true
  bst.scribe = "running"
  redraw()
  local args = vim.list_extend(vim.deepcopy(cmd), { "--run-notebook", path, "--project", root })
  local ok, err = pcall(vim.system, args, { text = true, cwd = root }, function(r)
    vim.schedule(function()
      run.busy = false
      local said = vim.trim(r.stdout or "")
      if r.code == 0 then
        bst.scribe = "ok"
        vim.notify("folio: Scribe: " .. (said ~= "" and said or "ran the notebook"))
      else
        bst.scribe = "failed"
        local errs = vim.split(vim.trim(r.stderr or ""), "\n")
        local why = said ~= "" and said or errs[#errs] or ("scribe exited with " .. r.code)
        vim.notify("folio: Scribe: " .. why, vim.log.levels.ERROR)
      end
      redraw()
      if run.again then
        run.again = false
        M.on_save(bst, path, doc, config, redraw)
      end
    end)
  end)
  if not ok then
    run.busy = false
    bst.scribe = "failed"
    redraw()
    vim.notify("folio: couldn't start " .. cmd[1] .. ": " .. tostring(err), vim.log.levels.ERROR)
  end
end

return M
