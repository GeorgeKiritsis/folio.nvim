-- :checkhealth folio
local M = {}

local health = vim.health

local function python()
  local folio = require("folio")
  if folio.config.python then
    return folio.config.python, "the `python` option"
  end
  local venv = vim.env.VIRTUAL_ENV
  if venv and vim.fn.executable(venv .. "/bin/python") == 1 then
    return venv .. "/bin/python", "$VIRTUAL_ENV"
  end
  if vim.g.python3_host_prog then
    return vim.g.python3_host_prog, "g:python3_host_prog"
  end
  return "python3", "the default"
end

local PROBE = [[
import importlib, json
out = {}
for name in ["jupyter_client", "ipykernel", "numpy", "PIL", "matplotlib", "pandas", "polars", "tqdm"]:
    try:
        out[name] = getattr(importlib.import_module(name), "__version__", "ok")
    except Exception:
        out[name] = None
try:
    from jupyter_client.kernelspec import KernelSpecManager
    out["_kernels"] = sorted(KernelSpecManager().find_kernel_specs())
except Exception:
    out["_kernels"] = []
print(json.dumps(out))
]]

function M.check()
  health.start("folio.nvim")
  if vim.fn.has("nvim-0.10") == 1 then
    health.ok("Neovim " .. tostring(vim.version()))
  else
    health.error("Neovim 0.10+ is required (inline virtual text, extmark invalidation)")
  end

  local py, source = python()
  if vim.fn.executable(py) ~= 1 then
    health.error(("python `%s` (from %s) is not executable"):format(py, source),
      { "set require('folio').setup({ python = '/path/to/python' })" })
    return
  end
  health.ok(("python: %s (from %s)"):format(py, source))

  local res = vim.system({ py, "-c", PROBE }, { text = true }):wait(20000)
  local ok, mods = pcall(vim.json.decode, res.stdout or "")
  if res.code ~= 0 or not ok then
    health.error("could not run python: " .. (res.stderr or ""))
    return
  end
  for _, name in ipairs({ "jupyter_client", "ipykernel" }) do
    if mods[name] ~= vim.NIL then
      health.ok(("%s %s"):format(name, mods[name]))
    else
      health.error(name .. " is missing", { "pip install jupyter_client ipykernel" })
    end
  end
  local optional = {
    numpy = "raster plots, array summaries",
    PIL = "raster plots (pip install pillow)",
    matplotlib = "plots",
    pandas = "tables and the data viewer",
    polars = "polars tables (optional)",
    tqdm = "progress bars (optional)",
  }
  for _, name in ipairs({ "numpy", "PIL", "matplotlib", "pandas", "polars", "tqdm" }) do
    if mods[name] ~= vim.NIL then
      health.ok(("%s %s"):format(name, mods[name]))
    else
      health.info(("%s not installed: needed for %s"):format(name, optional[name]))
    end
  end
  if #mods._kernels > 0 then
    health.ok("kernels: " .. table.concat(mods._kernels, ", "))
  else
    health.warn("no Jupyter kernels registered", { "python -m ipykernel install --user" })
  end

  if pcall(require, "cmp") then
    health.ok("nvim-cmp found: kernel completions show up as the `folio` source")
  else
    health.info("nvim-cmp not found: kernel completions use 'omnifunc' (<C-x><C-o>)")
  end
end

return M
