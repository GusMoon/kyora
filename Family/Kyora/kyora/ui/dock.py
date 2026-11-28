"""La base de las páginas que se enseñan en una ventana emergente (ver popcard.py)."""
from PySide6.QtCore import Signal
from PySide6.QtWidgets import QWidget


class DockPage(QWidget):
    """Una página. `size` = (ancho, alto) en px lógicos, con 8 px de margen alrededor."""

    size = (320, 300)
    close_requested = Signal()
    fitted = Signal()  # su contenido cambió de alto (ver `wanted_height`)

    def activate(self):
        """Justo antes de mostrarse: refrescar lo que haga falta."""

    def focus_first(self):
        self.setFocus()

    def wanted_height(self):
        """El alto que pide su contenido ahora, o None si es siempre el de `size`."""
        return
