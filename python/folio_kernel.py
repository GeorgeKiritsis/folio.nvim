"""Loaded inside the Jupyter kernel: extra outputs that folio knows how to draw.

- "text/x-folio-braille": matplotlib figures drawn in braille, next to image/png
- "text/x-folio-table": pandas DataFrames / Series as a compact table, next to text/html

Jupyter ignores unknown mimetypes, so notebooks stay compatible.
"""

import json

import folio_braille
import folio_table

PLOT_MIME = "text/x-folio-braille"
TABLE_MIME = "text/x-folio-table"


def _formatter(mime, method):
    from IPython.core.formatters import BaseFormatter
    from traitlets import ObjectName, Unicode

    class Formatter(BaseFormatter):
        format_type = Unicode(mime)
        print_method = ObjectName(method)

    return Formatter


def install(plot=None, table=None):
    """plot: {"width", "max_height"} or None; table: {"max_rows", "max_cols"} or None."""
    from IPython import get_ipython

    ip = get_ipython()
    if ip is None:
        return
    formatters = ip.display_formatter.formatters

    if plot and PLOT_MIME not in formatters:
        try:
            from matplotlib.figure import Figure
        except ImportError:
            Figure = None
        if Figure is not None:
            def render(fig):
                if not folio_braille.supports(fig):
                    return None  # no vector version: the editor rasterizes the PNG instead
                return json.dumps(folio_braille.render_figure(fig, plot["width"], plot["max_height"]))

            # A repr method instead of fmt.for_type(): importing pyplot runs IPython's
            # select_figure_formats(), which pops Figure from every formatter's registry.
            Figure._repr_folio_braille_ = render
            formatters[PLOT_MIME] = _formatter(PLOT_MIME, "_repr_folio_braille_")(parent=ip.display_formatter)

    if table and TABLE_MIME not in formatters:
        fmt = _formatter(TABLE_MIME, "_repr_folio_table_")(parent=ip.display_formatter)

        def render_table(obj):
            return json.dumps(folio_table.table(obj, table["max_rows"], table["max_cols"]))

        # by name, so pandas is only imported if the notebook uses it; pandas 3 reports
        # __module__ = "pandas", older versions the defining module
        for module in ("pandas", "pandas.core.frame", "pandas.core.series"):
            fmt.for_type_by_name(module, "DataFrame", render_table)
            fmt.for_type_by_name(module, "Series", render_table)
        formatters[TABLE_MIME] = fmt
