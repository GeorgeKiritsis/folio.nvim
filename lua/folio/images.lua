-- Real images in kitty-protocol terminals (kitty, Ghostty), also inside tmux.
--
-- An image is sent to the terminal once, then shown with kitty's unicode placeholders:
-- U+10EEEE characters whose foreground color is the image id and whose diacritics say
-- which row / column of the image each cell is. They are plain text, so they go in the
-- same virtual lines as every other output and scroll with the buffer.
-- https://sw.kovidgoyal.net/kitty/graphics-protocol/#unicode-placeholders
local api = vim.api

local M = {}

local PLACEHOLDER = "\u{10EEEE}"

-- rowcolumn-diacritics.txt from kitty: the n-th one stands for row / column n - 1
local DIACRITICS = {}
for hex in ([[
  0305 030D 030E 0310 0312 033D 033E 033F 0346 034A 034B 034C 0350 0351 0352 0357 035B 0363 0364
  0365 0366 0367 0368 0369 036A 036B 036C 036D 036E 036F 0483 0484 0485 0486 0487 0592 0593 0594
  0595 0597 0598 0599 059C 059D 059E 059F 05A0 05A1 05A8 05A9 05AB 05AC 05AF 05C4 0610 0611 0612
  0613 0614 0615 0616 0617 0657 0658 0659 065A 065B 065D 065E 06D6 06D7 06D8 06D9 06DA 06DB 06DC
  06DF 06E0 06E1 06E2 06E4 06E7 06E8 06EB 06EC 0730 0732 0733 0735 0736 073A 073D 073F 0740 0741
  0743 0745 0747 0749 074A 07EB 07EC 07ED 07EE 07EF 07F0 07F1 07F3 0816 0817 0818 0819 081B 081C
  081D 081E 081F 0820 0821 0822 0823 0825 0826 0827 0829 082A 082B 082C 082D 0951 0953 0954 0F82
  0F83 0F86 0F87 135D 135E 135F 17DD 193A 1A17 1A75 1A76 1A77 1A78 1A79 1A7A 1A7B 1A7C 1B6B 1B6D
  1B6E 1B6F 1B70 1B71 1B72 1B73 1CD0 1CD1 1CD2 1CDA 1CDB 1CE0 1DC0 1DC1 1DC3 1DC4 1DC5 1DC6 1DC7
  1DC8 1DC9 1DCB 1DCC 1DD1 1DD2 1DD3 1DD4 1DD5 1DD6 1DD7 1DD8 1DD9 1DDA 1DDB 1DDC 1DDD 1DDE 1DDF
  1DE0 1DE1 1DE2 1DE3 1DE4 1DE5 1DE6 1DFE 20D0 20D1 20D4 20D5 20D6 20D7 20DB 20DC 20E1 20E7 20E9
  20F0 2CEF 2CF0 2CF1 2DE0 2DE1 2DE2 2DE3 2DE4 2DE5 2DE6 2DE7 2DE8 2DE9 2DEA 2DEB 2DEC 2DED 2DEE
  2DEF 2DF0 2DF1 2DF2 2DF3 2DF4 2DF5 2DF6 2DF7 2DF8 2DF9 2DFA 2DFB 2DFC 2DFD 2DFE 2DFF A66F A67C
  A67D A6F0 A6F1 A8E0 A8E1 A8E2 A8E3 A8E4 A8E5 A8E6 A8E7 A8E8 A8E9 A8EA A8EB A8EC A8ED A8EE A8EF
  A8F0 A8F1 AAB0 AAB2 AAB3 AAB7 AAB8 AABE AABF AAC1 FE20 FE21 FE22 FE23 FE24 FE25 FE26 10A0F
  10A38 1D185 1D186 1D187 1D188 1D189 1D1AA 1D1AB 1D1AC 1D1AD 1D242 1D243 1D244
]]):gmatch("%x+") do
  DIACRITICS[#DIACRITICS + 1] = vim.fn.nr2char(tonumber(hex, 16))
end

--- Send an escape sequence to the terminal (replaced in tests).
--- Inside tmux? $TMUX alone isn't enough: a terminal started from a tmux pane inherits it.
local function in_tmux()
  local term = vim.env.TERM or ""
  return vim.env.TMUX ~= nil and (term:find("^tmux") ~= nil or term:find("^screen") ~= nil)
end

function M.write(data)
  if in_tmux() then
    -- tmux passes it on with allow-passthrough on; ESCs inside are doubled
    data = "\27Ptmux;" .. data:gsub("\27", "\27\27") .. "\27\\"
  end
  -- Neovim keeps the terminal non-blocking, so a write may take only part of the data
  -- (io.stdout and uv tty handles silently drop the rest): write until all of it is out
  local off, waits = 1, 0
  while off <= #data do
    local n = vim.uv.fs_write(1, off == 1 and data or data:sub(off))
    if n and n > 0 then
      off = off + n
    else
      waits = waits + 1
      if waits > 5000 then
        return
      end
      vim.uv.sleep(1)
    end
  end
end

local function command(control, payload)
  M.write("\27_G" .. control .. (payload and (";" .. payload) or "") .. "\27\\")
end

--- Is this terminal likely to speak the kitty graphics protocol?
function M.supported()
  local term, prog = vim.env.TERM or "", vim.env.TERM_PROGRAM or ""
  return vim.env.KITTY_WINDOW_ID ~= nil or term:find("kitty") ~= nil or term:find("ghostty") ~= nil
    or prog == "ghostty" or vim.env.GHOSTTY_RESOURCES_DIR ~= nil
end

---------------------------------------------------------------------------
-- cell size: how many rows an image of a given width needs
---------------------------------------------------------------------------

local cell_ratio -- cell height / cell width in pixels

local function ratio()
  if cell_ratio then
    return cell_ratio
  end
  cell_ratio = 2.0 -- typical; used when the terminal doesn't tell
  local ok, ffi = pcall(require, "ffi")
  if ok then
    pcall(ffi.cdef, "struct folio_winsize { unsigned short row, col, xpixel, ypixel; };"
      .. "int ioctl(int fd, unsigned long request, ...);")
    local TIOCGWINSZ = vim.fn.has("mac") == 1 and 0x40087468 or 0x5413
    local ws = ffi.new("struct folio_winsize")
    local ok_call, rc = pcall(ffi.C.ioctl, 1, TIOCGWINSZ, ws)
    if ok_call and rc == 0 and ws.xpixel > 0 and ws.ypixel > 0 and ws.col > 0 and ws.row > 0 then
      cell_ratio = (ws.ypixel / ws.row) / (ws.xpixel / ws.col)
    end
  end
  return cell_ratio
end

--- Width and height in pixels of a base64 PNG, from its IHDR chunk.
local function png_size(b64)
  local ok, head = pcall(vim.base64.decode, b64:sub(1, 44))
  if not ok or head:sub(2, 4) ~= "PNG" then
    return nil
  end
  local function u32(i)
    local a, b, c, d = head:byte(i, i + 3)
    return ((a * 256 + b) * 256 + c) * 256 + d
  end
  return u32(17), u32(21)
end

---------------------------------------------------------------------------
-- images
---------------------------------------------------------------------------

-- ids start somewhere random: images from an earlier Neovim may still be in the terminal
local next_id = math.random(1, 0xffff) * 64
local by_data = setmetatable({}, { __mode = "k" }) -- output data table -> image

--- An image for a base64 PNG (sent to the terminal on first use).
local function image(data, b64)
  local img = by_data[data]
  if img then
    return img
  end
  next_id = next_id % 0xffffff + 1
  img = { id = next_id, b64 = b64:gsub("%s", "") }
  img.w, img.h = png_size(img.b64)
  by_data[data] = img
  -- a=t: transmit only; f=100: PNG; q=2: no replies (they would end up as keystrokes)
  local chunk = 4096
  for i = 1, #img.b64, chunk do
    local more = i + chunk <= #img.b64 and 1 or 0
    local control = i == 1 and ("a=t,f=100,q=2,i=%d,m=%d"):format(img.id, more) or ("m=%d"):format(more)
    command(control, img.b64:sub(i, i + chunk - 1))
  end
  return img
end

--- Virtual lines showing a PNG output, at most `width` columns by `max_rows` rows.
--- `gutter` goes in front of every line. Returns nil when the data isn't a usable PNG.
function M.lines(data, width, max_rows, gutter)
  local b64 = data["image/png"]
  if type(b64) == "table" then
    b64 = table.concat(b64)
  end
  if type(b64) ~= "string" then
    return nil
  end
  local img = image(data, b64)
  if not img.w then
    return nil
  end
  -- fit width x rows (in cells) to the image's aspect ratio
  local cols = math.min(width, #DIACRITICS)
  local rows = math.max(1, math.floor(cols * img.h / img.w / ratio() + 0.5))
  if rows > math.min(max_rows, #DIACRITICS) then
    rows = math.min(max_rows, #DIACRITICS)
    cols = math.max(1, math.floor(rows * ratio() * img.w / img.h + 0.5))
  end
  if img.cols ~= cols or img.rows ~= rows then
    -- (re)place it: one virtual placement, cols x rows cells, shown by the placeholders
    command(("a=d,d=i,i=%d,q=2"):format(img.id))
    command(("a=p,U=1,i=%d,c=%d,r=%d,q=2"):format(img.id, cols, rows))
    img.cols, img.rows = cols, rows
  end
  local hl = "FolioImage" .. img.id
  if vim.tbl_isempty(api.nvim_get_hl(0, { name = hl })) then
    api.nvim_set_hl(0, hl, { fg = img.id })
  end
  local out = {}
  for r = 1, rows do
    local cells = {}
    for c = 1, cols do
      cells[c] = PLACEHOLDER .. DIACRITICS[r] .. DIACRITICS[c]
    end
    out[r] = { gutter, { table.concat(cells), hl } }
  end
  return out
end

--- Forget every image (they are sent again when shown).
function M.reset()
  for data, img in pairs(by_data) do
    command(("a=d,d=I,i=%d,q=2"):format(img.id))
    by_data[data] = nil
  end
  cell_ratio = nil
end

return M
