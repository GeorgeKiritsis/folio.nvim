#!/usr/bin/env bash
# Regenerates docs/screenshots/*.png from examples/demo.ipynb.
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

session() { # session STYLE HEIGHT: (re)start nvim on a fresh copy of the demo
  "${TMUX_CMD[@]}" kill-server 2>/dev/null || true
  cp "$ROOT/examples/demo.ipynb" "$TMP/demo.ipynb"
  "${TMUX_CMD[@]}" new-session -d -s shot -x "$W" -y "$2" \
    "nvim -u NONE -i NONE --cmd 'set rtp^=$ROOT' \
      --cmd 'set termguicolors noswapfile laststatus=0 noruler noshowcmd shortmess+=F' \
      --cmd \"lua require('folio').setup({ python = '$PY', style = '$1' })\" \
      -c 'syntax on' $TMP/demo.ipynb"
  wait_for "markdown"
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

shot() { # shot NAME: freeze the current screen into docs/screenshots/NAME.png
  sleep 0.5
  keys ':nohlsearch | echo ""' Enter
  sleep 0.3
  # tmux only emits a color when it changes, so it carries over line breaks;
  # freeze resets at each line, so repeat the active SGR state at every line start
  "${TMUX_CMD[@]}" capture-pane -t shot -e -p | python3 -c '
import re, sys
state = []
for line in sys.stdin.read().split("\n"):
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
  echo "wrote docs/screenshots/$1.png"
}

run_all() {
  keys ':NbRunAll' Enter 'G'
  wait_for "In \[6\]"
  # outputs below the last line need <C-e> to scroll into view
  for _ in $(seq 1 12); do keys C-e; done
  wait_for "ZeroDivisionError: division by zero"
  sleep 1
}

session box "$H"
run_all
keys 'gg' && shot overview
keys '/import numpy' Enter 'k' 'zt' && shot plot
keys '/rng = np' Enter 'k' 'zt' && shot scatter

# the two cell styles side by side, cursor in the second code cell
for style in box bar; do
  session "$style" 24
  run_all
  keys 'gg' '/import math' Enter 'k' 'zt' "/print('hello" Enter && shot "style-$style"
done
