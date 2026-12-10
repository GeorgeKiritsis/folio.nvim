"""Loaded inside the Jupyter kernel: adds a braille rendering of matplotlib figures.

Figures shown with the inline backend then carry a "text/x-folio-braille" output next to
image/png. Jupyter ignores the unknown mimetype, so notebooks stay compatible.
"""

import json

import folio_braille

MIME = "text/x-folio-braille"


def install(width=80, max_height=24):
    from IPython import get_ipython
    from IPython.core.formatters import BaseFormatter
    from traitlets import ObjectName, Unicode

    ip = get_ipython()
    if ip is None or MIME in ip.display_formatter.formatters:
        return

    class BrailleFormatter(BaseFormatter):
        format_type = Unicode(MIME)
        print_method = ObjectName("_repr_folio_braille_")

    def render(fig):
        if not folio_braille.supports(fig):
            return None  # no vector version: the editor rasterizes the PNG instead
        return json.dumps(folio_braille.render_figure(fig, width, max_height))

    try:
        from matplotlib.figure import Figure
    except ImportError:
        return

    # A repr method instead of fmt.for_type(): importing pyplot runs IPython's
    # select_figure_formats(), which pops Figure from every formatter's registry.
    Figure._repr_folio_braille_ = render
    ip.display_formatter.formatters[MIME] = BrailleFormatter(parent=ip.display_formatter)
