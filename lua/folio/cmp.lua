-- Completions from the running kernel: an nvim-cmp source, or 'omnifunc' without cmp.
-- The kernel knows runtime objects, so `df.` offers the frame's real columns.
local api = vim.api

local M = {}

-- Jupyter's experimental completion types -> LSP CompletionItemKind names
local KINDS = {
  ["function"] = "Function",
  class = "Class",
  module = "Module",
  instance = "Variable",
  statement = "Variable",
  param = "Variable",
  property = "Property",
  keyword = "Keyword",
  path = "File",
  ["dict key"] = "Field",
  magic = "Keyword",
}

local function folio()
  return require("folio")
end

--- Ask the kernel; cb(items, start_pos) with start_pos = {row, byte col} of the replaced text.
local function complete(buf, cb)
  local bst = folio().buffers[buf]
  if not (bst and bst.kernel and bst.kernel.started) then
    return cb({})
  end
  local code, pos, cell, lines = folio().cell_code_at_cursor(buf)
  if not code or cell.type ~= "code" then
    return cb({})
  end
  bst.kernel:ask("complete", { code = code, cursor_pos = pos }, function(r)
    if not r.matches or #r.matches == 0 or r.cursor_start == vim.NIL or not r.cursor_start then
      return cb({})
    end
    local srow, scol = folio().offset_to_pos(cell, lines, r.cursor_start)
    local erow, ecol = folio().offset_to_pos(cell, lines, r.cursor_end)
    local items = {}
    for i, match in ipairs(r.matches) do
      items[#items + 1] = { word = match, kind = KINDS[(r.types or {})[i] or ""] or "Text" }
    end
    cb(items, { srow, scol }, { erow, ecol })
  end)
end

---------------------------------------------------------------------------
-- nvim-cmp source
---------------------------------------------------------------------------

local source = {}
source.__index = source

function source.new()
  return setmetatable({}, source)
end

function source:get_debug_name()
  return "folio"
end

function source:is_available()
  return folio().buffers[api.nvim_get_current_buf()] ~= nil
end

function source:get_trigger_characters()
  return { ".", "[", "'", '"', "/" }
end

function source:complete(_, callback)
  local kinds = require("cmp").lsp.CompletionItemKind
  complete(api.nvim_get_current_buf(), function(items, start, finish)
    if not start then
      return callback({ items = {}, isIncomplete = false })
    end
    local range = {
      start = { line = start[1], character = start[2] },
      ["end"] = { line = finish[1], character = finish[2] },
    }
    local out = {}
    for i, it in ipairs(items) do
      out[i] = {
        label = it.word,
        kind = kinds[it.kind] or kinds.Text,
        textEdit = { newText = it.word, range = range },
        -- keep the kernel's order (it already ranks attributes sensibly)
        sortText = string.format("%05d", i),
      }
    end
    callback({ isIncomplete = false, items = out })
  end)
end

local registered = false

--- Use kernel completions in `buf`: first in the cmp sources, or as 'omnifunc'.
function M.attach(buf)
  local ok, cmp = pcall(require, "cmp")
  if not ok then
    vim.bo[buf].omnifunc = "v:lua.require'folio.cmp'.omnifunc"
    return
  end
  if not registered then
    cmp.register_source("folio", source.new())
    registered = true
  end
  local sources = vim.deepcopy(require("cmp.config").get().sources or {})
  local group = sources[1] and sources[1].group_index or nil
  table.insert(sources, 1, { name = "folio", group_index = group })
  api.nvim_buf_call(buf, function()
    cmp.setup.buffer({ sources = sources })
  end)
end

---------------------------------------------------------------------------
-- omnifunc (no cmp)
---------------------------------------------------------------------------

local pending

function M.omnifunc(findstart, _)
  if findstart == 1 then
    local done = false
    pending = nil
    complete(api.nvim_get_current_buf(), function(items, start)
      pending = { items = items, start = start }
      done = true
    end)
    vim.wait(1600, function()
      return done
    end, 20)
    if not pending or not pending.start then
      return -3 -- cancel silently
    end
    return pending.start[2]
  end
  local words = vim.tbl_map(function(it)
    return { word = it.word, kind = it.kind:sub(1, 1):lower() }
  end, pending and pending.items or {})
  return words
end

M._complete = complete -- for tests

return M
