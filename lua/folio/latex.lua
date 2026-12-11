-- LaTeX math as unicode text. Inline math ($..$) becomes one line (x², α/β, √x);
-- display math ($$..$$, text/latex outputs) is laid out in 2D: stacked fractions,
-- roots, big operators with limits, stretched brackets, matrices, aligned equations.
local M = {}

local dw = vim.fn.strdisplaywidth

---------------------------------------------------------------------------
-- symbols
---------------------------------------------------------------------------

local SYMBOLS = {
  -- greek
  alpha = "α", beta = "β", gamma = "γ", delta = "δ", epsilon = "ϵ", varepsilon = "ε",
  zeta = "ζ", eta = "η", theta = "θ", vartheta = "ϑ", iota = "ι", kappa = "κ",
  lambda = "λ", mu = "μ", nu = "ν", xi = "ξ", pi = "π", varpi = "ϖ", rho = "ρ",
  varrho = "ϱ", sigma = "σ", varsigma = "ς", tau = "τ", upsilon = "υ", phi = "ϕ",
  varphi = "φ", chi = "χ", psi = "ψ", omega = "ω",
  Gamma = "Γ", Delta = "Δ", Theta = "Θ", Lambda = "Λ", Xi = "Ξ", Pi = "Π",
  Sigma = "Σ", Upsilon = "Υ", Phi = "Φ", Psi = "Ψ", Omega = "Ω",
  -- letters, misc
  infty = "∞", partial = "∂", nabla = "∇", ell = "ℓ", hbar = "ℏ", emptyset = "∅",
  varnothing = "∅", forall = "∀", exists = "∃", nexists = "∄", neg = "¬", lnot = "¬",
  angle = "∠", degree = "°", prime = "′", dagger = "†", top = "⊤", bot = "⊥",
  Re = "ℜ", Im = "ℑ", aleph = "ℵ", wp = "℘", checkmark = "✓",
  ldots = "…", dots = "…", cdots = "⋯", vdots = "⋮", ddots = "⋱", dotsc = "…", dotsb = "⋯",
  -- delimiters
  langle = "⟨", rangle = "⟩", lvert = "|", rvert = "|", vert = "|", Vert = "‖",
  lVert = "‖", rVert = "‖", lfloor = "⌊", rfloor = "⌋", lceil = "⌈", rceil = "⌉",
  ["{"] = "{", ["}"] = "}", ["|"] = "‖", backslash = "\\",
  -- escapes
  ["%"] = "%", ["_"] = "_", ["&"] = "&", ["#"] = "#", ["$"] = "$",
}

-- binary operators and relations get a space on each side
local SPACED = {
  pm = "±", mp = "∓", times = "×", div = "÷", cdot = "·", ast = "∗", star = "⋆",
  circ = "∘", bullet = "∙", oplus = "⊕", otimes = "⊗", odot = "⊙", cup = "∪", cap = "∩",
  wedge = "∧", land = "∧", vee = "∨", lor = "∨", setminus = "∖",
  leq = "≤", le = "≤", geq = "≥", ge = "≥", neq = "≠", ne = "≠", approx = "≈",
  equiv = "≡", sim = "∼", simeq = "≃", cong = "≅", propto = "∝", ll = "≪", gg = "≫",
  ["in"] = "∈", notin = "∉", ni = "∋", subset = "⊂", supset = "⊃", subseteq = "⊆",
  supseteq = "⊇", mid = "∣", parallel = "∥", perp = "⊥", coloneqq = "≔", doteq = "≐",
  to = "→", rightarrow = "→", leftarrow = "←", gets = "←", leftrightarrow = "↔",
  Rightarrow = "⇒", Leftarrow = "⇐", Leftrightarrow = "⇔", implies = "⟹", iff = "⟺",
  mapsto = "↦", longrightarrow = "⟶", longmapsto = "⟼", uparrow = "↑", downarrow = "↓",
  sqcup = "⊔", vdash = "⊢", models = "⊨", prec = "≺", succ = "≻",
}
local SPACED_CHARS = { ["="] = true, ["+"] = true, ["-"] = "−", ["<"] = true, [">"] = true }

-- \sum and friends: limits above / below in display math
local BIG = {
  sum = "∑", prod = "∏", coprod = "∐", bigcup = "⋃", bigcap = "⋂", bigoplus = "⨁",
  bigotimes = "⨂", bigvee = "⋁", bigwedge = "⋀", int = "∫", iint = "∬", iiint = "∭",
  oint = "∮",
}
local INTEGRAL = { int = true, iint = true, iiint = true, oint = true }

-- upright function names; the ones in LIMITS take limits below like \sum
local FUNCS = {
  "sin", "cos", "tan", "cot", "sec", "csc", "arcsin", "arccos", "arctan", "sinh", "cosh",
  "tanh", "coth", "log", "ln", "lg", "exp", "det", "dim", "ker", "deg", "gcd", "hom",
  "arg", "Pr", "max", "min", "sup", "inf", "lim", "liminf", "limsup", "argmax", "argmin",
}
local LIMITS = { max = true, min = true, sup = true, inf = true, lim = true, liminf = true,
  limsup = true, argmax = true, argmin = true, det = false, Pr = false, gcd = false }
for _, f in ipairs(FUNCS) do
  SYMBOLS[f] = SYMBOLS[f] or false
end

local SPACES = { [","] = " ", [":"] = " ", [";"] = " ", [">"] = " ", ["!"] = "",
  [" "] = " ", quad = "  ", qquad = "    ", enspace = " ", thinspace = " " }

-- commands that just change the font: keep the text
local STYLE = { mathrm = true, mathit = true, mathbf = true, mathsf = true, mathtt = true,
  boldsymbol = true, bm = true, textbf = true, textit = true, textrm = true, emph = true,
  mathnormal = true, displaystyle = false, textstyle = false, scriptstyle = false,
  operatorname = true, ["operatorname*"] = true, mathop = true, mathbin = true, mathrel = true,
  mathord = true, mathcal = true, mathscr = true, mathfrak = true }
local TEXT = { text = true, textsf = true, texttt = true, mbox = true, textnormal = true, hbox = true }
local IGNORE = { displaystyle = true, textstyle = true, scriptstyle = true, limits = true,
  nolimits = true, left = false, nonumber = true, notag = true, label = true, tag = true,
  big = true, Big = true, bigg = true, Bigg = true, bigl = true, bigr = true, Bigl = true,
  Bigr = true, biggl = true, biggr = true, middle = true }

local BB = { R = "ℝ", N = "ℕ", Z = "ℤ", Q = "ℚ", C = "ℂ", P = "ℙ", E = "𝔼", H = "ℍ",
  ["1"] = "𝟙" }

-- combining accents for a single character
local ACCENTS = { hat = "\u{302}", widehat = "\u{302}", bar = "\u{304}", tilde = "\u{303}",
  widetilde = "\u{303}", dot = "\u{307}", ddot = "\u{308}", vec = "\u{20d7}",
  overline = "\u{305}", check = "\u{30c}", acute = "\u{301}", grave = "\u{300}",
  breve = "\u{306}" }

local SUP = { ["0"] = "⁰", ["1"] = "¹", ["2"] = "²", ["3"] = "³", ["4"] = "⁴", ["5"] = "⁵",
  ["6"] = "⁶", ["7"] = "⁷", ["8"] = "⁸", ["9"] = "⁹", ["+"] = "⁺", ["-"] = "⁻", ["−"] = "⁻",
  ["="] = "⁼", ["("] = "⁽", [")"] = "⁾", n = "ⁿ", i = "ⁱ", a = "ᵃ", b = "ᵇ", c = "ᶜ",
  d = "ᵈ", e = "ᵉ", f = "ᶠ", g = "ᵍ", h = "ʰ", j = "ʲ", k = "ᵏ", l = "ˡ", m = "ᵐ",
  o = "ᵒ", p = "ᵖ", r = "ʳ", s = "ˢ", t = "ᵗ", u = "ᵘ", v = "ᵛ", w = "ʷ", x = "ˣ",
  y = "ʸ", z = "ᶻ", T = "ᵀ", A = "ᴬ", B = "ᴮ", D = "ᴰ", E = "ᴱ", G = "ᴳ", H = "ᴴ",
  I = "ᴵ", J = "ᴶ", K = "ᴷ", L = "ᴸ", M = "ᴹ", N = "ᴺ", O = "ᴼ", P = "ᴾ", R = "ᴿ",
  U = "ᵁ", V = "ⱽ", W = "ᵂ", ["β"] = "ᵝ", ["γ"] = "ᵞ", ["δ"] = "ᵟ", ["θ"] = "ᶿ",
  ["φ"] = "ᵠ", ["ϕ"] = "ᵠ", ["χ"] = "ᵡ", ["′"] = "′", ["*"] = "*", ["∗"] = "*",
  ["†"] = "†", ["⊤"] = "ᵀ", [" "] = "" }
local SUB = { ["0"] = "₀", ["1"] = "₁", ["2"] = "₂", ["3"] = "₃", ["4"] = "₄", ["5"] = "₅",
  ["6"] = "₆", ["7"] = "₇", ["8"] = "₈", ["9"] = "₉", ["+"] = "₊", ["-"] = "₋", ["−"] = "₋",
  ["="] = "₌", ["("] = "₍", [")"] = "₎", a = "ₐ", e = "ₑ", h = "ₕ", i = "ᵢ", j = "ⱼ",
  k = "ₖ", l = "ₗ", m = "ₘ", n = "ₙ", o = "ₒ", p = "ₚ", r = "ᵣ", s = "ₛ", t = "ₜ",
  u = "ᵤ", v = "ᵥ", x = "ₓ", ["β"] = "ᵦ", ["γ"] = "ᵧ", ["ρ"] = "ᵨ", ["φ"] = "ᵩ",
  ["ϕ"] = "ᵩ", ["χ"] = "ᵪ", [" "] = "" }

---------------------------------------------------------------------------
-- boxes: { rows = {string...}, w = width, base = baseline row (1-based) }
---------------------------------------------------------------------------

local function pad(s, w)
  return s .. string.rep(" ", w - dw(s))
end

local function text(s, kind)
  return { rows = { s }, w = dw(s), base = 1, kind = kind, flat = s }
end

local EMPTY = text("")

--- Side by side, lined up on the baseline.
local function hcat(boxes)
  local above, below = 1, 0
  for _, b in ipairs(boxes) do
    above = math.max(above, b.base)
    below = math.max(below, #b.rows - b.base)
  end
  local rows = {}
  for r = 1, above + below do
    rows[r] = ""
  end
  local w, flat = 0, {}
  for _, b in ipairs(boxes) do
    local top = above - b.base -- rows of padding above this box
    for r = 1, above + below do
      local line = b.rows[r - top]
      rows[r] = rows[r] .. (line and pad(line, b.w) or string.rep(" ", b.w))
    end
    w = w + b.w
    flat[#flat + 1] = b.flat or false
  end
  for _, f in ipairs(flat) do
    if not f then
      flat = nil
      break
    end
  end
  return { rows = rows, w = w, base = above, flat = flat and table.concat(flat) or nil }
end

local function center(s, w)
  local left = math.floor((w - dw(s)) / 2)
  return pad(string.rep(" ", left) .. s, w)
end

--- Stack boxes, centered; `base` is the row (of the result) to use as baseline.
local function vstack(boxes, base_box, base_row)
  local w = 0
  for _, b in ipairs(boxes) do
    w = math.max(w, b.w)
  end
  local rows, base = {}, 1
  for i, b in ipairs(boxes) do
    if i == base_box then
      base = #rows + base_row
    end
    for _, r in ipairs(b.rows) do
      rows[#rows + 1] = center(r, w)
    end
  end
  return { rows = rows, w = w, base = base }
end

local function flat_of(b)
  return #b.rows == 1 and b.rows[1] or nil
end

---------------------------------------------------------------------------
-- tokenizer
---------------------------------------------------------------------------

local function tokenize(s)
  local toks, i = {}, 1
  while i <= #s do
    local c = s:sub(i, i)
    if c == "\\" then
      local name = s:match("^%a+%*?", i + 1)
      if name then
        toks[#toks + 1] = { cmd = name }
        i = i + 1 + #name
      else
        local nxt = s:sub(i + 1, i + 1)
        toks[#toks + 1] = nxt == "\\" and { newline = true } or { cmd = nxt }
        i = i + 2
      end
    elseif c:match("%s") then
      toks[#toks + 1] = { space = true }
      i = s:find("[^%s]", i) or #s + 1
    elseif c == "%" then
      i = (s:find("\n", i) or #s) + 1 -- comment
    else
      -- one utf-8 character
      local len = c:byte() >= 240 and 4 or c:byte() >= 224 and 3 or c:byte() >= 192 and 2 or 1
      toks[#toks + 1] = { ch = s:sub(i, i + len - 1) }
      i = i + len
    end
  end
  return toks
end

---------------------------------------------------------------------------
-- parser + layout
---------------------------------------------------------------------------

local Parser = {}
Parser.__index = Parser

local function new_parser(s, display)
  return setmetatable({ toks = tokenize(s), i = 1, display = display, clean = true }, Parser)
end

function Parser:peek()
  return self.toks[self.i]
end

function Parser:next()
  local t = self.toks[self.i]
  self.i = self.i + 1
  return t
end

function Parser:skip_spaces()
  while self:peek() and self:peek().space do
    self.i = self.i + 1
  end
end

--- Raw text up to the matching "}" (for \text, \begin{name}, \operatorname...)
function Parser:raw_group()
  self:skip_spaces()
  local t = self:peek()
  if not (t and t.ch == "{") then
    local n = self:next()
    return n and (n.ch or (n.cmd and "\\" .. n.cmd)) or ""
  end
  self:next()
  local depth, out = 1, {}
  while self:peek() do
    local n = self:next()
    if n.ch == "{" then
      depth = depth + 1
    elseif n.ch == "}" then
      depth = depth - 1
      if depth == 0 then
        break
      end
    end
    out[#out + 1] = n.space and " " or n.ch or (n.cmd and (SYMBOLS[n.cmd] or SPACED[n.cmd] or n.cmd)) or ""
  end
  return table.concat(out)
end

--- One argument: a {group} or a single token.
function Parser:arg()
  self:skip_spaces()
  local t = self:peek()
  if not t then
    return EMPTY
  end
  if t.ch == "{" then
    self:next()
    return self:list("}")
  end
  return self:atom() or EMPTY
end

--- Optional [arg]
function Parser:opt_arg()
  self:skip_spaces()
  local t = self:peek()
  if t and t.ch == "[" then
    self:next()
    return self:list("]")
  end
end

--- Script text that fits in unicode super/subscripts, or nil.
local function scriptable(b, map)
  local s = b.flat or flat_of(b)
  if not s or s == "" then
    return nil
  end
  local out = {}
  for _, ch in ipairs(vim.fn.split(s, "\\zs")) do
    if not map[ch] then
      return nil
    end
    out[#out + 1] = map[ch]
  end
  return table.concat(out)
end

local function linear(b)
  local s = b.flat or flat_of(b)
  if not s then
    return nil
  end
  if vim.fn.strchars(s) > 1 and not s:match("^%b()$") then
    return "(" .. s .. ")"
  end
  return s
end

--- base^sup_sub
function Parser:scripts(base, sup, sub)
  local limits = base.limits and self.display
  if limits then
    local parts, bi = {}, 1
    if sup then
      parts[#parts + 1] = sup
      bi = 2
    end
    parts[#parts + 1] = base
    if sub then
      parts[#parts + 1] = sub
    end
    return vstack(parts, bi, base.base)
  end
  local usup = sup and scriptable(sup, SUP)
  local usub = sub and scriptable(sub, SUB)
  if (not sup or usup) and (not sub or usub) then
    return hcat({ base, text((usub or "") .. (usup or "")) })
  end
  if not self.display then
    local s = ""
    if sub then
      s = s .. (usub or ("_" .. (linear(sub) or "?")))
    end
    if sup then
      s = s .. (usup or ("^" .. (linear(sup) or "?")))
    end
    return hcat({ base, text(s) })
  end
  -- 2D: the superscript sits above the base's top row, the subscript below its bottom
  local w = math.max(sup and sup.w or 0, sub and sub.w or 0)
  local rows = {}
  local sup_rows = sup and #sup.rows or 0
  local above = #base.rows > 1 and math.max(0, sup_rows - 1) or sup_rows
  local below = sub and (#base.rows > 1 and math.max(0, #sub.rows - 1) or #sub.rows) or 0
  local h = above + #base.rows + below
  for r = 1, h do
    rows[r] = ""
  end
  if sup then
    -- the last row of sup lands on row `above` (or the base's first row when taller)
    local last = #base.rows > 1 and above + 1 or above
    for k = 1, sup_rows do
      rows[last - sup_rows + k] = pad(sup.rows[k], w)
    end
  end
  if sub then
    local first = #base.rows > 1 and above + #base.rows or above + #base.rows + 1
    for k = 1, #sub.rows do
      rows[first + k - 1] = pad(sub.rows[k], w)
    end
  end
  for r = 1, h do
    rows[r] = pad(rows[r], w)
  end
  return hcat({ base, { rows = rows, w = w, base = above + base.base } })
end

local function frac(num, den, display)
  if not display then
    -- ¹⁄ₙ when both fit in unicode scripts, else a/b
    local us, ub = scriptable(num, SUP), scriptable(den, SUB)
    if us and ub then
      return text(us .. "⁄" .. ub)
    end
    local a, b = linear(num), linear(den)
    if a and b then
      return text(a .. "/" .. b)
    end
  end
  local w = math.max(num.w, den.w) + 2
  local bar = text(string.rep("─", w))
  local b = vstack({ num, bar, den }, 2, 1)
  b.frac = true
  return b
end

local function sqrt(body, index, display)
  if not display and flat_of(body) then
    local s = flat_of(body)
    local inner = vim.fn.strchars(s) > 1 and ("(" .. s .. ")") or s
    return text((index and (scriptable(index, SUP) or "") or "") .. "√" .. inner)
  end
  local h = #body.rows
  local rows = { "  " .. string.rep("_", body.w) }
  for r = 1, h do
    local left = r == h and "╲│" or " │"
    rows[#rows + 1] = left .. body.rows[r]
  end
  if h == 1 then
    rows = { " " .. string.rep("_", body.w + 1), "√" .. " " .. body.rows[1] }
  end
  local b = { rows = rows, w = body.w + 2, base = body.base + 1 }
  if index then
    local idx = scriptable(index, SUP) or flat_of(index) or ""
    b = hcat({ { rows = { idx, "" }, w = dw(idx), base = 2 }, b })
  end
  return b
end

-- tall delimiters: { top, middle, bottom, single }
local TALL = {
  ["("] = { "⎛", "⎜", "⎝", "(" }, [")"] = { "⎞", "⎟", "⎠", ")" },
  ["["] = { "⎡", "⎢", "⎣", "[" }, ["]"] = { "⎤", "⎥", "⎦", "]" },
  ["{"] = { "⎧", "⎪", "⎩", "{", "⎨" }, ["}"] = { "⎫", "⎪", "⎭", "}", "⎬" },
  ["|"] = { "│", "│", "│", "|" }, ["‖"] = { "‖", "‖", "‖", "‖" },
  ["⌊"] = { "│", "│", "└", "⌊" }, ["⌋"] = { "│", "│", "┘", "⌋" },
  ["⌈"] = { "┌", "│", "│", "⌈" }, ["⌉"] = { "┐", "│", "│", "⌉" },
  ["⟨"] = { "╱", "⟨", "╲", "⟨" }, ["⟩"] = { "╲", "⟩", "╱", "⟩" },
}

local function delim(ch, h, base)
  if ch == "." or ch == "" then
    return { rows = vim.fn["repeat"]({ "" }, h), w = 0, base = base }
  end
  local t = TALL[ch]
  if h <= 1 or not t then
    local rows = { ch }
    for r = 2, h do
      rows[r] = ch
    end
    return { rows = rows, w = dw(ch), base = math.min(base, h) }
  end
  local rows = {}
  for r = 1, h do
    rows[r] = r == 1 and t[1] or r == h and t[3] or t[2]
  end
  if t[5] then -- braces have a middle piece
    rows[math.ceil(h / 2)] = h >= 3 and t[5] or rows[math.ceil(h / 2)]
  end
  return { rows = rows, w = 1, base = base }
end

local function wrap(body, l, r)
  return hcat({ delim(l, #body.rows, body.base), body, delim(r, #body.rows, body.base) })
end

function Parser:delimiter()
  self:skip_spaces()
  local t = self:next()
  if not t then
    return "."
  end
  if t.ch then
    return t.ch
  end
  return SYMBOLS[t.cmd] or t.cmd
end

local MATRIX = {
  matrix = { "", "" }, pmatrix = { "(", ")" }, bmatrix = { "[", "]" }, Bmatrix = { "{", "}" },
  vmatrix = { "|", "|" }, Vmatrix = { "‖", "‖" }, smallmatrix = { "", "" },
  cases = { "{", "" }, dcases = { "{", "" }, rcases = { "", "}" },
  array = { "", "" }, aligned = { "", "" }, align = { "", "" }, ["align*"] = { "", "" },
  alignat = { "", "" }, ["alignat*"] = { "", "" }, split = { "", "" }, gather = { "", "" },
  ["gather*"] = { "", "" }, gathered = { "", "" }, equation = { "", "" },
  ["equation*"] = { "", "" }, eqnarray = { "", "" }, ["eqnarray*"] = { "", "" },
  multline = { "", "" }, ["multline*"] = { "", "" },
}
local ALIGNED = { aligned = true, align = true, ["align*"] = true, alignat = true,
  ["alignat*"] = true, split = true, eqnarray = true, ["eqnarray*"] = true }

--- \begin{env} ... \end{env}: rows of cells split by & and \\
function Parser:environment(name)
  if name == "array" or name == "alignat" or name == "alignat*" then
    self:raw_group() -- column spec / count
  end
  local grid, row = {}, {}
  while true do
    local cell, stop = self:list(nil, true)
    row[#row + 1] = cell
    if stop ~= "&" then
      if #row > 1 or (row[1] and row[1].w > 0) then
        grid[#grid + 1] = row
      end
      row = {}
    end
    if stop == "end" or stop == nil then
      break
    end
  end
  local d = MATRIX[name] or { "", "" }
  if not self.display then
    -- inline: (a b; c d)
    local rows = {}
    for ri, r in ipairs(grid) do
      rows[ri] = table.concat(vim.tbl_map(function(c)
        return flat_of(c) or "?"
      end, r), " ")
    end
    local close = ({ ["{"] = "", ["("] = ")", ["["] = "]" })[d[1]] or d[2]
    return text(d[1] .. table.concat(rows, "; ") .. close)
  end
  local cols = 0
  for _, r in ipairs(grid) do
    cols = math.max(cols, #r)
  end
  local widths = {}
  for c = 1, cols do
    widths[c] = 0
    for _, r in ipairs(grid) do
      widths[c] = math.max(widths[c], r[c] and r[c].w or 0)
    end
  end
  local aligned = ALIGNED[name]
  local cases = name == "cases" or name == "dcases" or name == "rcases"
  local lines = {}
  for ri, r in ipairs(grid) do
    local parts = {}
    for c = 1, cols do
      local b = r[c] or EMPTY
      local w = widths[c]
      local left
      if aligned then
        -- "rlrl": odd columns right-aligned, even ones left-aligned
        left = c % 2 == 1 and w - b.w or 0
      elseif cases then
        left = 0
      else
        left = math.floor((w - b.w) / 2)
      end
      local gap = (c > 1 and not aligned) and text("  ") or EMPTY
      parts[#parts + 1] = gap
      parts[#parts + 1] = text(string.rep(" ", left))
      parts[#parts + 1] = b
      parts[#parts + 1] = text(string.rep(" ", w - b.w - left))
    end
    lines[ri] = hcat(parts)
  end
  if #lines == 0 then
    return EMPTY
  end
  -- a matrix with tall cells gets a blank row between its rows
  local tall = false
  for _, l in ipairs(lines) do
    tall = tall or #l.rows > 1
  end
  if tall and not aligned and #lines > 1 then
    local spaced = {}
    for k, l in ipairs(lines) do
      spaced[#spaced + 1] = l
      if k < #lines then
        spaced[#spaced + 1] = text(string.rep(" ", l.w))
      end
    end
    lines = spaced
  end
  -- rows are already padded to the same width; the baseline is the middle row
  local body = vstack(lines, 1, 1)
  body.base = math.ceil(#body.rows / 2)
  if d[1] == "" and d[2] == "" then
    return body
  end
  return wrap(
    hcat({ text(d[1] ~= "" and " " or ""), body, text(d[2] ~= "" and " " or "") }),
    d[1] ~= "" and d[1] or ".",
    d[2] ~= "" and d[2] or "."
  )
end

--- One atom (character, command, group), or nil at a stop token.
function Parser:atom()
  local t = self:peek()
  if not t then
    return nil
  end
  if t.ch == "{" then
    self:next()
    return self:list("}")
  end
  if t.ch then
    self:next()
    local ch = t.ch
    if SPACED_CHARS[ch] then
      local glyph = SPACED_CHARS[ch] == true and ch or SPACED_CHARS[ch]
      return text(glyph, "op")
    end
    if ch == "'" then
      return text("′")
    end
    if ch == "~" then
      return text(" ")
    end
    return text(ch)
  end
  local cmd = t.cmd
  self:next()
  if SPACED[cmd] then
    return text(SPACED[cmd], "op")
  end
  if SYMBOLS[cmd] then
    return text(SYMBOLS[cmd])
  end
  if SYMBOLS[cmd] == false then -- function names
    local b = text(cmd)
    b.limits = LIMITS[cmd] or nil
    b.func = true
    return b
  end
  if BIG[cmd] then
    local glyph = BIG[cmd]
    local b
    if self.display then
      if INTEGRAL[cmd] then
        b = cmd == "int" and { rows = { "⌠", "⎮", "⌡" }, w = 1, base = 2 } or text(glyph)
      else
        b = text(glyph)
      end
    else
      b = text(glyph)
    end
    b.limits = not INTEGRAL[cmd]
    b.big = true
    return b
  end
  if SPACES[cmd] then
    return text(SPACES[cmd])
  end
  if cmd == "frac" or cmd == "dfrac" or cmd == "tfrac" or cmd == "cfrac" then
    local num = self:arg()
    local den = self:arg()
    return frac(num, den, self.display and cmd ~= "tfrac")
  end
  if cmd == "binom" or cmd == "dbinom" or cmd == "tbinom" then
    local n, k = self:arg(), self:arg()
    if not self.display then
      return text("C(" .. (flat_of(n) or "?") .. ", " .. (flat_of(k) or "?") .. ")")
    end
    return wrap(vstack({ n, k }, 1, 1), "(", ")")
  end
  if cmd == "sqrt" then
    local index = self:opt_arg()
    return sqrt(self:arg(), index, self.display)
  end
  if cmd == "left" then
    local l = self:delimiter()
    local body, stop = self:list(nil, false, true)
    local r = stop == "right" and self:delimiter() or "."
    return wrap(body, l, r)
  end
  if cmd == "mathbb" or cmd == "Bbb" then
    local s = self:raw_group()
    return text((s:gsub(".", BB)))
  end
  if TEXT[cmd] then
    return text(self:raw_group())
  end
  if cmd == "operatorname" or cmd == "operatorname*" then
    local b = text(self:raw_group())
    b.limits = cmd == "operatorname*" or nil
    return b
  end
  if STYLE[cmd] then
    return self:arg()
  end
  if ACCENTS[cmd] then
    local b = self:arg()
    local s = flat_of(b)
    if s and vim.fn.strchars(s) == 1 then
      return text(s .. ACCENTS[cmd])
    end
    if self.display and (cmd == "overline" or cmd == "bar" or cmd == "widehat" or cmd == "hat") then
      local mark = (cmd == "overline" or cmd == "bar") and "‾" or "^"
      return vstack({ text(string.rep(mark, b.w)), b }, 2, b.base)
    end
    return b
  end
  if cmd == "underbrace" or cmd == "overbrace" then
    local b = self:arg()
    if not self.display then
      return b
    end
    local brace = cmd == "underbrace" and ("╰" .. string.rep("─", math.max(0, b.w - 2)) .. "╯")
      or ("╭" .. string.rep("─", math.max(0, b.w - 2)) .. "╮")
    local res = cmd == "underbrace" and vstack({ b, text(brace) }, 1, b.base)
      or vstack({ text(brace), b }, 2, b.base)
    res.limits = true
    return res
  end
  if cmd == "pmod" then
    local b = self:arg()
    return hcat({ text(" (mod "), b, text(")") })
  end
  if cmd == "bmod" or cmd == "mod" then
    return text(" mod ", "op")
  end
  if cmd == "begin" then
    local name = self:raw_group()
    return self:environment(name)
  end
  if cmd == "newline" then
    return nil
  end
  if IGNORE[cmd] then
    return text("")
  end
  if cmd == "not" then
    local b = self:atom() or EMPTY
    local s = flat_of(b)
    local NOT = { ["="] = "≠", ["∈"] = "∉", ["⊂"] = "⊄", ["≡"] = "≢", ["<"] = "≮", [">"] = "≯" }
    return text(NOT[s or ""] or ((s or "") .. "\u{338}"), "op")
  end
  if cmd == "stackrel" or cmd == "overset" or cmd == "underset" then
    local top, b = self:arg(), self:arg()
    if not self.display then
      return b
    end
    if cmd == "underset" then
      return vstack({ b, top }, 1, b.base)
    end
    return vstack({ top, b }, 2, b.base)
  end
  if cmd == "boxed" then
    local b = self:arg()
    local rows = { "┌" .. string.rep("─", b.w + 2) .. "┐" }
    for _, r in ipairs(b.rows) do
      rows[#rows + 1] = "│ " .. pad(r, b.w) .. " │"
    end
    rows[#rows + 1] = "└" .. string.rep("─", b.w + 2) .. "┘"
    return { rows = rows, w = b.w + 4, base = b.base + 1 }
  end
  if cmd == "color" or cmd == "textcolor" then
    self:raw_group()
    return cmd == "textcolor" and self:arg() or text("")
  end
  -- unknown: show it as written
  self.clean = false
  return text("\\" .. cmd)
end

--- Atoms up to `close` (or a stop token). Returns box, stop ("&", "\\", "end", "right", close, nil).
function Parser:list(close, in_env, in_left)
  local items = {}
  local stop
  while true do
    local t = self:peek()
    if not t then
      break
    end
    if close and t.ch == close then
      self:next()
      stop = close
      break
    end
    if in_env and t.ch == "&" then
      self:next()
      stop = "&"
      break
    end
    if t.newline or (t.cmd == "newline") then
      self:next()
      if in_env then
        stop = "\\"
        break
      end
      items[#items + 1] = { newline = true }
      goto continue
    end
    if t.cmd == "end" then
      self:next()
      self:raw_group()
      stop = "end"
      break
    end
    if in_left and t.cmd == "right" then
      self:next()
      stop = "right"
      break
    end
    if t.space then
      self:next()
      goto continue
    end
    if t.ch == "^" or t.ch == "_" then
      -- scripts on the previous atom (or an empty one)
      local base = #items > 0 and not items[#items].newline and table.remove(items) or text("")
      local sup, sub
      while self:peek() and (self:peek().ch == "^" or self:peek().ch == "_") do
        local which = self:next().ch
        -- scripts are set tight: "i=1", not "i = 1"
        self.tight = (self.tight or 0) + 1
        local a = self:arg()
        self.tight = self.tight - 1
        if which == "^" then
          sup = a
        else
          sub = a
        end
        self:skip_spaces()
      end
      local b = self:scripts(base, sup, sub)
      b.kind, b.func, b.big, b.limits = base.kind, base.func, base.big, base.limits
      items[#items + 1] = b
      goto continue
    end
    do
      local a = self:atom()
      if a then
        items[#items + 1] = a
      end
    end
    ::continue::
  end
  return self:join(items), stop
end

--- Join atoms: spacing around operators, line breaks (\\ outside environments) stack.
function Parser:join(items)
  local lines, cur = {}, {}
  for _, it in ipairs(items) do
    if it.w == 0 and #it.rows == 1 and not it.newline then
      -- \displaystyle and friends: nothing to show, and not an operand either
    elseif it.newline then
      lines[#lines + 1] = cur
      cur = {}
    else
      cur[#cur + 1] = it
    end
  end
  lines[#lines + 1] = cur
  local boxes = {}
  for _, l in ipairs(lines) do
    local parts = {}
    for k, it in ipairs(l) do
      local prev = l[k - 1]
      if it.kind == "op" then
        -- unary minus / plus at the start or after another operator: no spaces
        local sign = it.rows[1] == "−" or it.rows[1] == "+"
        local unary = sign and (not prev or prev.kind == "op")
        if unary or (self.tight or 0) > 0 then
          parts[#parts + 1] = it
        elseif k == 1 then
          -- a relation starting an aligned row ("&= b")
          parts[#parts + 1] = text(" ")
          parts[#parts + 1] = it
          parts[#parts + 1] = text(" ")
        else
          parts[#parts + 1] = text(" ")
          parts[#parts + 1] = it
          if k < #l then
            parts[#parts + 1] = text(" ")
          end
        end
      else
        -- "sin x", "x log y", "∑ x": a space around function names and after big operators
        if prev and prev.kind ~= "op" and (
          prev.limits
          or (prev.func and not (it.rows[it.base] or ""):match("^[%(%[|⎛⎡]"))
          or (it.func and not prev.func)
          or (prev.big and not it.big)
          or prev.frac or it.frac
        ) then
          parts[#parts + 1] = text(" ")
        end
        parts[#parts + 1] = it
      end
    end
    boxes[#boxes + 1] = #parts > 0 and hcat(parts) or EMPTY
  end
  if #boxes == 1 then
    return boxes[1]
  end
  local res = vstack(boxes, 1, boxes[1].base)
  for r = 1, #res.rows do
    res.rows[r] = pad(res.rows[r], res.w)
  end
  return res
end

---------------------------------------------------------------------------
-- public
---------------------------------------------------------------------------

local function trim_rows(rows)
  local out = {}
  for _, r in ipairs(rows) do
    out[#out + 1] = (r:gsub("%s+$", ""))
  end
  return out
end

--- Inline math as one line of text. Returns text, clean (false if it had unknown commands).
function M.inline(src)
  local p = new_parser(src, false)
  local b = p:list()
  if #b.rows > 1 then
    -- something insisted on 2D (an environment): flatten it
    return table.concat(vim.tbl_map(vim.trim, b.rows), "; "), p.clean
  end
  return vim.trim(b.rows[1] or ""), p.clean
end

--- Display math as lines. Returns lines, clean.
function M.display(src)
  local p = new_parser(src, true)
  local b = p:list()
  return trim_rows(b.rows), p.clean
end

--- Strip the math delimiters of a text/latex output: $..$, $$..$$, \[..\], \(..\),
--- and \begin{equation}... (kept: environments render as such).
function M.strip(src)
  src = vim.trim(src)
  local inner = src:match("^%$%$(.*)%$%$$") or src:match("^\\%[(.*)\\%]$") or src:match("^%$(.*)%$$")
    or src:match("^\\%((.*)\\%)$")
  return inner or src
end

return M
