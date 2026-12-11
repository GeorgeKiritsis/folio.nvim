#!/usr/bin/env bash
# Regenerates docs/screenshots/*.png from examples/demo.ipynb and examples/gallery.ipynb.
# Needs tmux and freeze (brew install charmbracelet/tap/freeze).
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
PY=${FOLIO_PYTHON:-$ROOT/.venv/bin/python}
OUT=$ROOT/docs/screenshots
# The font must cover braille (U+2800..U+28FF); freeze's built-in one doesn't.
FONT=${FONT:-$HOME/Library/Fonts/CaskaydiaCoveNerdFontMono-Regular.ttf}
FONT_FAMILY=${FONT_FAMILY:-CaskaydiaCove NFM}
BG=${BG:-#14161b} # Neovim's default dark Normal background
W=${W:-100}
H=${H:-42}
TMUX_CMD=(tmux -L folio-shots -f /dev/null)

TMP=$(mktemp -d)
cleanup() {
  "${TMUX_CMD[@]}" kill-server 2>/dev/null || true
  rm -rf "$TMP"
}
trap cleanup EXIT

mkdir -p "$OUT"

session() { # session STYLE HEIGHT [NOTEBOOK] [EXTRA_OPTS] [WIDTH]: (re)start nvim on a fresh notebook copy
  local nb=${3:-demo} extra=${4:-} width=${5:-$W}
  "${TMUX_CMD[@]}" kill-server 2>/dev/null || true
  cp "$ROOT/examples/$nb.ipynb" "$TMP/$nb.ipynb"
  "${TMUX_CMD[@]}" new-session -d -s shot -x "$width" -y "$2" \
    "nvim -u NONE -i NONE --cmd 'set rtp^=$ROOT' \
      --cmd 'set termguicolors noswapfile laststatus=0 noruler noshowcmd shortmess+=F' \
      --cmd \"lua require('folio').setup({ python = '$PY', style = '$1', $extra })\" \
      -c 'syntax on' $TMP/$nb.ipynb"
  wait_for "Run all" # the toolbar is up
}

keys() { "${TMUX_CMD[@]}" send-keys -t shot "$@"; }

wait_for() { # wait until the screen shows $1
  for _ in $(seq 1 100); do
    "${TMUX_CMD[@]}" capture-pane -t shot -p | grep -q -- "$1" && return 0
    sleep 0.2
  done
  echo "timed out waiting for: $1" >&2
  return 1
}

shot() { # shot NAME [raw]: freeze the current screen into docs/screenshots/NAME.png
  sleep 0.5
  if [ "${2:-}" != raw ]; then # raw: leave the mode alone (e.g. a completion menu is open)
    keys ':nohlsearch | echo ""' Enter
    sleep 0.3
  fi
  # tmux only emits a color when it changes, so it carries over line breaks;
  # freeze resets at each line, so repeat the active SGR state at every line start
  "${TMUX_CMD[@]}" capture-pane -t shot -e -p | python3 -c '
import re, sys
lines = sys.stdin.read().split("\n")
# drop the empty screen below the last cell ("~" lines, blank lines)
visible = lambda l: re.sub(r"\x1b\[[0-9;]*m", "", l).strip()
while lines and visible(lines[-1]) in ("", "~"):
    lines.pop()
state = []
for line in lines:
    prefix = "".join(state)
    for params in re.findall(r"\x1b\[([0-9;]*)m", line):
        if params in ("", "0"):
            state = []
        else:
            state.append("\x1b[" + params + "m")
    print(prefix + line)
' > "$TMP/$1.ansi"
  freeze -o "$OUT/$1.png" --window --padding 20 --margin 0 --border.radius 8 \
    --background "$BG" --shadow.blur 0 \
    --font.file "$FONT" --font.family "$FONT_FAMILY" --font.size 14 --font.ligatures=false --line-height 1.2 < "$TMP/$1.ansi"
  # 256 colors are plenty for a terminal and cut the file size by ~4x
  "$PY" -c "from PIL import Image; im = Image.open('$OUT/$1.png'); im.convert('RGB').quantize(256, dither=Image.Dither.NONE).save('$OUT/$1.png', optimize=True)"
  echo "wrote docs/screenshots/$1.png"
}

run_all() { # run_all LAST_HEADER LAST_OUTPUT: run everything, wait for the last cell's output
  keys ':NbRunAll' Enter 'G'
  wait_for "$1"
  # outputs below the last line need <C-e> to scroll into view
  for _ in $(seq 1 15); do keys C-e; done
  wait_for "$2"
  sleep 1
}

# hero and examples: one cell and its plot, nothing below
single() { # single NOTEBOOK WAIT_FOR SHOT
  session box 60 "$1" "plot = { width = 96, max_height = 30 }"
  keys ':NbRunAll' Enter
  wait_for "$2"
  keys 'gg' && shot "$3"
}
single subplots "damped waves⠀" hero-subplots
single lorenz "Lorenz attractor⠀" example-lorenz
single histogram "two populations⠀" example-histogram

session box "$H"
run_all "In \[6\]" "ZeroDivisionError: division by zero"
keys 'gg' && shot overview
keys '/rng = np' Enter 'k' 'zt' && shot scatter

# the two cell styles side by side, cursor in the second code cell
for style in box bar; do
  session "$style" 24
  run_all "In \[6\]" "ZeroDivisionError: division by zero"
  keys 'gg' '/import math' Enter 'k' 'zt' "/print('hello" Enter && shot "style-$style"
done

# gallery: one shot per kind of output
session box "$H" gallery
run_all "In \[17\]" "quantile"
while IFS='|' read -r name marker; do
  keys 'gg' "/$marker" Enter 'k' 'zt' && shot "gallery-$name"
done <<'SHOTS'
line|# line plot
scatter|# scatter
bar|# bar chart
hist|# histogram
errorbar|# errorbar
subplots|# subplots
log|# log scale
imshow|# imshow
pie|# pie
fill-between|# fill_between
contour|# contour
table|# small table
table-tall|# tall table
table-wide|# wide table
table-big|# big in both
SHOTS

# data science features, in a wider window so side panels have room
session box "$H" gallery "" 140
run_all "In \[17\]" "quantile"
keys 'gg' '/^tall$' Enter 'o' 'tall.' C-x C-o
sleep 2.5
shot feature-completion raw
keys C-e Escape 'u'
keys 'gg' '/^tall$' Enter
keys 'K'
sleep 2
shot feature-hover
keys 'j' # moving the cursor closes the hover window
keys ':NbVars' Enter
wait_for "variables"
sleep 1.5
keys 'gg'
shot feature-vars
keys ':NbVars' Enter
keys ':NbView tall' Enter
wait_for "1000 × 3"
keys '0' '40l' 's' # sort by the column under the cursor (noise) ...
wait_for "noise ↑"
keys 's' # ... descending
wait_for "noise ↓"
keys 'f'
sleep 0.5
keys 'x > 500' Enter # pandas query
wait_for "filter: x > 500"
keys 'gg'
shot feature-viewer
keys 'q'

single training "120/120" example-training
