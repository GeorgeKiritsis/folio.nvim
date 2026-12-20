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

    def line(self, x0, y0, x1, y1, color=None, plot=None):
        """Bresenham, step for step the same as braille_map_line_at.

        `plot(x, y, color)` replaces set(), e.g. to clip to a plot area.
        """
        put = plot or self.set
        dx, dy = abs(x1 - x0), abs(y1 - y0)
        sx = 1 if x0 < x1 else -1
        sy = 1 if y0 < y1 else -1
        err = int((dx if dx > dy else -dy) / 2)  # C division truncates toward zero
        x, y = x0, y0
        while True:
            put(x, y, color)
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


# -- vector rendering of matplotlib figures ----------------------------------

def _mpl_hex(color):
    from matplotlib.colors import to_rgb

    try:
        return _hex([v * 255 for v in to_rgb(color)])
    except ValueError:
        return None


def _ax_rect(ax, width, height):
    """Character rectangle (x0, y0, x1, y1), end exclusive, for an axes."""
    spec = ax.get_subplotspec() if hasattr(ax, "get_subplotspec") else None
    if spec is not None:
        nrows, ncols = spec.get_gridspec().get_geometry()
        r0, r1 = spec.rowspan.start, spec.rowspan.stop
        c0, c1 = spec.colspan.start, spec.colspan.stop
        return (c0 * width // ncols, r0 * height // nrows, c1 * width // ncols, r1 * height // nrows)
    b = ax.get_position()
    return (int(b.x0 * width), int((1 - b.y1) * height), int(b.x1 * width), int((1 - b.y0) * height))


_SUPERSCRIPT = str.maketrans("0123456789-+−", "⁰¹²³⁴⁵⁶⁷⁸⁹⁻⁺⁻")
_MATH_SYMBOLS = {r"\times": "×", r"\cdot": "·", r"\minus": "−", r"\pi": "π", r"\alpha": "α",
                 r"\beta": "β", r"\mu": "μ", r"\sigma": "σ", r"\lambda": "λ", r"\theta": "θ"}


def plain(text):
    """Matplotlib mathtext ("$\\mathdefault{10^{-1}}$") as plain text ("10⁻¹")."""
    import re

    text = str(text)  # FixedFormatter hands back whatever the labels were, e.g. boxplot's numpy ints
    if "$" not in text:
        return text
    text = text.replace("$", "")
    text = re.sub(r"\\mathdefault\{([^{}]*(?:\{[^{}]*\}[^{}]*)*)\}", r"\1", text)
    text = re.sub(r"\^\{([^{}]*)\}", lambda m: m.group(1).translate(_SUPERSCRIPT), text)
    text = re.sub(r"\^(.)", lambda m: m.group(1).translate(_SUPERSCRIPT), text)
    for k, v in _MATH_SYMBOLS.items():
        text = text.replace(k, v)
    return text.replace("{", "").replace("}", "").replace("\\", "")


def _ticks(axis, lo, hi):
    locs = [v for v in axis.get_major_locator()() if min(lo, hi) <= v <= max(lo, hi)]
    labels = axis.get_major_formatter().format_ticks(locs) if locs else []
    return list(zip(locs, map(plain, labels)))


def supports(fig):
    """True if every artist in the figure can be drawn as vectors.

    Anything else (images, filled areas, contours, pies, 3D/polar axes...) is left to
    the raster path, which shows everything, just less sharply.
    """
    from matplotlib.collections import LineCollection, PathCollection
    from matplotlib.patches import Rectangle

    for ax in fig.axes:
        if not ax.get_visible():
            continue
        if ax.name != "rectilinear" or ax.images:
            return False
        for coll in ax.collections:
            if coll.get_visible() and type(coll) not in (PathCollection, LineCollection):
                return False
        for patch in ax.patches:
            if patch.get_visible() and not isinstance(patch, Rectangle):
                return False
    return True


def _draw_axes(canvas, ax, rect, renderer=None):
    import numpy as np
    from matplotlib.collections import LineCollection, PathCollection
    from matplotlib.patches import Rectangle
    from matplotlib.transforms import IdentityTransform

    x0, y0, x1, y1 = rect
    title = plain(ax.get_title())
    ylabel = plain(ax.get_ylabel())
    to_axes = ax.transScale + ax.transLimits  # data -> 0..1 (handles log scales)
    from_display = ax.transAxes.inverted()  # display -> 0..1

    yticks = _ticks(ax.yaxis, *ax.get_ylim())
    label_w = max((len(t) for _, t in yticks), default=0)
    left = x0 + label_w + 1
    right = x1 - 1
    # The y label goes across, above the y axis (stacked letters are hard to read), on
    # the title's row when they don't meet.
    title_col = left + max(0, (right - left - len(title)) // 2)
    ylabel_row = y0 if not title or x0 + len(ylabel) < title_col else y0 + 1
    top = max(y0 + (1 if title else 0), ylabel_row + 1 if ylabel else 0)
    # x tick labels: across, or with plt.xticks(rotation=...) one letter per row, slanting
    # (up to the right, ending at the tick; or down from it) or straight down from 75°
    xticks = _ticks(ax.xaxis, *ax.get_xlim())
    shown = [t for t in ax.xaxis.get_majorticklabels() if t.get_visible() and t.get_text()]
    rotation = (shown[0].get_rotation() + 90) % 180 - 90 if shown else 0  # -90..90
    slant = 0 if abs(rotation) < 15 else 1 if 15 <= rotation < 75 else -1 if -75 < rotation <= -15 else 2
    # They may take a third of the height; longer ones go across instead, where a label
    # that doesn't fit is left out rather than cut (a date without its day says nothing).
    longest = max((len(t) for _, t in xticks), default=0)
    if longest > max(2, (y1 - y0) // 3):
        slant = 0
    xtick_rows = longest if slant else 1
    bottom = y1 - 1 - xtick_rows - (1 if ax.get_xlabel() else 0)  # last plot row; x tick labels go below it
    if right - left < 4 or bottom - top < 2:
        return

    # Plot area in dots.
    X0, X1 = left * 2, right * 2 + 1
    Y0, Y1 = top * 4, bottom * 4 + 2  # the frame takes the lowest dot row of `bottom`
    span_x, span_y = X1 - X0, Y1 - Y0

    def dots(xy, transform):
        """Points in the artist's own coordinates -> dot positions (and which are finite)."""
        xy = np.asarray(xy, dtype=float).reshape(-1, 2)
        uv = from_display.transform(transform.transform(xy))
        px = X0 + uv[:, 0] * span_x
        py = Y1 - uv[:, 1] * span_y
        ok = np.isfinite(px) & np.isfinite(py)
        # clamp far-away points so Bresenham stays cheap
        px = np.clip(np.nan_to_num(px), X0 - span_x, X1 + span_x).round().astype(int)
        py = np.clip(np.nan_to_num(py), Y0 - span_y, Y1 + span_y).round().astype(int)
        return px, py, ok

    def plot(x, y, color):
        if X0 <= x <= X1 and Y0 <= y <= Y1:
            canvas.set(x, y, color)

    # Grid (ax.grid()): matplotlib keeps it on the ticks, not in ax.lines. A dot every
    # 4 along each line, drawn first so the data goes over it.
    for lines, across in ((ax.get_xgridlines(), False), (ax.get_ygridlines(), True)):
        for ln in lines:
            px, py, ok = dots(ln.get_xydata(), ln.get_transform())
            if ln.get_visible() and ok.all() and len(px) == 2:
                canvas.line(px[0], py[0], px[1], py[1], _mpl_hex(ln.get_color()),
                            lambda x, y, c, a=across: (x if a else y) % 4 == 2 and plot(x, y, c))

    # Bars / histograms: filled rectangles.
    for patch in ax.patches:
        if isinstance(patch, Rectangle) and patch.get_visible():
            px, py, ok = dots(patch.get_path().vertices, patch.get_transform())
            if ok.all():
                color = _mpl_hex(patch.get_facecolor())
                for x in range(min(px), max(px) + 1):
                    for y in range(min(py), max(py) + 1):
                        plot(x, y, color)

    # Lines (with or without markers).
    for ln in ax.get_lines():
        if not ln.get_visible():
            continue
        px, py, ok = dots(ln.get_xydata(), ln.get_transform())  # also axhline & co
        color = _mpl_hex(ln.get_color())
        connect = ln.get_linestyle() not in ("None", "", " ")
        for i in range(len(px)):
            if not ok[i]:
                continue
            if connect and i > 0 and ok[i - 1]:
                canvas.line(px[i - 1], py[i - 1], px[i], py[i], color, plot)
            else:
                plot(px[i], py[i], color)

    # Scatter plots.
    for coll in ax.collections:
        if isinstance(coll, PathCollection) and coll.get_visible():
            offsets = coll.get_offsets()
            if len(offsets) == 0:
                continue
            px, py, ok = dots(offsets, coll.get_offset_transform())
            faces = coll.get_facecolors()
            for i in range(len(px)):
                if ok[i]:
                    rgba = faces[i % len(faces)] if len(faces) else (0, 0, 0, 1)
                    plot(px[i], py[i], _mpl_hex(rgba[:3]))

    # errorbar / vlines / hlines
    for coll in ax.collections:
        if isinstance(coll, LineCollection) and coll.get_visible():
            colors = coll.get_colors()
            for k, seg in enumerate(coll.get_segments()):
                px, py, ok = dots(seg, coll.get_transform())
                color = _mpl_hex(colors[k % len(colors)][:3]) if len(colors) else None
                for i in range(1, len(px)):
                    if ok[i] and ok[i - 1]:
                        canvas.line(px[i - 1], py[i - 1], px[i], py[i], color, plot)

    # text() / annotate(): placed where matplotlib drew them (annotations only know
    # their position after a draw)
    for t in ax.texts if renderer is not None else ():
        text = plain(t.get_text())
        if not t.get_visible() or not text or "\n" in text:
            continue
        bb = t.get_window_extent(renderer)
        px, py, ok = dots([(bb.x0, (bb.y0 + bb.y1) / 2)], IdentityTransform())  # already display coords
        if ok[0]:
            canvas.text(max(left, int(px[0] // 2)), int(py[0] // 4), text[: right - left])

    # Frame: left and bottom axis lines.
    for y in range(Y0, Y1 + 1):
        canvas.set(X0 - 1, y)
    for x in range(X0 - 1, X1 + 1):
        canvas.set(x, Y1 + 1)

    # Tick labels.
    for v, text in yticks:
        (_, ty), = to_axes.transform([(ax.get_xlim()[0], v)])
        row = int(round((Y1 - ty * span_y) / 4 - 0.4))
        if top <= row <= bottom:
            canvas.text(left - 1 - len(text), row, text)
    last_end = -1
    for v, text in xticks:
        (tx, _), = to_axes.transform([(v, ax.get_ylim()[0])])
        if slant:
            at = int(round((X0 + tx * span_x) / 2))
            if at <= last_end:
                continue
            last_end = at
            for k, ch in enumerate(text):
                if slant == 1:  # reads up to the right and ends under the tick
                    canvas.text(at - len(text) + 1 + k, bottom + len(text) - k, ch)
                else:
                    canvas.text(at + (k if slant == -1 else 0), bottom + 1 + k, ch)
            continue
        col = int(round((X0 + tx * span_x) / 2)) - len(text) // 2
        col = max(x0, min(col, x1 - len(text)))
        if col > last_end:
            canvas.text(col, bottom + 1, text)
            last_end = col + len(text)

    if title:
        canvas.text(title_col, y0, title[: x1 - x0])
    if ylabel:
        canvas.text(x0, ylabel_row, ylabel[: x1 - x0])
    if ax.get_xlabel():
        xl = plain(ax.get_xlabel())
        canvas.text(left + max(0, (right - left - len(xl)) // 2), bottom + 1 + xtick_rows, xl[: x1 - x0])

    # Legend, where matplotlib put it (loc=, "best", bbox_to_anchor); top right without a draw.
    legend = ax.get_legend()
    if legend is not None and legend.get_visible():
        handles = getattr(legend, "legend_handles", None) or getattr(legend, "legendHandles", [])
        entries = [(plain(t.get_text()), h) for t, h in zip(legend.get_texts(), handles)]
        width = max((len(t) for t, _ in entries), default=0) + 4  # " ━ label "
        col, row = right - width, top
        if renderer is not None and entries:
            (u0, v0), (u1, v1) = from_display.transform(legend.get_window_extent(renderer).get_points())
            # Our box is a different size than matplotlib's, so keep the edge it hugs.
            cu, cv = (u0 + u1) / 2, (v0 + v1) / 2
            if cu > 0.55:
                col = int(round((X0 + u1 * span_x) / 2)) - width + 1
            elif cu < 0.45:
                col = int(round((X0 + u0 * span_x) / 2))
            else:
                col = int(round((X0 + cu * span_x) / 2)) - width // 2
            if cv >= 0.5:
                row = int((Y1 - v1 * span_y) / 4)
            else:
                row = int((Y1 - v0 * span_y) / 4) - len(entries) + 1
            if 0 <= u0 and u1 <= 1:  # inside the axes: stay off the frame and tick labels
                col = max(left, min(col, right + 1 - width))
            if 0 <= v0 and v1 <= 1:
                row = max(top, min(row, bottom - len(entries)))
            col = max(0, min(col, canvas.width - width))
            row = max(0, min(row, canvas.height - len(entries)))
        for k, (text, handle) in enumerate(entries):
            color = None
            for getter in ("get_color", "get_facecolor"):
                if hasattr(handle, getter):
                    c = getattr(handle, getter)()
                    color = _mpl_hex(c[0] if hasattr(c, "ndim") and c.ndim == 2 else c)
                    break
            # blank cells around the text, like matplotlib's legend background
            canvas.text(col, row + k, " " * width)
            canvas.text(col + 1, row + k, "━", color)
            canvas.text(col + 3, row + k, text)


def render_figure(fig, width=80, max_height=24):
    """Draw a matplotlib figure with braille lines and plain-text labels."""
    w_px, h_px = fig.bbox.width, fig.bbox.height
    width, height = fit(width, max_height, w_px, h_px)
    canvas = Canvas(width, height)
    try:
        fig.canvas.draw()
        renderer = fig.canvas.get_renderer()
    except Exception:  # noqa: BLE001 - texts are optional
        renderer = None
    if fig._suptitle is not None and fig._suptitle.get_text():
        canvas.text(max(0, (width - len(fig._suptitle.get_text())) // 2), 0, fig._suptitle.get_text())
    for ax in fig.axes:
        if ax.get_visible() and ax.axison:
            _draw_axes(canvas, ax, _ax_rect(ax, width, height), renderer)
    return {"segments": canvas.segments(), "width": width, "height": height}
