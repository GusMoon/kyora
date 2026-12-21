"""Configuración › Escritorio (ver docs/design/designSystem.md, «Configuración»): arriba, las secciones de Kyora que se encienden y
se apagan; debajo, las apps destacadas que salen en la lista del reactor, con una ✕ para quitarlas y un campo para buscar entre
las instaladas (un clic en un resultado la añade). ↑/↓ eligen un resultado, Enter lo añade y Esc borra la búsqueda.
"""
from PySide6.QtCore import QEvent, QRectF, Qt, Signal
from PySide6.QtGui import QColor, QFontMetrics, QKeyEvent, QPainter
from PySide6.QtWidgets import QLineEdit, QWidget

from kyora.core.deskMenu import SECTION_NAMES, SECTIONS
from kyora.ui import deskCore, fonts, glass, glyphs, hud

ROW_H, ROW_GAP, EDIT_H, COL_GAP = 28, 4, 32, 8
SWITCH_H = 36
MAX_RESULTS = 5


class DeskOptions(QWidget):
    changed = Signal(object)  # la lista nueva de apps destacadas ([{id, name}])
    section_changed = Signal(object)  # {sección: encendida} de todas

    def __init__(self, theme, parent, call):
        """`call(acción, **datos)`: el núcleo (`config.sections`, `config.set_section`, `apps.*`)."""
        super().__init__(parent)
        self.setMouseTracking(True)
        self.theme, self._call = theme, call
        self.sections = {}
        self.items, self.results = [], []  # las destacadas y lo que encontró la búsqueda
        self.pick = 0  # el resultado elegido con el teclado
        self.hover, self.message = "", ""
        self._hits = []
        self.edit = QLineEdit(self)
        self.edit.setPlaceholderText("Buscar una app instalada…")
        self.edit.textChanged.connect(self._searched)
        self.edit.installEventFilter(self)
        self._style()

    def _style(self):
        t = self.theme
        self.edit.setStyleSheet(
            f"QLineEdit {{ background: transparent; color: {t.ink}; border: 1px solid {hud.css(t.line)};"
            f" padding: 4px 10px; font: {fonts.qss(t)}; selection-background-color: {hud.css(t.gold_soft)}; }}"
            f"QLineEdit:focus {{ border: 1px solid {hud.css(t.gold_line)}; }}")

    # ---------- datos ----------

    def load(self):
        """Lo de ahora (al entrar en el área)."""
        sections, apps = self._call("config.sections"), self._call("apps.featured")
        self.sections = dict(sections.get("data") or {}) if sections.get("ok") else {}
        self.items = list(apps.get("data") or []) if apps.get("ok") else []
        self.message = ""
        self.edit.clear()
        self._searched("")

    def section_on(self, key):
        return bool(self.sections.get(key, True))

    def set_section(self, key, on):
        result = self._call("config.set_section", key=key, on=bool(on))
        if result.get("ok"):
            self.sections = {**self.sections, **(result.get("data") or {}), key: bool(on)}
            self.message = f"{SECTION_NAMES.get(key, key)}: {'encendida' if on else 'apagada'}"
            self.section_changed.emit(dict(self.sections))
        else:
            self.message = (result.get("error") or {}).get("message") or "No se pudo cambiar"
        self.update()

    def _searched(self, text):
        found = (self._call("apps.search", query=text.strip()).get("data") or []) if text.strip() else []
        self.results = [r for r in found if all(r["id"] != e["id"] for e in self.items)]
        self.pick = 0
        self._place()
        self.update()

    def _apply(self, result, done):
        """Lo que devolvió añadir o quitar una app: la lista nueva, o el aviso de por qué no se pudo."""
        if result.get("ok"):
            self.items, self.message = list(result["data"]), done
            self.changed.emit(list(self.items))
            self._searched(self.edit.text())  # los resultados dejan de ofrecer lo que ya está
        else:
            self.message = (result.get("error") or {}).get("message") or "No se pudo cambiar"
            self.update()

    def add(self, index):
        if 0 <= index < len(self.results):
            self._apply(self._call("apps.feature", id=self.results[index]["id"]), "Añadida")

    def remove(self, index):
        if 0 <= index < len(self.items):
            self._apply(self._call("apps.unfeature", id=self.items[index]["id"]), "Quitada")

    # ---------- sitio ----------

    def layout_rows(self):
        """(interruptores, destacadas, campo, resultados): un rectángulo por fila de cada parte."""
        wide, half = self.width() - 2, (self.width() - 2 - COL_GAP) / 2
        switches = [QRectF((i % 2) * (half + COL_GAP), 22 + (i // 2) * (SWITCH_H + ROW_GAP), half, SWITCH_H)
                    for i in range(len(SECTIONS))]
        y = switches[-1].bottom() + 38
        rows = [QRectF((i % 2) * (half + COL_GAP), y + (i // 2) * (ROW_H + ROW_GAP), half, ROW_H) for i in range(len(self.items))]
        y += max((len(self.items) + 1) // 2, 1) * (ROW_H + ROW_GAP) + 6
        field = QRectF(0, y, wide, EDIT_H)
        y = field.bottom() + 6
        room = max(int((self.height() - y) // (ROW_H + ROW_GAP)), 0)
        found = [QRectF(0, y + i * (ROW_H + ROW_GAP), wide, ROW_H) for i in range(min(len(self.results), MAX_RESULTS, room))]
        return switches, rows, field, found

    def _place(self):
        self.edit.setGeometry(self.layout_rows()[2].toAlignedRect())

    def resizeEvent(self, event):
        self._place()
        super().resizeEvent(event)

    def showEvent(self, event):
        super().showEvent(event)
        self.load()

    # ---------- teclas y ratón ----------

    def eventFilter(self, watched, event):
        """El campo tiene el foco: las flechas, Enter y Esc son del panel; el Esc que sobra y el Tab, de Configuración."""
        if watched is not self.edit or event.type() != QEvent.KeyPress:
            return False
        key = event.key()
        if key in (Qt.Key_Down, Qt.Key_Up) and self.results:
            self.pick = (self.pick + (1 if key == Qt.Key_Down else -1)) % len(self.results)
        elif key in (Qt.Key_Return, Qt.Key_Enter) and self.results:
            self.add(self.pick)
        elif key == Qt.Key_Escape and self.edit.text():
            self.edit.clear()
        elif key in (Qt.Key_Escape, Qt.Key_Tab, Qt.Key_Backtab):
            self.parentWidget().keyPressEvent(QKeyEvent(event.type(), key, event.modifiers()))
        else:
            return False
        self.update()
        return True

    def _zone(self, pos):
        return next((key for key, rect in reversed(self._hits) if rect.contains(pos)), "")

    def mouseMoveEvent(self, event):
        zone = self._zone(event.position())
        if zone != self.hover:
            self.hover = zone
            self.setCursor(Qt.PointingHandCursor if zone else Qt.ArrowCursor)
            self.update()

    def leaveEvent(self, _):
        if self.hover:
            self.hover = ""
            self.update()

    def mousePressEvent(self, event):
        event.accept()

    def mouseReleaseEvent(self, event):
        kind, _, name = self._zone(event.position()).partition(":")
        if kind == "section":
            self.set_section(name, not self.section_on(name))
        elif kind == "del":
            self.remove(int(name))
        elif kind == "add":
            self.add(int(name))

    def retheme(self, theme):
        self.theme = theme
        self._style()
        self.update()

    # ---------- pintura ----------

    def paintEvent(self, _):
        t = self.theme
        p = QPainter(self)
        p.setRenderHints(QPainter.Antialiasing | QPainter.TextAntialiasing)
        switches, rows, field, found = self.layout_rows()
        self._hits = []
        self._label(p, 0, f"Secciones · {sum(self.section_on(key) for key, _n, _d in SECTIONS)} de {len(SECTIONS)} encendidas")
        for (key, name, note), rect in zip(SECTIONS, switches):
            over = self.hover == f"section:{key}"
            self._hits.append((f"section:{key}", rect))
            glass.paint_box(p, rect, t, hover=over)
            self._name(p, QRectF(rect.x(), rect.y() + 2, rect.width() - 44, 19), name, t.ink, 13)
            self._name(p, QRectF(rect.x(), rect.y() + 17, rect.width() - 44, 16), note, t.dim, 10)
            glass.paint_switch(p, QRectF(rect.right() - 44, rect.center().y() - 9, 36, 18), t, self.section_on(key), over)
        top = switches[-1].bottom() + 14
        self._label(p, top, f"Apps destacadas del reactor · {len(self.items)} de {deskCore.SLOTS}")
        if self.message:
            p.setFont(fonts.text(t, 11))
            p.setPen(QColor(t.accent_text))
            p.drawText(QRectF(0, top, self.width() - 4, 18), Qt.AlignRight | Qt.AlignVCenter, self.message)
        if not self.items:
            self._name(p, QRectF(-12, top + 22, self.width(), ROW_H), "Todavía no hay ninguna: busca una abajo.", t.dim, 12)
        for i, rect in enumerate(rows):
            self._app(p, rect, f"del:{i}", self.items[i]["name"], glyphs.cross, t.warn, False)
        for i, rect in enumerate(found):
            self._app(p, rect, f"add:{i}", self.results[i]["name"], glyphs.plus, t.gold, i == self.pick)
        if self.edit.text().strip() and not found:
            self._name(p, QRectF(-12, field.bottom() + 6, self.width(), ROW_H), "Ninguna app instalada se llama así.", t.dim, 12)
        p.end()

    def _app(self, p, rect, key, name, glyph, tone, lit):
        over = self.hover == key
        self._hits.append((key, rect))
        glass.paint_box(p, rect, self.theme, lit=lit, hover=over)
        self._name(p, QRectF(rect.x(), rect.y(), rect.width() - 28, rect.height()), name, self.theme.ink, 13)
        p.setPen(glyphs.pen(QColor(tone if over or lit else self.theme.dim), 1.4))
        glyph(p, QRectF(rect.right() - 23, rect.center().y() - 6, 12, 12))

    def _label(self, p, y, text):
        p.setFont(fonts.label(self.theme))
        p.setPen(QColor(self.theme.dim))
        p.drawText(QRectF(0, y, self.width(), 18), Qt.AlignLeft | Qt.AlignVCenter, fonts.upper(text))

    def _name(self, p, rect, text, color, px):
        font = fonts.text(self.theme, px)
        p.setFont(font)
        p.setPen(QColor(color))
        room = rect.width() - 22
        p.drawText(QRectF(rect.x() + 12, rect.y(), room, rect.height()), Qt.AlignLeft | Qt.AlignVCenter,
                   QFontMetrics(font).elidedText(text, Qt.ElideRight, int(room)))
