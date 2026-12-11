-- Markdown + LaTeX rendering (no kernel needed):
--   nvim --headless -u NONE -l tests/markdown.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local latex = require("folio.latex")
local md = require("folio.markdown")

local failures = 0
local function check(name, cond, extra)
  print((cond and "ok   " or "FAIL ") .. name .. (cond and "" or ("  " .. vim.inspect(extra))))
  if not cond then
    failures = failures + 1
  end
end

local function text(chunks)
  return table.concat(vim.tbl_map(function(c)
    return c[1]
  end, chunks))
end

-- inline math ------------------------------------------------------------------
local cases = {
  { "E = mc^2", "E = mc²" },
  { "x_{i+1}", "xᵢ₊₁" },
  { "\\hat{y} = \\sigma(W^T x + b)", "y\u{302} = σ(Wᵀx + b)" },
  { "\\frac{1}{n}", "¹⁄ₙ" },
  { "\\frac{a+b}{c}", "(a + b)/c" },
  { "\\sqrt{x}", "√x" },
  { "\\mathbb{R}^{n \\times d}", "ℝ^(n×d)" },
  { "\\alpha \\leq \\beta", "α ≤ β" },
  { "\\sin x", "sin x" },
  { "\\begin{pmatrix} 1 & 2 \\\\ 3 & 4 \\end{pmatrix}", "(1 2; 3 4)" },
}
for _, c in ipairs(cases) do
  local got = latex.inline(c[1])
  check("inline " .. c[1], got == c[2], got)
end
local _, clean = latex.inline("\\foo{x}")
check("unknown commands are reported", clean == false)

-- display math -----------------------------------------------------------------
local function display(s)
  return latex.display(s)
end
local f = display("x = \\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}")
check("fraction stacks in 3+ rows", #f >= 3 and f[#f]:find("2a", 1, true) ~= nil, f)
check("fraction bar on the '=' row", f[#f - 1]:find("x = ─", 1, true) ~= nil, f)
local s = display("\\sum_{i=1}^{n} x_i")
check("sum limits above and below", s[1]:find("n") and s[2]:find("∑") and s[3]:find("i=1"), s)
local m = display("\\begin{bmatrix} 1 & 2 \\\\ 3 & 4 \\end{bmatrix}")
check("matrix with tall brackets", #m == 2 and m[1]:find("⎡ 1  2 ⎤", 1, true) and m[2]:find("⎣ 3  4 ⎦", 1, true), m)
local a = display("\\begin{aligned} a &= b + c \\\\ &= d \\end{aligned}")
check("aligned rows line up on &", a[1] == "a = b + c" and a[2] == "  = d", a)
local p = display("\\left( \\frac{a}{b} \\right)")
check("\\left( stretches", p[1]:find("⎛") and p[3]:find("⎝"), p)
local c = display("f(x) = \\begin{cases} 1 & x > 0 \\\\ 0 & \\text{otherwise} \\end{cases}")
check("cases", c[1]:find("⎧ 1") and c[2]:find("otherwise"), c)
check("strip $$ delimiters", latex.strip("$$x^2$$") == "x^2" and latex.strip("$\\displaystyle x$") == "\\displaystyle x")

-- markdown inline ----------------------------------------------------------------
local chunks = md.inline("**bold** *it* `code` [link](http://x) $x^2$")
check("inline markdown text", text(chunks) == "bold it code link x²", text(chunks))
local hls = {}
for _, ch in ipairs(chunks) do
  hls[ch[1]] = ch[2]
end
check("bold / italic / code / link / math highlights", hls.bold == "FolioMarkdownBold"
  and hls.it == "FolioMarkdownItalic" and hls.code == "FolioMarkdownCode"
  and hls.link == "FolioMarkdownLink" and hls["x²"] == "FolioMarkdownMath", hls)
check("dollar amounts stay text", text(md.inline("costs $5 and $6")) == "costs $5 and $6")
check("snake_case stays", text(md.inline("snake_case_name")) == "snake_case_name")

-- markdown blocks ----------------------------------------------------------------
local src = {
  "# Title", -- 1
  "- item", -- 2
  "  - [x] done", -- 3
  "| a | b |", -- 4
  "|---|--:|", -- 5
  "| 1 | 22 |", -- 6
  "```python", -- 7
  "x = 1", -- 8
  "```", -- 9
  "$$\\frac{a}{b}$$", -- 10
  "> quote", -- 11
  "---", -- 12
}
local blocks = md.render(src, 40)
local by_first = {}
for _, b in ipairs(blocks) do
  by_first[b.first] = b
end
check("heading + rule", text(by_first[1].lines[1]) == "Title" and text(by_first[1].lines[2]):find("━"), by_first[1])
check("bullet", text(by_first[2].lines[1]) == "• item")
check("task in nested list", text(by_first[3].lines[1]) == "  ☑ done", text(by_first[3].lines[1]))
local t = by_first[4]
check("table spans its source lines", t and t.last == 6 and #t.lines == 5, t)
check("table right-aligns", text(t.lines[4]) == "│ 1 │ 22 │" and text(t.lines[2]) == "│ a │  b │",
  vim.tbl_map(text, t.lines))
check("code block keeps the code", by_first[7].last == 9 and text(by_first[7].lines[2]) == "  x = 1")
check("display math is centered", #by_first[10].lines == 3 and text(by_first[10].lines[2]):match("^%s+───$"),
  vim.tbl_map(text, by_first[10].lines))
check("quote", text(by_first[11].lines[1]) == "▎ quote")
check("rule", text(by_first[12].lines[1]) == string.rep("─", 40))

-- in a notebook ------------------------------------------------------------------
local folio = require("folio")
folio.setup({ python = vim.env.FOLIO_PYTHON or "python3" })
local tmp = vim.fn.tempname() .. ".ipynb"
vim.fn.writefile(vim.fn.readfile("examples/math.ipynb"), tmp)
vim.o.columns, vim.o.lines = 100, 60
vim.cmd("edit " .. tmp)
local buf = vim.api.nvim_get_current_buf()
local ui = require("folio.ui")
local function shown()
  local out = {}
  for _, mk in ipairs(vim.api.nvim_buf_get_extmarks(buf, ui.ns, 0, -1, { details = true })) do
    local d = mk[4]
    if d.virt_text then
      out[#out + 1] = text(d.virt_text)
    end
    for _, vl in ipairs(d.virt_lines or {}) do
      out[#out + 1] = text(vl)
    end
  end
  return table.concat(out, "\n")
end
-- cursor in the last (code) cell: every markdown cell is rendered
local function render()
  folio.render(buf)
  vim.wait(200)
end
vim.cmd("normal! G")
render()
local all = shown()
check("markdown cell rendered in the buffer", all:find("Logistic regression, by hand", 1, true)
  and not all:find("# Logistic", 1, true), all:sub(1, 300))
check("inline math rendered", all:find("y\u{302} = σ(wᵀx + b)", 1, true) ~= nil)
check("display math rendered", all:find("1 + e⁻ᶻ", 1, true) ~= nil)
check("markdown table rendered", all:find("│ ours     │    0.912 │", 1, true) ~= nil)
-- cursor in the first markdown cell: that one shows its source
vim.cmd("normal! gg")
render()
local cells = folio.cells(buf)
local first = vim.api.nvim_buf_get_extmarks(buf, ui.ns, { cells[1].first, 0 }, { cells[1].last, -1 }, { details = true })
local hidden = false
for _, mk in ipairs(first) do
  hidden = hidden or mk[4].virt_text_pos == "overlay" and text(mk[4].virt_text):find("Logistic")
end
check("the cell under the cursor shows its source", not hidden)
-- text/markdown and text/latex outputs
local out = ui.output_lines({
  { output_type = "display_data", data = { ["text/markdown"] = "**hi** $x^2$", ["text/plain"] = "<Markdown>" } },
  { output_type = "execute_result", data = { ["text/latex"] = "$\\displaystyle \\frac{x}{2}$", ["text/plain"] = "x/2" } },
  { output_type = "execute_result", data = { ["text/latex"] = "$\\weird{x}$", ["text/plain"] = "plain wins" } },
}, folio.config, 60)
check("text/markdown output", out[1].chunks and text(out[1].chunks) == "hi x²", out[1])
check("text/latex output in 2D", out[2][1] == " x" and out[3][1] == "───" and out[4][1] == " 2", out)
check("unknown LaTeX falls back to text/plain", out[5][1] == "plain wins", out[5])

print(failures == 0 and "ALL PASSED" or (failures .. " FAILED"))
vim.cmd(failures == 0 and "qa!" or "cq!")
