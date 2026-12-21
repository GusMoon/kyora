"""La cuadrícula del Control del móvil en la PC (ver kyora/control/protocol.py, `grid`): al mantener pulsada una ventana en el
móvil, esta capa cubre el área de trabajo de la PC con la misma cuadrícula y enseña, en tiempo real, las celdas que el dedo
tiene elegidas (donde se colocará la ventana al soltar). No recibe clics ni toma el foco.
"""
from PySide6.QtCore import QRectF, Qt
from PySide6.QtGui import QColor, QPainter, QPen
from PySide6.QtWidgets import QWidget

from kyora.ui import fonts
from kyora.ui.win import make_tool_window

SHADE = 120  # lo que oscurece lo de detrás (0 a 255)
FILL, EDGE = 64, 235


def cell_rect(area, cols, rows, c0, r0, c1, r1):
    """El rectángulo, dentro de `area` (QRectF), de las celdas de (c0, r0) a (c1, r1) en una cuadrícula de `cols` × `rows`."""
    a, b = sorted((c0, c1)), sorted((r0, r1))
    w, h = area.width() / cols, area.height() / rows
    return QRectF(area.left() + a[0] * w, area.top() + b[0] * h, (a[1] - a[0] + 1) * w, (b[1] - b[0] + 1) * h)


class GridOverlay(QWidget):
    def __init__(self, theme, screen_map, area):
        """`area()`: el área de trabajo de la PC en píxeles físicos (izquierda, arriba, derecha, abajo)."""
        super().__init__()
        make_tool_window(self, click_through=True)
        self.setWindowTitle("KyoraGrid")
        self.theme, self.map, self._area = theme, screen_map, area
        self.cols = self.rows = 0
        self.cells = None  # (c0, r0, c1, r1) bajo el dedo
        self.shown = False

    def on_step(self, step, data):
        """Lo que manda el móvil (`open`, `hover` o `close`); llega por una señal, en el hilo de Qt."""
        if step == "open":
            self.cols, self.rows, self.cells = int(data["cols"]), int(data["rows"]), None
            self.setGeometry(self.map.geometry)
            self.shown = True
            self.show()
            self.raise_()
        elif step == "hover" and self.shown:
            self.cells = (data["c0"], data["r0"], data["c1"], data["r1"])
        elif step == "close":
            self.shown, self.cells = False, None
            self.hide()
        self.update()

    def work_area(self):
        """El área de trabajo en coordenadas de esta ventana (lógicas)."""
        return self.map.rect_to_logical(*self._area())

    def paintEvent(self, _):
        if not self.shown or not (self.cols and self.rows):
            return
        t, area = self.theme, self.work_area()
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing, False)
        p.fillRect(area, QColor(0, 4, 12, SHADE))
        line = QColor(t.holo_line)
        p.setPen(QPen(QColor(line.red(), line.green(), line.blue(), 110), 1))
        for c in range(self.cols + 1):
            x = round(area.left() + area.width() * c / self.cols)
            p.drawLine(x, int(area.top()), x, int(area.bottom()))
        for r in range(self.rows + 1):
            y = round(area.top() + area.height() * r / self.rows)
            p.drawLine(int(area.left()), y, int(area.right()), y)
        if self.cells is not None:
            pick = cell_rect(area, self.cols, self.rows, *self.cells)
            gold = QColor(t.gold)
            p.fillRect(pick, QColor(gold.red(), gold.green(), gold.blue(), FILL))
            p.setPen(QPen(QColor(gold.red(), gold.green(), gold.blue(), EDGE), 2))
            p.drawRect(pick.adjusted(1, 1, -1, -1))
            p.setFont(fonts.label(t, bold=True))
            p.setPen(QColor(t.ink))
            p.drawText(pick, Qt.AlignCenter, "AQUÍ")
        p.end()
