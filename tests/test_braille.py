"""Braille plotting tests.

    .venv/bin/python tests/test_braille.py
"""

import base64
import io
import math
import os
import struct
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "python"))

import folio_braille  # noqa: E402
from folio_braille import Canvas  # noqa: E402


def f32(x):
    """Round to float32, like the C reference does after each f32 operation."""
    return struct.unpack("f", struct.pack("f", x))[0]


def c_sine():
    """main() from tests/fixtures/sine.c, ported with float32 arithmetic."""
    N, PI = 16, 3.14159265358979323
    canvas = Canvas(60, 20)
    xs = [f32(2.0 * PI * i / (N - 1)) for i in range(N)]
    ys = [f32(math.sin(x)) for x in xs]
    xscale = f32(f32(canvas.width * 2) / (2.0 * PI))
    yscale = f32(-(canvas.height * 2))
    x0 = int(f32(xs[0] * xscale))
    y0 = int(f32(f32(ys[0] - 1.0) * yscale))
    for i in range(1, N):
        x1 = int(f32(xs[i] * xscale))
        y1 = int(f32(f32(ys[i] - 1.0) * yscale))
        canvas.line(x0, y0, x1, y1)
        x0, y0 = x1, y1
    return "\n".join(canvas.rows()) + "\n"


def png_of(fig):
    buf = io.BytesIO()
    fig.savefig(buf, format="png")
    return base64.b64encode(buf.getvalue()).decode()


def test_matches_c_reference():
    with open(os.path.join(ROOT, "tests", "fixtures", "sine.txt"), encoding="utf-8") as f:
        expected = f.read()
    assert c_sine() == expected, "port differs from the C output"


def test_blank_image():
    from PIL import Image

    buf = io.BytesIO()
    Image.new("RGB", (200, 100), "white").save(buf, format="PNG")
    out = folio_braille.from_png(base64.b64encode(buf.getvalue()).decode(), 40, 20)
    text = "".join(seg[0] for row in out["segments"] for seg in row)
    assert set(text) == {"⠀"}, set(text)


def test_raster_plot():
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    fig, ax = plt.subplots(figsize=(6.4, 4.8))
    xs = [i / 50 * 2 * math.pi for i in range(51)]
    ax.plot(xs, [math.sin(x) for x in xs])
    out = folio_braille.from_png(png_of(fig), 80, 24)
    plt.close(fig)

    assert out["width"] <= 80 and out["height"] <= 24, out
    assert len(out["segments"]) == out["height"]
    for row in out["segments"]:
        assert sum(len(t) for t, _ in row) == out["width"]
    dots = sum(1 for row in out["segments"] for t, _ in row for ch in t if ch != "⠀")
    assert dots > 100, dots
    colors = {c for row in out["segments"] for _, c in row if c}
    assert any(c.startswith("#") for c in colors), "the blue line should keep its color"


def test_vector_figure():
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    fig, ax = plt.subplots()
    xs = [i / 50 * 2 * math.pi for i in range(51)]
    ax.plot(xs, [math.sin(x) for x in xs], label="sin")
    ax.set_title("waves")
    ax.legend()
    out = folio_braille.render_figure(fig, 60, 20)
    plt.close(fig)

    rows = ["".join(t for t, _ in row) for row in out["segments"]]
    text = "\n".join(rows)
    assert all(len(r) == out["width"] for r in rows)
    assert "waves" in rows[0], rows[0]
    assert "sin" in text and "1.00" in text and "6" in rows[-1], text
    colors = {c for row in out["segments"] for _, c in row if c}
    assert colors, "the line should keep its matplotlib color"


def test_vector_survives_odd_data():
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    fig, ax = plt.subplots()
    ax.plot([0, 1, float("nan"), 3], [0, 1e300, 2, float("inf")])
    ax.set_ylim(-1, 3)
    ax.set_yscale("symlog")
    folio_braille.render_figure(fig, 40, 10)  # must not raise or hang
    plt.close(fig)


def test_vector_extras():
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    fig, ax = plt.subplots()
    ax.errorbar(range(5), range(5), yerr=0.5)
    ax.axhline(2, color="red")
    ax.annotate("peak", (3, 3))
    assert folio_braille.supports(fig)
    text = "\n".join("".join(t for t, _ in row) for row in folio_braille.render_figure(fig, 60, 16)["segments"])
    plt.close(fig)
    assert "peak" in text, text


def test_unsupported_figures_fall_back_to_raster():
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    cases = {
        "imshow": lambda ax: ax.imshow([[0, 1], [1, 0]]),
        "pie": lambda ax: ax.pie([1, 2]),
        "fill_between": lambda ax: ax.fill_between([0, 1], [0, 1]),
        "contour": lambda ax: ax.contour([[0, 1], [1, 2]]),
    }
    for name, draw in cases.items():
        fig, ax = plt.subplots()
        draw(ax)
        assert not folio_braille.supports(fig), name
        plt.close(fig)
    fig = plt.figure()
    fig.add_subplot(projection="3d")
    assert not folio_braille.supports(fig), "3d"
    plt.close(fig)


def test_table_small():
    import pandas as pd
    import folio_table

    t = folio_table.table(pd.DataFrame({"name": ["a", "b"], "score": [1.5, 2.25], "n": [1, 2]}))
    assert t["shape"] == [2, 3]
    assert [c["name"] for c in t["columns"]] == ["name", "score", "n"]
    assert [c["numeric"] for c in t["columns"]] == [False, True, True]
    assert t["rows"][0]["cells"] == ["a", "1.50", "1"], t["rows"][0]  # same decimals per column


def test_table_cut_both_ways():
    import numpy as np
    import pandas as pd
    import folio_table

    t = folio_table.table(pd.DataFrame(np.zeros((1000, 50))), max_rows=10, max_cols=6)
    assert t["shape"] == [1000, 50]
    assert len(t["rows"]) == 11 and t["rows"][5]["skip"] and t["rows"][5]["index"] == "┆"
    assert t["rows"][-1]["index"] == "999"
    assert len(t["columns"]) == 7 and t["columns"][3] is None
    assert t["rows"][5]["cells"][3] == "…"


def test_table_series():
    import pandas as pd
    import folio_table

    t = folio_table.table(pd.Series([1, 2], index=["x", "y"], name="v"))
    assert [c["name"] for c in t["columns"]] == ["v"] and t["rows"][1]["index"] == "y"


def test_log_scale_labels_are_plain_text():
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    fig, ax = plt.subplots()
    ax.plot([1, 10, 100, 1000])
    ax.set_yscale("log")
    ax.set_title(r"$\alpha$ decay")
    text = "\n".join("".join(t for t, _ in row) for row in folio_braille.render_figure(fig, 60, 16)["segments"])
    plt.close(fig)
    assert "$" not in text and "mathdefault" not in text, text
    assert "10³" in text and "α decay" in text, text


def test_boxplot_tick_labels_that_are_not_strings():
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    import numpy as np

    # boxplot labels its x ticks with numpy ints, not str
    fig, ax = plt.subplots()
    ax.boxplot(np.linspace(0, 230, 100))
    text = "\n".join("".join(t for t, _ in row) for row in folio_braille.render_figure(fig, 60, 16)["segments"])
    plt.close(fig)
    assert "1" in text, text


def test_legend_goes_where_matplotlib_put_it():
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    for loc, want_top, want_left in [("upper right", True, False), ("upper left", True, True),
                                     ("lower left", False, True), ("lower right", False, False)]:
        fig, ax = plt.subplots()
        ax.plot([0, 1], [0, 1], label="ramp")
        ax.legend(loc=loc)
        out = folio_braille.render_figure(fig, 60, 16)
        plt.close(fig)
        rows = ["".join(t for t, _ in row) for row in out["segments"]]
        y = next(i for i, r in enumerate(rows) if "ramp" in r)
        x = rows[y].index("ramp")
        assert (y < len(rows) // 2) == want_top and (x < out["width"] // 2) == want_left, (loc, "\n".join(rows))


def test_grid():
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    def dots(**grid):
        fig, ax = plt.subplots()
        ax.plot([0, 1], [0, 0])
        if grid:
            ax.grid(**grid)
        out = folio_braille.render_figure(fig, 60, 16)
        plt.close(fig)
        rows = ["".join(t for t, _ in row) for row in out["segments"]]
        return sum(bin(ord(ch) - 0x2800).count("1") for r in rows for ch in r if 0x2800 <= ord(ch) <= 0x28FF)

    off, both, y_only = dots(), dots(visible=True), dots(axis="y")
    assert off < y_only < both, (off, y_only, both)


def test_axis_labels():
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    for title in ("", "training", "a title long enough to meet the y label"):
        fig, ax = plt.subplots()
        ax.plot([0, 1], [1, 0])
        ax.set_title(title)
        ax.set_xlabel("epoch")
        ax.set_ylabel(r"$\sigma$ loss")
        out = folio_braille.render_figure(fig, 80, 16)
        plt.close(fig)
        rows = ["".join(t for t, _ in row) for row in out["segments"]]
        text = "\n".join(rows)
        assert "σ loss" in text and "epoch" in text and title[:20] in text, text
        y = next(i for i, r in enumerate(rows) if "σ loss" in r)
        assert y < next(i for i, r in enumerate(rows) if "⢸" in r), text  # above the y axis


def test_rotated_x_tick_labels():
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    def rows(names, rotation):
        fig, ax = plt.subplots()
        ax.bar(names, range(1, len(names) + 1))
        ax.tick_params(axis="x", labelrotation=rotation)
        out = folio_braille.render_figure(fig, 60, 20)
        plt.close(fig)
        return ["".join(t for t, _ in row) for row in out["segments"]]

    names = ["cat", "dog", "bird", "fish", "frog", "mouse", "horse"]
    for rotation in (45, 90, -45):
        r = rows(names, rotation)
        below = r[next(i for i, row in enumerate(r) if "⣀" in row) + 1:]
        columns = ["".join(row[c] for row in below if c < len(row)) for c in range(len(r[0]))]
        diagonals = ["".join(row[c + k] for k, row in enumerate(below) if 0 <= c + k < len(row))
                     for c in range(-len(below), len(r[0]))]
        diagonals += ["".join(row[c - k] for k, row in enumerate(below) if 0 <= c - k < len(row))
                      for c in range(len(r[0]) + len(below))]
        found = columns + diagonals + [d[::-1] for d in diagonals]
        for name in names:  # every label, whole, one letter per row
            assert any(name in f.replace("⠀", "") for f in found), (rotation, name, "\n".join(r))

    # too long to stand up: across, whole, some left out
    r = rows(["2026-01-0%d" % i for i in range(1, 8)], 45)
    assert "2026-01-01" in "\n".join(r) and "…" not in "\n".join(r), "\n".join(r)


def test_height_is_capped():
    from PIL import Image

    buf = io.BytesIO()
    Image.new("RGB", (100, 1000), "black").save(buf, format="PNG")
    out = folio_braille.from_png(base64.b64encode(buf.getvalue()).decode(), 80, 10)
    assert out["height"] == 10 and out["width"] < 80, out


if __name__ == "__main__":
    failed = 0
    for name, fn in sorted(globals().items()):
        if name.startswith("test_") and callable(fn):
            try:
                fn()
                print("ok   " + name)
            except Exception as e:  # noqa: BLE001
                failed += 1
                print(f"FAIL {name}: {e!r}")
    print("ALL PASSED" if not failed else f"{failed} FAILED")
    sys.exit(1 if failed else 0)
