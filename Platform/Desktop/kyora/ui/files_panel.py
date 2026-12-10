"""El panel de carpetas del escritorio (ver Docs/DISEÑO.md, «El escritorio»): sale al tocar la PC, entra por la
izquierda (donde está el árbol, que se apaga mientras tanto) y es una capa del propio fondo, como el Server.

Dentro va el mismo árbol que el `/` del buscador (search_tree.py): tus carpetas de siempre y las unidades. ↑/↓ se
mueven, → (o Enter en una carpeta) despliega, ← pliega, Enter en un archivo lo abre y Ctrl+Enter abre la carpeta en el
Explorador. Esc o la ✕ lo cierran. Abajo, la ruta de lo elegido y cuántas cosas hay a la vista.
"""
from PySide6.QtCore import QEvent, QRectF, Qt, Signal
from PySide6.QtGui import QColor, QFontMetrics, QPainter
from PySide6.QtWidgets import QWidget

from kyora.ui import desk_models, fonts, glyphs, hud
from kyora.ui.search_tree import TreeList
from kyora.ui.trace import LayerTrace

SLIDE = 48  # lo que se desliza al entrar
FOOT = 34  # la línea de la ruta, abajo
CLOSE_SIDE = 26
TITLE, SUBTITLE, CODE = "Archivos", "Tus carpetas y unidades", "DIR-01"


class FilesPanel(QWidget):
    shown_changed = Signal(bool)
    back = Signal()  # su ✕ o Esc: que lo cierre quien lo abrió

    def __init__(self, theme, parent, roots, children, launch):
        """`roots()`: {roots, expanded} (la acción `files.roots`); `children(ruta)`: las filas de una carpeta;
        `launch(fila, ctrl)`: abre un archivo (o, con Ctrl, la carpeta en el Explorador)."""
        super().__init__(parent)
        self.setMouseTracking(True)
        self.theme, self._roots, self._launch = theme, roots, launch
        self.shown = False
        self._hover_close = False
        self.trace = LayerTrace(self, on_drawn=self._drawn)
        self.tree = TreeList(theme, children, self._open)
        self.tree.setParent(self)
        self.tree.installEventFilter(self)  # lo elegido con el ratón cambia la ruta de abajo
        self.tree.hide()
        self.hide()

    def eventFilter(self, watched, event):
        if watched is self.tree and event.type() in (QEvent.MouseMove, QEvent.MouseButtonRelease, QEvent.Wheel):
            self.update()
        return False

    # ---------- sitio ----------

    def panel_rect(self):
        """El panel, en la columna de la izquierda (bajo la hora), ya quieto."""
        return QRectF(desk_models.desk_layout(self.width(), self.height(), self.theme).left)

    def _moved(self):
        return self.panel_rect().translated(self.trace.offset(SLIDE), 0)

    def tree_rect(self):
        rect = self._moved()
        return rect.adjusted(10, self.theme.card_head + 6, -10, -FOOT - 4)

    def close_rect(self):
        rect = self._moved()
        return QRectF(rect.right() - CLOSE_SIDE - 12, rect.top() + 9, CLOSE_SIDE, CLOSE_SIDE)

    def resizeEvent(self, event):
        self.tree.setGeometry(self.tree_rect().toAlignedRect())
        super().resizeEvent(event)

    # ---------- abrir y cerrar ----------

    def open(self):
        result = self._roots() or {}
        self.tree.set_roots(result.get("roots") or [], expanded=result.get("expanded") or ())
        self.shown = True
        self.show()
        self.raise_()
        self.trace.enter()
        self.shown_changed.emit(True)

    def close(self):
        if not self.shown:
            return
        self.shown = False
        self.trace.leave(self._gone)
        self.shown_changed.emit(False)

    def _gone(self):
        if not self.shown:
            self.tree.hide()
            self.hide()

    def _drawn(self, drawn):
        """En cada paso del trazado: el árbol de carpetas sigue al panel y sale cuando el marco ya está casi entero."""
        self.tree.setGeometry(self.tree_rect().toAlignedRect())
        self.tree.setVisible(drawn > 0.55 and not self.trace.leaving)

    def _open(self, row, ctrl):
        self._launch(row, ctrl)

    # ---------- lo que le pide el escritorio ----------

    def handle_key(self, event):
        key, ctrl = event.key(), bool(event.modifiers() & Qt.ControlModifier)
        if key == Qt.Key_Escape:
            self.back.emit()
        elif key == Qt.Key_Up:
            self.tree.move(-1)
        elif key == Qt.Key_Down:
            self.tree.move(1)
        elif key == Qt.Key_Right:
            self.tree.right()
        elif key == Qt.Key_Left:
            self.tree.left()
        elif key in (Qt.Key_Return, Qt.Key_Enter):
            self.tree.enter(ctrl=ctrl)
        else:
            return False
        self.update()
        return True

    def paint_shade(self, _p, _screen):
        pass

    def clear_selection(self):
        return False

    def retheme(self, theme):
        self.theme = theme
        self.tree.theme = theme
        self.update()

    # ---------- ratón ----------

    def mouseMoveEvent(self, event):
        over = self.close_rect().contains(event.position())
        if over != self._hover_close:
            self._hover_close = over
            self.setCursor(Qt.PointingHandCursor if over else Qt.ArrowCursor)
            self.update(self.close_rect().toAlignedRect().adjusted(-2, -2, 2, 2))
        if not self._moved().contains(event.position()):
            event.ignore()

    def mousePressEvent(self, event):
        if not self._moved().contains(event.position()):
            event.ignore()  # fuera del panel, el clic es del escritorio

    def mouseReleaseEvent(self, event):
        if self.close_rect().contains(event.position()) and event.button() == Qt.LeftButton:
            self.back.emit()
        elif not self._moved().contains(event.position()):
            event.ignore()

    # ---------- pintura ----------

    def paintEvent(self, _):
        t = self.theme
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        p.setRenderHint(QPainter.TextAntialiasing)
        p.setOpacity(self.trace.opacity())
        rect = self._moved()
        hud.paint_panel(p, rect, t, TITLE, SUBTITLE, CODE, drawn=self.trace.drawn)
        close = self.close_rect()
        if self._hover_close:
            hud.paint_frame(p, close, t, hover=True)
        p.setPen(glyphs.pen(QColor(t.ink if self._hover_close else t.dim), 1.4))
        glyphs.cross(p, close.adjusted(8, 8, -8, -8))
        self._paint_foot(p, QRectF(rect.left() + 16, rect.bottom() - FOOT - 2, rect.width() - 32, FOOT - 6))
        p.end()

    def _paint_foot(self, p, rect):
        """La ruta de lo elegido y cuántas cosas hay a la vista, sobre una línea con sus cuadritos."""
        t = self.theme
        p.fillRect(QRectF(rect.left(), rect.top(), rect.width(), 1), QColor(t.line))
        row = self.tree.current()
        count = len(self.tree.nodes)
        right = f"{count} {'ELEMENTO' if count == 1 else 'ELEMENTOS'}"
        font = fonts.label(t)
        p.setFont(font)
        metrics = QFontMetrics(font)
        p.setPen(QColor(t.dim))
        p.drawText(rect.adjusted(0, 4, 0, 0), Qt.AlignRight | Qt.AlignVCenter, right)
        path = (row or {}).get("id") or ""
        room = rect.width() - metrics.horizontalAdvance(right) - 20
        hud.paint_lead(p, QRectF(rect.left(), rect.top() + 4, room, rect.height() - 4), path or "—", t.accent_text,
                       elide=Qt.ElideMiddle)
