"""Arrastrar una ventana en espera desde el escritorio de Kyora hasta un hueco del mosaico: mientras dura, una tarjeta
con su captura (o su icono) sigue al cursor; al soltar, la ventana va a ese sitio. Soltarla donde se cogió lo cancela.
"""
import ctypes

from PySide6.QtCore import QObject, QPoint, QRectF, Qt, QTimer, Signal
from PySide6.QtGui import QColor, QCursor, QPainter, QPainterPath, QPen
from PySide6.QtWidgets import QWidget

from kyora.ui.icons import app_icon
from kyora.ui.transition import shot_pixmap
from kyora.ui.win import make_tool_window

CANCEL_ZONE = 60  # soltar tan cerca de donde se cogió cancela el arrastre
GHOST_W, GHOST_H = 190, 119
FRAME_MS = 16
VK_LBUTTON = 0x01


def button_down():
    """True si el botón izquierdo está pulsado."""
    try:
        return bool(ctypes.windll.user32.GetAsyncKeyState(VK_LBUTTON) & 0x8000)
    except (AttributeError, OSError):  # fuera de Windows (las pruebas)
        return False


class DragGhost(QWidget):
    """La tarjeta que sigue al cursor mientras se arrastra una ventana (captura, o su icono)."""

    def __init__(self, theme):
        super().__init__()
        make_tool_window(self, click_through=True)
        self.setWindowTitle("KyoraDrag")
        self.theme = theme
        self.item, self.shot = None, None
        self.resize(GHOST_W, GHOST_H)

    def show_for(self, item, shot):
        self.item, self.shot = item, shot
        self.show()
        self.raise_()

    def paintEvent(self, _):
        t = self.theme
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        p.setRenderHint(QPainter.SmoothPixmapTransform)
        rect = QRectF(self.rect()).adjusted(3, 3, -3, -3)
        shape = QPainterPath()
        shape.addRoundedRect(rect, t.focus_radius, t.focus_radius)
        p.setClipPath(shape)
        p.fillRect(rect, QColor(t.plate_top))
        if self.shot is not None:
            p.drawPixmap(rect, self.shot, QRectF(self.shot.rect()))
        elif self.item is not None:
            icon = app_icon(self.item.get("exe", ""), self.item["hwnd"], 48, self.devicePixelRatioF())
            p.drawPixmap(round(rect.center().x() - 24), round(rect.center().y() - 24), icon)
        p.setClipping(False)
        p.setPen(QPen(QColor(t.gold), 1.5))
        p.setBrush(Qt.NoBrush)
        p.drawRoundedRect(rect, t.focus_radius, t.focus_radius)


class WindowDrag(QObject):
    dropped = Signal()  # terminó el arrastre (se soltara donde se soltara)

    def __init__(self, theme, screen_map, invoke, thumb, parent=None):
        super().__init__(parent)
        self.map, self._invoke, self._thumb = screen_map, invoke, thumb
        self.ghost = DragGhost(theme)
        self.item = None
        self._from = QPoint()
        self._timer = QTimer(self)
        self._timer.setInterval(FRAME_MS)
        self._timer.timeout.connect(self._step)

    def start(self, item, at=None):
        self.item = item
        self._from = QCursor.pos() if at is None else at
        self.ghost.show_for(item, shot_pixmap(self._thumb(item["hwnd"])))
        self._timer.start()
        self._step()

    def _step(self):
        pos = QCursor.pos()
        self.ghost.move(pos - QPoint(GHOST_W // 2, GHOST_H // 2))
        if not button_down():
            self.drop(pos)

    def drop(self, pos):
        self._timer.stop()
        self.ghost.hide()
        item, self.item = self.item, None
        if item is None:
            return
        if (pos - self._from).manhattanLength() > CANCEL_ZONE:
            g = self.map.geometry
            self._invoke("wm.bring_to", hwnd=item["hwnd"], x=self.map.to_physical(pos.x() - g.x()),
                         y=self.map.to_physical(pos.y() - g.y()))
        self.dropped.emit()

    def retheme(self, theme):
        self.ghost.theme = theme
