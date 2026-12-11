#!/usr/bin/env bash
# Regenerates docs/screenshots/images-braille-kitty.png: the same notebook with
# images = "braille" (left) and images = "kitty" (right), side by side.
# Needs tmux and freeze, like scripts/screenshots.sh.
#
# The kitty side is composited: freeze can only draw text, so the placeholder cells are
# marked, located in the render, and the cell's real PNG is fitted into them like kitty does.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=$ROOT/docs/screenshots/images-braille-kitty.png
PY=${FOLIO_PYTHON:-$ROOT/.venv/bin/python}
FONT=${FONT:-$HOME/Library/Fonts/CaskaydiaCoveNerdFontMono-Regular.ttf}
FONT_FAMILY=${FONT_FAMILY:-CaskaydiaCove NFM}
BG=${BG:-#14161b}
W=104
H=58
TMP=$(mktemp -d)
T() { tmux -L folio-imgshot -f /dev/null "$@"; }
cleanup() { T kill-server 2>/dev/null || true; rm -rf "$TMP"; }
trap cleanup EXIT

wait_for() { # wait_for SESSION TEXT
  for _ in $(seq 1 150); do
    grep -q -- "$2" <<<"$(T capture-pane -t "$1" -p)" && return 0
    sleep 0.2
  done
  echo "timed out waiting for: $2 in $1" >&2
  return 1
}

capture() { # capture SESSION FILE (same SGR carry-over fix as screenshots.sh)
  T capture-pane -t "$1" -e -p | python3 -c '
import re, sys
lines = sys.stdin.read().split("\n")
visible = lambda l: re.sub(r"\x1b\[[0-9;]*m", "", l).strip()
while lines and visible(lines[-1]) in ("", "~"):
    lines.pop()
state = []
for line in lines:
    prefix = "".join(state)
    for params in re.findall(r"\x1b\[([0-9;]*)m", line):
        state = [] if params in ("", "0") else state + ["\x1b[" + params + "m"]
    print(prefix + line)
' > "$2"
}

freeze_png() {
  freeze -o "$2" --window --padding 20 --margin 0 --border.radius 8 \
    --background "$BG" --shadow.blur 0 \
    --font.file "$FONT" --font.family "$FONT_FAMILY" --font.size 14 --font.ligatures=false --line-height 1.2 < "$1" > /dev/null
}

T kill-server 2>/dev/null || true
for mode in braille kitty; do
  mkdir -p "$TMP/$mode"
  cp "$ROOT/examples/subplots.ipynb" "$TMP/$mode/subplots.ipynb"
  T new-session -d -s "$mode" -x "$W" -y "$H" "nvim -u NONE -i NONE --cmd 'set rtp^=$ROOT' \
    --cmd 'set termguicolors noswapfile laststatus=0 noruler noshowcmd shortmess+=F' \
    --cmd \"lua require('folio').setup({ python = '$PY', style = 'box', images = '$mode', plot = { width = 86, max_height = 28 } })\" \
    -c 'syntax on' $TMP/$mode/subplots.ipynb"
done
for mode in braille kitty; do wait_for "$mode" "▶▶"; done
for mode in braille kitty; do T send-keys -t "$mode" ':NbRunAll' Enter; done
for mode in braille kitty; do wait_for "$mode" "In \[1\] ·"; done
sleep 2
for mode in braille kitty; do
  T send-keys -t "$mode" ':w' Enter 'gg' ':nohlsearch | echo ""' Enter
done
sleep 1
for mode in braille kitty; do capture "$mode" "$TMP/$mode.ansi"; done

# kitty side: each placeholder cluster -> a magenta full block, so its cells can be found
python3 - "$TMP/kitty.ansi" <<'PY'
import re, sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
n = len(re.findall("\U0010EEEE", s))
s = re.sub("\U0010EEEE[̀-\U0001FFFF]{0,3}", "\x1b[38;2;255;0;255m█", s)
open(p, "w", encoding="utf-8").write(s)
print("placeholders:", n)
PY

freeze_png "$TMP/braille.ansi" "$TMP/braille.png"
freeze_png "$TMP/kitty.ansi" "$TMP/kitty.png"

"$PY" - "$TMP" "$OUT" "$BG" <<'PY'
import base64, io, json, sys
from PIL import Image
tmp, out, bg = sys.argv[1], sys.argv[2], sys.argv[3]
bgc = tuple(int(bg[i:i + 2], 16) for i in (1, 3, 5))

# the real PNG output of the cell
nb = json.load(open(f"{tmp}/kitty/subplots.ipynb"))
png = next(o["data"]["image/png"] for c in nb["cells"] for o in c.get("outputs", [])
           if "image/png" in o.get("data", {}))
plot = Image.open(io.BytesIO(base64.b64decode("".join(png) if isinstance(png, list) else png))).convert("RGB")

im = Image.open(f"{tmp}/kitty.png").convert("RGBA")
px = im.load()
xs, ys = [], []
for y in range(im.height):
    for x in range(im.width):
        r, g, b, _ = px[x, y]
        if r > 200 and g < 60 and b > 200:
            xs.append(x); ys.append(y)
x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)
box_w, box_h = x1 - x0 + 1, y1 - y0 + 1
# clear the marker cells, then fit the image into them keeping its aspect, centered (as kitty does)
im.paste(bgc + (255,), (x0, y0, x1 + 1, y1 + 1))
scale = min(box_w / plot.width, box_h / plot.height)
fit = plot.resize((round(plot.width * scale), round(plot.height * scale)), Image.LANCZOS)
im.paste(fit, (x0 + (box_w - fit.width) // 2, y0 + (box_h - fit.height) // 2))
print("image box", box_w, "x", box_h, "plot", plot.size)

left = Image.open(f"{tmp}/braille.png").convert("RGBA")
gap = 24
w, h = left.width + gap + im.width, max(left.height, im.height)
canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))  # transparent around the windows
canvas.alpha_composite(left, (0, 0))
canvas.alpha_composite(im, (left.width + gap, 0))
# half size, and 256 colors like the other screenshots: both windows together are ~2x as wide
canvas = canvas.resize((canvas.width // 2, canvas.height // 2), Image.LANCZOS)
canvas.quantize(256, dither=Image.Dither.NONE).save(out, optimize=True)
print("wrote", out)
PY
