-- Reading/writing .ipynb files and converting between notebook cells and buffer lines.
local M = {}

local DICT_MT = getmetatable(vim.empty_dict())

-- Header line that separates cells in the buffer (jupytext "percent" format).
M.HEADER_PAT = "^# %%%%"

function M.is_header(line)
  return line:match(M.HEADER_PAT) ~= nil and (#line == 4 or line:sub(5, 5) == " ")
end

function M.header_type(line)
  return line:match("^# %%%% %[(%w+)%]") or "code"
end

function M.header_for(cell_type)
  return cell_type == "code" and "# %%" or ("# %% [" .. cell_type .. "]")
end

--- Join an nbformat multiline value (string or list of strings).
function M.join(v)
  if type(v) == "table" then
    return table.concat(v)
  end
  return v or ""
end

--- Split a string into the list form nbformat uses on disk ("a\n", "b").
local function to_source(lines)
  local out = {}
  for i, l in ipairs(lines) do
    out[i] = i < #lines and (l .. "\n") or l
  end
  return out
end

-- Markdown/raw cells are stored as "# "-prefixed comments so the buffer stays valid Python.
local function comment(line)
  return line == "" and "#" or ("# " .. line)
end

local function uncomment(line)
  return (line:gsub("^# ?", "", 1))
end

--- Pretty JSON encoder matching Jupyter's output (indent=1, sorted keys).
local function encode(v, indent, out)
  local t = type(v)
  if v == vim.NIL or v == nil then
    out[#out + 1] = "null"
  elseif t == "table" then
    local pad, inner = string.rep(" ", indent), string.rep(" ", indent + 1)
    if next(v) == nil then
      out[#out + 1] = getmetatable(v) == DICT_MT and "{}" or "[]"
    elseif vim.islist(v) then
      out[#out + 1] = "[\n"
      for i, item in ipairs(v) do
        out[#out + 1] = inner
        encode(item, indent + 1, out)
        out[#out + 1] = i < #v and ",\n" or "\n"
      end
      out[#out + 1] = pad .. "]"
    else
      local keys = vim.tbl_keys(v)
      table.sort(keys)
      out[#out + 1] = "{\n"
      for i, k in ipairs(keys) do
        out[#out + 1] = inner .. M.encode_scalar(tostring(k)) .. ": "
        encode(v[k], indent + 1, out)
        out[#out + 1] = i < #keys and ",\n" or "\n"
      end
      out[#out + 1] = pad .. "}"
    end
  else
    out[#out + 1] = M.encode_scalar(v)
  end
end

function M.encode_scalar(v)
  -- lua-cjson escapes "/" as "\/"; undo that for readable MIME types and paths.
  return (vim.json.encode(v):gsub("\\/", "/"))
end

function M.encode(nb)
  local out = {}
  encode(nb, 0, out)
  out[#out + 1] = "\n"
  return table.concat(out)
end

function M.empty()
  return {
    cells = {},
    metadata = {
      kernelspec = { name = "python3", display_name = "Python 3", language = "python" },
      language_info = { name = "python" },
    },
    nbformat = 4,
    nbformat_minor = 5,
  }
end

--- Read a notebook from disk. Returns the decoded table (or an empty notebook).
function M.read(path)
  local f = io.open(path, "r")
  if not f then
    return M.empty()
  end
  local text = f:read("*a")
  f:close()
  if text:match("^%s*$") then
    return M.empty()
  end
  local ok, nb = pcall(vim.json.decode, text)
  if not ok or type(nb) ~= "table" then
    error("folio: cannot parse notebook " .. path .. ": " .. tostring(nb))
  end
  return nb
end

function M.write(path, nb)
  local f, err = io.open(path, "w")
  if not f then
    error("folio: cannot write " .. path .. ": " .. tostring(err))
  end
  f:write(M.encode(nb))
  f:close()
end

--- Notebook cells -> buffer lines. Returns lines and, per cell, its header row (0-based).
function M.to_lines(nb)
  local lines, rows = {}, {}
  local cells = nb.cells or {}
  if #cells == 0 then
    cells = { { cell_type = "code", source = "" } }
  end
  for i, cell in ipairs(cells) do
    rows[i] = #lines
    lines[#lines + 1] = M.header_for(cell.cell_type or "code")
    local src = vim.split(M.join(cell.source), "\n", { plain = true })
    for _, l in ipairs(src) do
      lines[#lines + 1] = cell.cell_type == "code" and l or comment(l)
    end
  end
  return lines, rows, cells
end

local function new_id()
  return string.format("%08x", math.random(0, 0x7fffffff))
end

--- Build one nbformat cell from buffer content lines and the saved per-cell state.
function M.make_cell(cell_type, content, st, with_id)
  -- Drop trailing blank lines; Jupyter cells don't keep them.
  while #content > 0 and content[#content]:match("^%s*$") do
    content[#content] = nil
  end
  if cell_type ~= "code" then
    content = vim.tbl_map(uncomment, content)
  end
  local cell = {
    cell_type = cell_type,
    metadata = st.metadata or vim.empty_dict(),
    source = to_source(content),
  }
  if with_id then
    cell.id = st.id or new_id()
    st.id = cell.id
  end
  if cell_type == "code" then
    cell.outputs = st.outputs or {}
    cell.execution_count = st.execution_count or vim.NIL
  elseif st.attachments then
    cell.attachments = st.attachments
  end
  return cell
end

M.comment = comment
M.uncomment = uncomment

return M
