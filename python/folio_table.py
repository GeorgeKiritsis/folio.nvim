"""pandas DataFrame/Series -> a small JSON table for the editor to draw.

Large frames are cut here (first/last rows, first/last columns) so a million-row
frame never travels in full; the editor fits what's left to the window width.
"""

import math

ELLIPSIS = None  # marks a skipped run of rows / columns


def _pick(n, limit):
    """Indices to show out of n: all, or the first and last halves around an ELLIPSIS."""
    if n <= limit:
        return list(range(n))
    head = (limit + 1) // 2
    tail = limit - head
    return list(range(head)) + [ELLIPSIS] + list(range(n - tail, n))


def _float_format(values):
    """Same number of decimals for the whole column, like pandas (at most 6)."""
    decimals = 0
    for v in values:
        if isinstance(v, float) and math.isfinite(v):
            text = f"{v:.6f}".rstrip("0")
            decimals = max(decimals, len(text.split(".")[1]) if "." in text else 0)
    decimals = max(decimals, 1)
    return lambda v: "NaN" if v != v else f"{v:.{decimals}f}"


def _formatter(series, rows):
    from pandas.api.types import is_float_dtype

    if is_float_dtype(series.dtype):
        return _float_format([series.iat[i] for i in rows if i is not ELLIPSIS])
    return lambda v: "NaN" if v is None or (isinstance(v, float) and v != v) else str(v)


def table(obj, max_rows=20, max_cols=30, shape=None):
    """`shape` overrides the reported size (for frames cut before they got here)."""
    import pandas as pd
    from pandas.api.types import is_bool_dtype, is_numeric_dtype

    if isinstance(obj, pd.Series):
        obj = obj.to_frame(obj.name if obj.name is not None else "")
    n_rows, n_cols = obj.shape
    rows = _pick(n_rows, max_rows)
    if getattr(obj, "attrs", {}).get("folio_cut"):  # already head + tail: mark the gap
        head = (n_rows + 1) // 2
        rows = list(range(head)) + [ELLIPSIS] + list(range(head, n_rows))
    cols = _pick(n_cols, max_cols)

    columns, cells_by_col = [], []
    for j in cols:
        if j is ELLIPSIS:
            columns.append(None)
            cells_by_col.append(["…"] * len(rows))
            continue
        series = obj.iloc[:, j]
        fmt = _formatter(series, rows)
        name = obj.columns[j]
        columns.append({
            "name": " / ".join(map(str, name)) if isinstance(name, tuple) else str(name),
            "numeric": bool(is_numeric_dtype(series.dtype) and not is_bool_dtype(series.dtype)),
        })
        cells_by_col.append([fmt(series.iat[i]) if i is not ELLIPSIS else "┆" for i in rows])

    index = [str(obj.index[i]) if i is not ELLIPSIS else "┆" for i in rows]
    out_rows = [
        {"index": index[k], "cells": [col[k] for col in cells_by_col], "skip": rows[k] is ELLIPSIS}
        for k in range(len(rows))
    ]
    index_name = obj.index.name if obj.index.name is not None else ""
    return {
        "columns": columns,
        "index_name": str(index_name),
        "rows": out_rows,
        "shape": shape or [n_rows, n_cols],
    }
