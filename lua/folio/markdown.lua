-- Markdown as styled text: for markdown cells (in the buffer, while the cursor is
-- elsewhere) and for text/markdown outputs. Inline and display math go through
-- folio.latex.
local api = vim.api
local latex = require("folio.latex")

local M = {}

local dw = vim.fn.strdisplaywidth

local HL = {
  FolioMarkdownH1 = { link = "Title" },
  FolioMarkdownH2 = { link = "Title" },
  FolioMarkdownH3 = { link = "Function" },
  FolioMarkdownH4 = { link = "Function" },
  FolioMarkdownH5 = { link = "Special" },
  FolioMarkdownH6 = { link = "Special" },
  FolioMarkdownBold = { bold = true },
  FolioMarkdownItalic = { italic = true },
  FolioMarkdownBoldItalic = { bold = true, italic = true },
  FolioMarkdownStrike = { strikethrough = true },
  FolioMarkdownCode = { link = "String" },
  FolioMarkdownLink = { link = "Underlined" },
  FolioMarkdownQuote = { link = "Comment" },
  FolioMarkdownBullet = { link = "Special" },
  FolioMarkdownMath = { link = "Constant" },
  FolioMarkdownRule = { link = "FolioBorder" },
  FolioMarkdownCodeBlock = { link = "Normal" },
}

function M.highlights()
  for group, spec in pairs(HL) do
    api.nvim_set_hl(0, group, vim.tbl_extend("force", spec, { default = true }))
  end
  -- headings: bold version of their color
  for level = 1, 2 do
    local base = api.nvim_get_hl(0, { name = "Title", link = false })
    api.nvim_set_hl(0, "FolioMarkdownH" .. level, { fg = base.fg, bold = true, default = true })
  end
end

---------------------------------------------------------------------------
-- inline spans
---------------------------------------------------------------------------

local function merge(base, hl)
  if not base or base == "FolioMarkdown" then
    return hl
  end
  if (base == "FolioMarkdownBold" and hl == "FolioMarkdownItalic")
    or (base == "FolioMarkdownItalic" and hl == "FolioMarkdownBold") then
    return "FolioMarkdownBoldItalic"
  end
  return { base, hl }
end

--- "$x$..." -> "x". Pandoc's rule: no space just inside the dollars and no digit right
--- after the closing one, so "costs $5 and $6" stays text.
local function inline_math(rest)
  if rest:match("^%$%$") then
    return nil
  end
  local m = rest:match("^%$([^$]+)%$")
  if not m or m:match("^%s") or m:match("[%s\\]$") or rest:sub(#m + 3, #m + 3):match("%d") then
    return nil
  end
  return m
end

--- Inline markdown -> chunks { {text, hl}, ... }.
function M.inline(s, hl, out)
  out = out or {}
  hl = hl or "FolioMarkdown"
  local i = 1
  local buf = {}
  local function flush()
    if #buf > 0 then
      out[#out + 1] = { table.concat(buf), hl }
      buf = {}
    end
  end
  while i <= #s do
    local c = s:sub(i, i)
    local rest = s:sub(i)
    local m
    if c == "\\" and rest:match("^\\[%p]") then
      buf[#buf + 1] = s:sub(i + 1, i + 1)
      i = i + 2
    elseif c == "`" then
      local ticks = rest:match("^`+")
      local close = s:find(ticks, i + #ticks, true)
      if close then
        flush()
        out[#out + 1] = { vim.trim(s:sub(i + #ticks, close - 1)), "FolioMarkdownCode" }
        i = close + #ticks
      else
        buf[#buf + 1] = ticks
        i = i + #ticks
      end
    elseif c == "$" and inline_math(rest) then
      m = inline_math(rest)
      flush()
      out[#out + 1] = { (latex.inline(m)), "FolioMarkdownMath" }
      i = i + #m + 2
    elseif rest:match("^%$%$.-%$%$") then
      m = rest:match("^%$%$(.-)%$%$")
      flush()
      out[#out + 1] = { (latex.inline(m)), "FolioMarkdownMath" }
      i = i + #m + 4
    elseif rest:match("^\\%(.-\\%)") then
      m = rest:match("^\\%((.-)\\%)")
      flush()
      out[#out + 1] = { (latex.inline(m)), "FolioMarkdownMath" }
      i = i + #m + 4
    elseif rest:match("^!%[[^%]]*%]%b()") then
      local alt = rest:match("^!%[([^%]]*)%]")
      local len = #rest:match("^!%[[^%]]*%]%b()")
      flush()
      out[#out + 1] = { "▣ " .. (alt ~= "" and alt or "image"), "FolioMuted" }
      i = i + len
    elseif rest:match("^%[[^%]]+%]%b()") then
      local label = rest:match("^%[([^%]]+)%]")
      local len = #rest:match("^%[[^%]]+%]%b()")
      flush()
      M.inline(label, merge(hl, "FolioMarkdownLink"), out)
      i = i + len
    elseif rest:match("^<https?://[^>]+>") then
      m = rest:match("^<(https?://[^>]+)>")
      flush()
      out[#out + 1] = { m, merge(hl, "FolioMarkdownLink") }
      i = i + #m + 2
    elseif rest:match("^%*%*%*.-%*%*%*") or rest:match("^___.-___") then
      local mark = rest:sub(1, 3)
      local close = s:find(mark, i + 3, true)
      flush()
      M.inline(s:sub(i + 3, close - 1), "FolioMarkdownBoldItalic", out)
      i = close + 3
    elseif (rest:match("^%*%*[^%s*]") and s:find("**", i + 2, true))
      or (rest:match("^__[^%s_]") and s:find("__", i + 2, true)) then
      local mark = rest:sub(1, 2)
      local close = s:find(mark, i + 2, true)
      flush()
      M.inline(s:sub(i + 2, close - 1), merge(hl, "FolioMarkdownBold"), out)
      i = close + 2
    elseif rest:match("^~~.-~~") then
      m = rest:match("^~~(.-)~~")
      flush()
      M.inline(m, merge(hl, "FolioMarkdownStrike"), out)
      i = i + #m + 4
    elseif (c == "*" and rest:match("^%*[^%s*][^*]-%*"))
      or (c == "_" and rest:match("^_[^%s_][^_]-_") and not s:sub(i - 1, i - 1):match("%w")) then
      local close = s:find(c, i + 1, true)
      local after = s:sub(close + 1, close + 1)
      if c == "_" and after:match("%w") then
        buf[#buf + 1] = c -- snake_case_word
        i = i + 1
      else
        flush()
        M.inline(s:sub(i + 1, close - 1), merge(hl, "FolioMarkdownItalic"), out)
        i = close + 1
      end
    elseif rest:match("^<br%s*/?>") then
      i = i + #rest:match("^<br%s*/?>")
    elseif rest:match("^</?%a[%w]*[^>]*>") then
      -- other html tags: drop the tag, keep the text
      i = i + #rest:match("^</?%a[%w]*[^>]*>")
    elseif rest:match("^&%a+;") then
      local ent = rest:match("^&(%a+);")
      local ENT = { nbsp = " ", amp = "&", lt = "<", gt = ">", quot = '"', copy = "©", mdash = "—", ndash = "–", rarr = "→", larr = "←", hellip = "…" }
      buf[#buf + 1] = ENT[ent] or ("&" .. ent .. ";")
      i = i + #ent + 2
    else
      buf[#buf + 1] = c
      i = i + 1
    end
  end
  flush()
  return out
end

local function chunks_width(chunks)
  local w = 0
  for _, c in ipairs(chunks) do
    w = w + dw(c[1])
  end
  return w
end

---------------------------------------------------------------------------
-- code blocks: treesitter colors when the parser is there
---------------------------------------------------------------------------

local function code_chunks(lines, lang)
  local out = {}
  for i, l in ipairs(lines) do
    out[i] = { { l, "FolioMarkdownCodeBlock" } }
  end
  lang = lang and vim.treesitter.language.get_lang(lang) or lang
  if not lang or lang == "" then
    return out
  end
  local src = table.concat(lines, "\n")
  local ok, parser = pcall(vim.treesitter.get_string_parser, src, lang)
  if not ok or not parser then
    return out
  end
  local ok_q, query = pcall(vim.treesitter.query.get, lang, "highlights")
  if not ok_q or not query then
    return out
  end
  local tree = parser:parse()[1]
  -- per line: byte -> highlight (later captures win, like the highlighter)
  local marks = {}
  for id, node in query:iter_captures(tree:root(), src, 0, -1) do
    local name = query.captures[id]
    if name ~= "spell" and name ~= "nospell" and not name:match("^_") then
      local sr, sc, er, ec = node:range()
      for r = sr, er do
        local line = lines[r + 1] or ""
        local from = r == sr and sc or 0
        local to = r == er and ec or #line
        marks[r] = marks[r] or {}
        for b = from + 1, to do
          marks[r][b] = "@" .. name .. "." .. lang
        end
      end
    end
  end
  for r, l in ipairs(lines) do
    local m = marks[r - 1]
    if m then
      local chunks, cur, start = {}, nil, 1
      for b = 1, #l + 1 do
        local h = m[b] or "FolioMarkdownCodeBlock"
        if b > #l or h ~= cur then
          if cur and b > start then
            chunks[#chunks + 1] = { l:sub(start, b - 1), cur }
          end
          cur, start = h, b
        end
      end
      out[r] = #chunks > 0 and chunks or out[r]
    end
  end
  return out
end

---------------------------------------------------------------------------
-- tables
---------------------------------------------------------------------------

local function split_row(line)
  line = vim.trim(line):gsub("^|", ""):gsub("|$", "")
  local cells, cur, i = {}, {}, 1
  while i <= #line do
    local c = line:sub(i, i)
    if c == "\\" and line:sub(i + 1, i + 1) == "|" then
      cur[#cur + 1] = "|"
      i = i + 2
    else
      if c == "|" then
        cells[#cells + 1] = vim.trim(table.concat(cur))
        cur = {}
      else
        cur[#cur + 1] = c
      end
      i = i + 1
    end
  end
  cells[#cells + 1] = vim.trim(table.concat(cur))
  return cells
end

local function is_sep(line)
  return line:match("^%s*|?%s*:?%-+:?%s*|") or line:match("^%s*:?%-+:?%s*|%s*:?%-+")
end

local function table_block(lines)
  local header = split_row(lines[1])
  local aligns = {}
  for i, c in ipairs(split_row(lines[2])) do
    aligns[i] = c:match("^:.*:$") and "center" or c:match(":$") and "right" or "left"
  end
  local rows = { header }
  for k = 3, #lines do
    rows[#rows + 1] = split_row(lines[k])
  end
  local ncol = #header
  local cells, widths = {}, {}
  for r, row in ipairs(rows) do
    cells[r] = {}
    for c = 1, ncol do
      local ch = M.inline(row[c] or "", r == 1 and "FolioMarkdownBold" or nil)
      cells[r][c] = ch
      widths[c] = math.max(widths[c] or 1, chunks_width(ch))
    end
  end
  local B = "FolioMarkdownRule"
  local function rule(l, m, r)
    local parts = {}
    for c = 1, ncol do
      parts[c] = string.rep("─", widths[c] + 2)
    end
    return { { l .. table.concat(parts, m) .. r, B } }
  end
  local out = { rule("┌", "┬", "┐") }
  for r, row in ipairs(cells) do
    local line = { { "│", B } }
    for c = 1, ncol do
      local space = widths[c] - chunks_width(row[c])
      local left = aligns[c] == "right" and space or aligns[c] == "center" and math.floor(space / 2) or 0
      line[#line + 1] = { " " .. string.rep(" ", left), "FolioMarkdown" }
      vim.list_extend(line, row[c])
      line[#line + 1] = { string.rep(" ", space - left) .. " ", "FolioMarkdown" }
      line[#line + 1] = { "│", B }
    end
    out[#out + 1] = line
    if r == 1 then
      out[#out + 1] = rule("├", "┼", "┤")
    end
  end
  out[#out + 1] = rule("└", "┴", "┘")
  return out
end

---------------------------------------------------------------------------
-- blocks
---------------------------------------------------------------------------

--- Display math, centered in `width`.
local function display_math(src, width)
  local eq = latex.display(src)
  local w = 0
  for _, l in ipairs(eq) do
    w = math.max(w, dw(l))
  end
  local left = string.rep(" ", math.max(2, math.floor((width - w) / 2)))
  local out = {}
  for _, l in ipairs(eq) do
    out[#out + 1] = { { left .. l, "FolioMarkdownMath" } }
  end
  return out
end
M.display_math = display_math

--- Render markdown. `lines` are the source lines; returns blocks
--- { first = i, last = j, lines = { chunks... } }: lines[first..last] of the source
--- show as the given rendered lines (there may be more or fewer of them).
function M.render(lines, width)
  width = width or 80
  local blocks = {}
  local function add(first, last, out)
    blocks[#blocks + 1] = { first = first, last = last, lines = out }
  end
  local i = 1
  while i <= #lines do
    local line = lines[i]
    local fence = line:match("^%s*(```+)") or line:match("^%s*(~~~+)")
    if fence then
      local lang = line:match("^%s*[`~]+%s*([%w_+-]*)")
      local j = i + 1
      while j <= #lines and not lines[j]:match("^%s*" .. vim.pesc(fence)) do
        j = j + 1
      end
      local body = vim.list_slice(lines, i + 1, math.min(j - 1, #lines))
      local out = { { { lang ~= "" and ("  " .. lang) or "", "FolioMuted" } } }
      for _, chunks in ipairs(code_chunks(body, lang)) do
        table.insert(chunks, 1, { "  ", "FolioMarkdownCodeBlock" })
        out[#out + 1] = chunks
      end
      out[#out + 1] = { { "", "FolioMuted" } }
      add(i, math.min(j, #lines), out)
      i = j + 1
    elseif line:match("^%s*%$%$") then
      -- display math: $$ ... $$ (on one line or several)
      local j, src = i, nil
      local one = line:match("^%s*%$%$(.-)%$%$%s*$")
      if one then
        src = one
      else
        local parts = { (line:gsub("^%s*%$%$", "")) }
        j = i + 1
        while j <= #lines and not lines[j]:match("%$%$%s*$") do
          parts[#parts + 1] = lines[j]
          j = j + 1
        end
        if j <= #lines then
          parts[#parts + 1] = (lines[j]:gsub("%$%$%s*$", ""))
        end
        src = table.concat(parts, "\n")
      end
      add(i, math.min(j, #lines), display_math(src, width))
      i = j + 1
    elseif line:match("^%s*\\begin{") then
      -- a bare LaTeX environment (align, equation...) in a markdown cell
      local env = line:match("\\begin{([^}]+)}")
      local j = i
      while j <= #lines and not lines[j]:find("\\end{" .. env .. "}", 1, true) do
        j = j + 1
      end
      local src = table.concat(vim.list_slice(lines, i, math.min(j, #lines)), "\n")
      add(i, math.min(j, #lines), display_math(src, width))
      i = j + 1
    elseif line:match("|") and lines[i + 1] and is_sep(lines[i + 1]) then
      local j = i + 2
      while j <= #lines and lines[j]:match("|") and not lines[j]:match("^%s*$") do
        j = j + 1
      end
      add(i, j - 1, table_block(vim.list_slice(lines, i, j - 1)))
      i = j
    else
      local out
      local level, title = line:match("^(#+)%s+(.*)$")
      if level and #level <= 6 then
        title = title:gsub("%s+#+%s*$", "")
        local hl = "FolioMarkdownH" .. #level
        out = { M.inline(title, hl) }
        if #level <= 2 then
          local w = math.max(chunks_width(out[1]), 0)
          out[2] = { { string.rep(#level == 1 and "━" or "─", #level == 1 and width or w), #level == 1 and hl or "FolioMarkdownRule" } }
        end
      elseif line:match("^%s*[-*_]%s*[-*_]%s*[-*_][-*_%s]*$") then
        out = { { { string.rep("─", width), "FolioMarkdownRule" } } }
      elseif line:match("^%s*>") then
        local depth = #(line:match("^[%s>]*"):gsub("%s", ""))
        local body = line:gsub("^[%s>]*", "")
        out = { { { string.rep("▎ ", depth), "FolioMarkdownQuote" } } }
        M.inline(body, "FolioMarkdownQuote", out[1])
      elseif line:match("^%s*[-*+]%s+") then
        local indent, rest = line:match("^(%s*)[-*+]%s+(.*)$")
        local depth = math.floor(#indent / 2)
        local bullet = ({ "•", "◦", "▪" })[depth % 3 + 1]
        local box, task = rest:match("^%[([ xX])%]%s+(.*)$")
        out = { { { indent, "FolioMarkdown" } } }
        if box then
          out[1][2] = { box == " " and "☐ " or "☑ ", "FolioMarkdownBullet" }
          M.inline(task, box ~= " " and "FolioMuted" or nil, out[1])
        else
          out[1][2] = { bullet .. " ", "FolioMarkdownBullet" }
          M.inline(rest, nil, out[1])
        end
      elseif line:match("^%s*%d+[.)]%s+") then
        local indent, num, rest = line:match("^(%s*)(%d+[.)])%s+(.*)$")
        out = { { { indent, "FolioMarkdown" }, { num .. " ", "FolioMarkdownBullet" } } }
        M.inline(rest, nil, out[1])
      else
        out = { M.inline(line) }
      end
      add(i, i, out)
      i = i + 1
    end
  end
  return blocks
end

--- All rendered lines (for outputs).
function M.lines(text, width)
  local out = {}
  for _, b in ipairs(M.render(vim.split(text, "\n", { plain = true }), width)) do
    vim.list_extend(out, b.lines)
  end
  while #out > 0 and chunks_width(out[#out]) == 0 do
    out[#out] = nil
  end
  return out
end

return M
