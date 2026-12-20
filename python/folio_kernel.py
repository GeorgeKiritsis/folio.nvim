"""Loaded inside the Jupyter kernel: extra outputs folio can draw, and helpers it calls.

Extra outputs (Jupyter ignores unknown mimetypes, so notebooks stay compatible):
- "text/x-folio-braille": matplotlib figures drawn in braille, next to image/png
- "text/x-folio-table": pandas / polars frames as a compact table, next to text/html
- "text/x-folio-array": a summary of big numpy arrays / torch tensors

Helpers, called by the editor through user_expressions (never shown in history):
- _vars(): the variables in the namespace, for the variable explorer
- _page(expr, start, n, ...): a page of rows of a frame/array, for the data viewer
"""

import json
import reprlib
import sys
import types

import folio_braille
import folio_table

PLOT_MIME = "text/x-folio-braille"
TABLE_MIME = "text/x-folio-table"
ARRAY_MIME = "text/x-folio-array"

# arrays with at most this many elements keep their usual repr
ARRAY_SUMMARY_MIN = 100


def _formatter(mime, method):
    from IPython.core.formatters import BaseFormatter
    from traitlets import ObjectName, Unicode

    class Formatter(BaseFormatter):
        format_type = Unicode(mime)
        print_method = ObjectName(method)

    return Formatter


def install(plot=None, table=None, array=True, scribe=False):
    """plot: {"width", "max_height"} or None; table: {"max_rows", "max_cols"} or None;
    scribe: the notebook is in a Scribe project, so nbval / nbmath / nbtable exist."""
    from IPython import get_ipython

    ip = get_ipython()
    if ip is None:
        return
    formatters = ip.display_formatter.formatters

    if scribe:
        for helper in (nbval, nbmath, nbtable):
            ip.user_ns.setdefault(helper.__name__, helper)

    if plot and PLOT_MIME not in formatters:
        try:
            from matplotlib.figure import Figure
        except ImportError:
            Figure = None
        if Figure is not None:
            def render(fig):
                if not folio_braille.supports(fig):
                    return None  # no vector version: the editor rasterizes the PNG instead
                try:
                    return json.dumps(folio_braille.render_figure(fig, plot["width"], plot["max_height"]))
                except Exception:  # noqa: BLE001
                    return None  # a figure braille can't draw still shows, as the rasterized PNG

            # A repr method instead of fmt.for_type(): importing pyplot runs IPython's
            # select_figure_formats(), which pops Figure from every formatter's registry.
            Figure._repr_folio_braille_ = render
            formatters[PLOT_MIME] = _formatter(PLOT_MIME, "_repr_folio_braille_")(parent=ip.display_formatter)

    if table and TABLE_MIME not in formatters:
        fmt = _formatter(TABLE_MIME, "_repr_folio_table_")(parent=ip.display_formatter)

        def render_table(obj):
            return json.dumps(folio_table.table(_as_pandas(obj, table["max_rows"]), table["max_rows"],
                                                table["max_cols"], shape=_shape(obj)))

        # by name, so pandas/polars are only imported if the notebook uses them; pandas 3
        # reports __module__ = "pandas", older versions the defining module
        for module in ("pandas", "pandas.core.frame", "pandas.core.series"):
            fmt.for_type_by_name(module, "DataFrame", render_table)
            fmt.for_type_by_name(module, "Series", render_table)
        for module in ("polars", "polars.dataframe.frame", "polars.series.series"):
            fmt.for_type_by_name(module, "DataFrame", render_table)
            fmt.for_type_by_name(module, "Series", render_table)
        formatters[TABLE_MIME] = fmt

    if array and ARRAY_MIME not in formatters:
        fmt = _formatter(ARRAY_MIME, "_repr_folio_array_")(parent=ip.display_formatter)
        fmt.for_type_by_name("numpy", "ndarray", _array_summary)
        fmt.for_type_by_name("torch", "Tensor", _array_summary)
        formatters[ARRAY_MIME] = fmt

    _patch_tqdm()


# -- Scribe -----------------------------------------------------------------------
# As in Scribe's own kernel: here they only show the value; running the notebook with Scribe
# (on :w) is what writes it to the paper.

def nbval(name, value, raw=False, unit=None, err=None, sig=None):
    shown = str(value) if err is None else "%s +- %s" % (value, err)
    print("%s = %s%s" % (name, shown, " " + unit if unit else ""))
    return value


def nbmath(name, expr):
    print("%s = %s" % (name, expr))
    return expr


def nbtable(name, rows, header=None):
    print("%s:" % name)
    print(rows)


# -- tqdm -------------------------------------------------------------------------

def _patch_tqdm():
    """tqdm.auto draws ipywidgets in Jupyter, which folio can't show; use the text bar."""
    try:
        import tqdm.auto
        import tqdm.autonotebook
        import tqdm.std
    except ImportError:
        return
    for mod in (tqdm.auto, tqdm.autonotebook):
        mod.tqdm = tqdm.std.tqdm
        mod.trange = tqdm.std.trange


# -- frames -------------------------------------------------------------------------

def _is_polars(obj):
    return type(obj).__module__.split(".")[0] == "polars"


def _shape(obj):
    shape = getattr(obj, "shape", None)
    if shape is None:
        return None
    return [shape[0], shape[1] if len(shape) > 1 else 1]


def _as_pandas(obj, max_rows=None):
    """pandas object for display. Polars frames are cut to max_rows first (head + tail)."""
    import pandas as pd

    if _is_polars(obj):
        if max_rows is not None and len(obj) > max_rows:
            head = (max_rows + 1) // 2
            obj_head, obj_tail = obj.head(head), obj.tail(max_rows - head)
            frame = pd.concat([_polars_to_pandas(obj_head),
                               _polars_to_pandas(obj_tail, start=len(obj) - (max_rows - head))])
            frame.attrs["folio_cut"] = True
            return frame
        return _polars_to_pandas(obj)
    return obj


def _polars_to_pandas(obj, start=0):
    import pandas as pd

    if hasattr(obj, "to_frame") and not hasattr(obj, "columns"):  # polars Series
        obj = obj.to_frame()
    frame = pd.DataFrame(obj.to_dict(as_series=False))  # no pyarrow needed
    frame.index = range(start, start + len(frame))
    return frame


def _view(expr, sort=None, ascending=True, query=None):
    """The frame the data viewer shows for `expr`, filtered and sorted."""
    import pandas as pd
    from IPython import get_ipython

    obj = eval(expr, get_ipython().user_ns)  # noqa: S307 - the user's own expression
    if _is_polars(obj):
        obj = _polars_to_pandas(obj)
    elif type(obj).__module__.split(".")[0] in ("numpy", "torch"):
        obj = _array_frame(obj)
    if isinstance(obj, pd.Series):
        obj = obj.to_frame()
    if not isinstance(obj, pd.DataFrame):
        raise TypeError(f"can't show {type(obj).__name__} as a table")
    if query:
        obj = obj.query(query)
    if sort is not None:
        obj = obj.sort_index(ascending=ascending) if sort == "" else obj.sort_values(sort, ascending=ascending)
    return obj


def _array_frame(arr):
    import numpy as np
    import pandas as pd

    if type(arr).__module__.split(".")[0] == "torch":
        arr = arr.detach().cpu().numpy()
    arr = np.asarray(arr)
    if arr.ndim == 0:
        arr = arr.reshape(1)
    if arr.ndim > 2:
        arr = arr.reshape(arr.shape[0], -1)
    return pd.DataFrame(arr)


def _page(expr, start=0, n=200, sort=None, ascending=True, query=None):
    """One page of rows for the data viewer, as JSON (same shape as folio_table.table)."""
    frame = _view(expr, sort, ascending, query)
    page = frame.iloc[start:start + n]
    out = folio_table.table(page, max_rows=len(page) + 1, max_cols=10 ** 6)
    out["shape"] = [len(frame), frame.shape[1]]
    out["start"] = start
    return json.dumps(out)


# -- variables ------------------------------------------------------------------------

_SKIP_TYPES = (types.ModuleType, types.FunctionType, types.BuiltinFunctionType, types.MethodType, type)
_short = reprlib.Repr()
_short.maxstring = 60
_short.maxother = 60


def _size(v):
    try:
        if hasattr(v, "memory_usage") and hasattr(v, "columns"):  # pandas DataFrame
            return int(v.memory_usage(deep=False).sum())
        if hasattr(v, "estimated_size"):  # polars
            return int(v.estimated_size())
        if hasattr(v, "nbytes"):
            return int(v.nbytes)
        if hasattr(v, "element_size") and hasattr(v, "nelement"):  # torch
            return int(v.element_size() * v.nelement())
        return sys.getsizeof(v)
    except Exception:  # noqa: BLE001
        return None


def _describe(name, v):
    kind = type(v).__name__
    module = type(v).__module__.split(".")[0]
    shape = getattr(v, "shape", None)
    if shape is not None:
        try:
            shape = " × ".join(str(int(s)) for s in tuple(shape))
        except Exception:  # noqa: BLE001
            shape = str(shape)
    elif hasattr(v, "__len__") and not isinstance(v, str):
        try:
            shape = f"len {len(v)}"
        except Exception:  # noqa: BLE001
            shape = None
    dtype = getattr(v, "dtype", None)
    if hasattr(v, "dtypes") and hasattr(v, "columns"):
        dtypes = {str(d) for d in list(v.dtypes)}
        dtype = dtypes.pop() if len(dtypes) == 1 else "mixed"
    if module == "torch" and hasattr(v, "device"):
        dtype = f"{str(dtype).replace('torch.', '')} {v.device}"
    if hasattr(v, "columns") and shape is not None:
        value = ", ".join(map(str, list(v.columns)[:8])) + (", …" if len(v.columns) > 8 else "")
    else:
        try:
            value = _short.repr(v).replace("\n", " ")
        except Exception:  # noqa: BLE001
            value = f"<{kind}>"
    viewable = (module in ("pandas", "polars") and kind in ("DataFrame", "Series")) or (
        module in ("numpy", "torch") and getattr(v, "ndim", 0) >= 1)
    return {
        "name": name,
        "type": kind,
        "shape": shape or "",
        "dtype": str(dtype) if dtype is not None else "",
        "size": _size(v),
        "value": value,
        "viewable": viewable,
    }


def _vars():
    from IPython import get_ipython

    ip = get_ipython()
    hidden = ip.user_ns_hidden
    out = []
    for name, v in list(ip.user_ns.items()):
        if name.startswith("_") or name in hidden or name in ("In", "Out", "exit", "quit"):
            continue
        if isinstance(v, _SKIP_TYPES):
            continue
        out.append(_describe(name, v))
    out.sort(key=lambda d: d["name"].lower())
    return json.dumps(out)


# -- arrays -------------------------------------------------------------------------------

def _array_summary(arr):
    """Shape, dtype, device and stats of a big array; None keeps the usual repr for small ones."""
    module = type(arr).__module__.split(".")[0]
    size = arr.nelement() if module == "torch" else arr.size
    if size <= ARRAY_SUMMARY_MIN:
        return None
    out = {
        "kind": "Tensor" if module == "torch" else "ndarray",
        "dtype": str(arr.dtype).replace("torch.", ""),
        "shape": list(arr.shape),
    }
    if module == "torch":
        out["device"] = str(arr.device)
        out["requires_grad"] = bool(arr.requires_grad)
    try:
        if size <= 50_000_000:
            data = arr.detach().float() if module == "torch" else arr
            if module == "torch" or arr.dtype.kind in "biuf":
                stats = (data.min(), data.max(), data.mean())
                out["stats"] = {k: float(v) for k, v in zip(("min", "max", "mean"), stats)}
    except Exception:  # noqa: BLE001 - stats are a bonus
        pass
    if module == "torch":
        preview = repr(arr)
    else:
        import numpy as np

        preview = np.array2string(arr, threshold=60, edgeitems=3, max_line_width=78)
    out["preview"] = preview.split("\n")[:12]
    return json.dumps(out)
