"""Braille plotting: every character is a 2x4 grid of dots (U+2800..U+28FF).

Rendered plots are sent to Neovim as rows of [text, color] segments, where
color is "#rrggbb" or None (use the theme's foreground).
"""

import base64
import io

BLANK = 0x2800

# Bit for each dot, indexed by local_x + local_y * 2.
DOT_MAP = (
    0x01, 0x08,
    0x02, 0x10,
    0x04, 0x20,
    0x40, 0x80,
)


class Canvas:
    def __init__(self, width, height):
        self.width, self.height = width, height
        self.cells = [0] * (width * height)
        self.colors = [None] * (width * height)
        self.text_cells = {}  # cell index -> character, drawn over the dots

    def set(self, x, y, color=None):
        if x < 0 or y < 0 or x >= self.width * 2 or y >= self.height * 4:
            return
        i = x // 2 + (y // 4) * self.width
        self.cells[i] |= DOT_MAP[x % 2 + (y % 4) * 2]
        if color is not None:
            self.colors[i] = color

    def line(self, x0, y0, x1, y1, color=None):
        """Bresenham, step for step the same as braille_map_line_at."""
        dx, dy = abs(x1 - x0), abs(y1 - y0)
        sx = 1 if x0 < x1 else -1
        sy = 1 if y0 < y1 else -1
        err = int((dx if dx > dy else -dy) / 2)  # C division truncates toward zero
        x, y = x0, y0
        while True:
            self.set(x, y, color)
            if x == x1 and y == y1:
                break
            e2 = err
            if e2 > -dx:
                err -= dy
                x += sx
            if e2 < dy:
                err += dx
                y += sy

    def text(self, cx, cy, s, color=None):
        for k, ch in enumerate(s):
            x = cx + k
            if 0 <= x < self.width and 0 <= cy < self.height:
                i = x + cy * self.width
                self.text_cells[i] = ch
                self.colors[i] = color

    def char(self, i):
        return self.text_cells.get(i) or chr(BLANK | self.cells[i])

    def rows(self):
        w = self.width
        return ["".join(self.char(y * w + x) for x in range(w)) for y in range(self.height)]

    def segments(self):
        """Rows of [text, color] runs, merged where the color doesn't change."""
        out = []
        for y in range(self.height):
            row = []
            for x in range(self.width):
                i = y * self.width + x
                ch, color = self.char(i), self.colors[i]
                if row and row[-1][1] == color:
                    row[-1][0] += ch
                else:
                    row.append([ch, color])
            out.append(row)
        return out


def _hex(rgb):
    """Quantized "#rrggbb", or None for greys so axes/text follow the theme."""
    r, g, b = (int(v) for v in rgb)
    if max(r, g, b) - min(r, g, b) < 40:
        return None
    q = lambda v: min(255, round(v / 17) * 17)  # noqa: E731
    return "#%02x%02x%02x" % (q(r), q(g), q(b))


def fit(width, max_height, px_w, px_h):
    """Character grid for an image, keeping its aspect ratio (braille dots are ~square)."""
    height = max(1, round(width * 2 * px_h / px_w / 4))
    if height > max_height:
        height = max_height
        width = max(1, round(height * 4 * px_w / px_h / 2))
    return width, height


def from_png(b64, width, max_height, threshold=0.18, supersample=3):
    """Rasterize a base64 PNG/JPEG into braille segments."""
    try:
        import numpy as np
        from PIL import Image
    except ImportError:
        return {"error": "install pillow and numpy for braille plots"}

    img = Image.open(io.BytesIO(base64.b64decode(b64)))
    if img.mode in ("RGBA", "LA", "P"):
        img = img.convert("RGBA")
        flat = Image.new("RGBA", img.size, (255, 255, 255, 255))
        flat.alpha_composite(img)
        img = flat
    img = img.convert("RGB")

    width, height = fit(width, max_height, *img.size)
    S = supersample
    arr = np.asarray(img.resize((width * 2 * S, height * 4 * S), Image.Resampling.BOX), dtype=np.float32)

    # Background: the most common color on the border.
    border = np.concatenate([arr[0], arr[-1], arr[:, 0], arr[:, -1]]).astype(np.int32)
    colors, counts = np.unique(border, axis=0, return_counts=True)
    bg = colors[counts.argmax()].astype(np.float32)

    dist = np.sqrt(((arr - bg) ** 2).sum(-1)) / 441.7  # 0..1
    on_sub = dist > threshold

    # A dot is on if any sub-pixel in its SxS block is on (keeps thin lines visible).
    dots = on_sub.reshape(height * 4, S, width * 2, S).any(axis=(1, 3))

    canvas = Canvas(width, height)
    bits = dots.reshape(height, 4, width, 2)
    for ly in range(4):
        for lx in range(2):
            layer = bits[:, ly, :, lx]
            for cy, cx in zip(*np.nonzero(layer)):
                canvas.cells[cx + cy * width] |= DOT_MAP[lx + ly * 2]

    # Color of each character cell: mean of its "on" sub-pixels.
    cell_rgb = arr.reshape(height, 4 * S, width, 2 * S, 3)
    cell_on = on_sub.reshape(height, 4 * S, width, 2 * S)
    n = cell_on.sum(axis=(1, 3))
    sums = (cell_rgb * cell_on[..., None]).sum(axis=(1, 3))
    for cy, cx in zip(*np.nonzero(n)):
        canvas.colors[cx + cy * width] = _hex(sums[cy, cx] / n[cy, cx])

    return {"segments": canvas.segments(), "width": width, "height": height}
