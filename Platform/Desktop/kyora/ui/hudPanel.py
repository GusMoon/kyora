"""La base de los paneles de las dos columnas del escritorio (ver docs/design/designSystem.md, «Los paneles»): marcos de la imagen
de referencia, **sin relleno** (detrás se ve el fondo), con el título en una pestaña y la línea quebrada, y la letra a la
escala de la pantalla (`k`, ver deskGrid.py).

Un panel hereda de `HudPanel` y escribe `draw(kit)`: pinta con `Kit` y apunta con `self.hit(rect, clave)` lo que responde al
ratón; después recibe `use(clave)`, `use_twice(clave)` y `wheel(clave, pasos)`. Lo pintado se guarda en una imagen, así la
onda y el reactor pueden repintar por debajo sin volver a trazarlo; `refresh()` la rehace.

Un panel también dice **qué se está viendo** (`look`) y `FocusBoard` decide qué enseña el holograma del reactor.
"""
import math

from PySide6.QtCore import QPointF, QRect, QRectF, Qt, QTimer, Signal
from PySide6.QtGui import QColor, QFontMetricsF, QPainter, QPen, QPixmap, QPolygonF
from PySide6.QtWidgets import QApplication, QWidget

from kyora.ui import deskGrid, fonts, glyphs, hud

LOOK_MS = 12_000  # lo que se queda el holograma de un panel al irse el ratón, si no hay nada elegido
HEAD = 30.0  # el alto de la pestaña del título, a escala 1
PAD = 12.0


class Kit:
    """El pintor de un panel: letras, botones y trazos con los tonos del tema y la escala de la pantalla."""

    def __init__(self, p, theme, k):
        self.p, self.theme, self.k = p, theme, k

    # ---------- tonos ----------

    def color(self, tone, alpha=255):
        return hud.tint(QColor(getattr(self.theme, tone)), max(0, min(255, round(alpha))))

    def pen(self, tone, width=1.0, alpha=255):
        pen = QPen(self.color(tone, alpha), max(width * self.k, 1.0))
        pen.setJoinStyle(Qt.MiterJoin)
        pen.setCapStyle(Qt.FlatCap)
        self.p.setPen(pen)
        self.p.setBrush(Qt.NoBrush)

    def fill(self, tone, alpha=255):
        self.p.setPen(Qt.NoPen)
        self.p.setBrush(self.color(tone, alpha))

    # ---------- letras ----------

    def font(self, px, bold=False, mono=False):
        size = max(round(px * self.k), 9)
        return fonts.mono(self.theme, size, bold=bold) if mono else fonts.text(self.theme, size, bold=bold)

    def width(self, text, px, bold=False, mono=False):
        return QFontMetricsF(self.font(px, bold, mono)).horizontalAdvance(text)

    def text(self, rect, text, px, tone="ink", align=Qt.AlignLeft | Qt.AlignVCenter, bold=False, mono=False, alpha=255,
             elide=Qt.ElideRight):
        font = self.font(px, bold, mono)
        self.p.setFont(font)
        self.p.setPen(self.color(tone, alpha))
        self.p.drawText(rect, align | Qt.TextSingleLine, QFontMetricsF(font).elidedText(text, elide, rect.width() + 0.5))

    def paragraph(self, rect, text, px, tone="ink", align=Qt.AlignLeft | Qt.AlignTop, alpha=255):
        self.p.setFont(self.font(px))
        self.p.setPen(self.color(tone, alpha))
        self.p.drawText(rect, align | Qt.TextWordWrap, text)

    # ---------- piezas ----------

    def glyph(self, draw, rect, tone="ink", alpha=255, stroke=1.4):
        self.p.setPen(glyphs.pen(self.color(tone, alpha), stroke * self.k))
        self.p.setBrush(Qt.NoBrush)
        draw(self.p, rect)

    def cut(self, rect, size=6.0):
        """Un rectángulo con dos esquinas cortadas (arriba a la derecha y abajo a la izquierda)."""
        c = size * self.k
        return QPolygonF([QPointF(rect.x(), rect.y()), QPointF(rect.right() - c, rect.y()), QPointF(rect.right(), rect.y() + c),
                          QPointF(rect.right(), rect.bottom()), QPointF(rect.x() + c, rect.bottom()),
                          QPointF(rect.x(), rect.bottom() - c)])

    def button(self, rect, text, state="", glyph=None, tone="gold"):
        """Un botón: contorno fino, y un velo azul con el cursor encima («hover»), elegido («on») o esperando la segunda
        pulsación («armed»)."""
        tone = "warn" if state == "armed" else tone
        self.p.setBrush(self.color(tone, {"hover": 60, "on": 84, "armed": 70}.get(state, 14)))
        self.p.setPen(QPen(self.color(tone, 255 if state else 150), max(self.k, 1.0)))
        self.p.drawPolygon(self.cut(rect))
        ink = "ink" if state else "blue_pale"
        if glyph is not None:
            side = min(rect.height() - 10 * self.k, 15 * self.k)
            room = side + 6 * self.k + self.width(text, 11.5) if text else side
            x = rect.center().x() - min(room, rect.width() - 8 * self.k) / 2
            self.glyph(glyph, QRectF(x, rect.center().y() - side / 2, side, side), ink)
            if text:
                left = x + side + 6 * self.k
                self.text(QRectF(left, rect.y(), rect.right() - left - 3 * self.k, rect.height()), text, 11.5, ink)
        else:
            self.text(rect.adjusted(4 * self.k, 0, -4 * self.k, 0), text, 11.5, ink, Qt.AlignCenter)

    def bar(self, rect, percent, warn=False):
        """Una barra partida en bloques, como las del reactor."""
        step = 5.0 * self.k
        count = max(int(rect.width() // step), 1)
        full = math.ceil(count * max(min(percent, 100), 0) / 100)
        for i in range(count):
            self.fill(("warn" if warn else "gold") if i < full else "blue_deep", 235 if i < full else 120)
            self.p.drawRect(QRectF(rect.x() + i * step, rect.y(), step - 1.6 * self.k, rect.height()))

    def row(self, rect, state=""):
        """El fondo de una fila: nada, un velo («hover») o elegida («on», con su marca a la izquierda)."""
        if not state:
            return
        self.fill("gold", 30 if state == "hover" else 52)
        self.p.drawRect(rect)
        if state == "on":
            self.fill("gold")
            self.p.drawRect(QRectF(rect.x(), rect.y(), 2.4 * self.k, rect.height()))

    def frame(self, rect, title, note="", note_tone="accent_text"):
        """El marco: la pestaña del título, la línea quebrada, los trozos gruesos de las esquinas y la barra de abajo.
        Devuelve lo que queda dentro."""
        k, p, r = self.k, self.p, QRectF(rect).adjusted(1, 1, -1, -1)
        head, slope = HEAD * k, 12 * k
        wide = min(self.width(fonts.upper(title), 13, bold=True) + 34 * k, r.width() * 0.7)
        low = r.y() + head * 0.62  # la altura de la línea de arriba, pasada la pestaña
        shape = QPolygonF([QPointF(r.x(), r.y()), QPointF(r.x() + wide, r.y()), QPointF(r.x() + wide + slope, low),
                           QPointF(r.right() - 8 * k, low), QPointF(r.right(), low + 8 * k),
                           QPointF(r.right(), r.bottom() - 4 * k), QPointF(r.x() + 10 * k, r.bottom() - 4 * k),
                           QPointF(r.x(), r.bottom() - 14 * k)])
        self.fill("gold", 9)
        p.drawPolygon(shape)
        for width, alpha in ((4.0, 20), (1.0, 165)):  # el contorno con su resplandor
            self.pen("gold", width, alpha)
            p.drawPolygon(shape)
        self.pen("gold", 2.4)
        p.drawPolyline(QPolygonF([QPointF(r.x(), r.y() + head), QPointF(r.x(), r.y()), QPointF(r.x() + wide, r.y()),
                                  QPointF(r.x() + wide + slope, low)]))
        p.drawPolyline(QPolygonF([QPointF(r.right(), r.bottom() - 26 * k), QPointF(r.right(), r.bottom() - 4 * k),
                                  QPointF(r.right() - 40 * k, r.bottom() - 4 * k)]))
        self.fill("gold", 210)  # la barra de abajo y las tres flechas del costado
        p.drawRect(QRectF(r.x() + 10 * k, r.bottom() - 1.6 * k, r.width() * 0.34, 1.8 * k))
        for i in range(3):
            x, y = r.x() + wide + slope + (10 + i * 8) * k, low - 6.5 * k
            self.fill("gold", 235 - i * 70)
            p.drawPolygon(QPolygonF([QPointF(x, y), QPointF(x + 5 * k, y + 2.6 * k), QPointF(x, y + 5.2 * k)]))
        self.text(QRectF(r.x() + 12 * k, r.y(), wide - 14 * k, head * 0.95), fonts.upper(title), 13, "ink", bold=True)
        if note:
            left = r.x() + wide + slope + 36 * k
            self.text(QRectF(left, r.y() - 2 * k, r.right() - left - 2 * k, low - r.y()), note, 10.5, note_tone,
                      Qt.AlignRight | Qt.AlignVCenter)
        return QRectF(r.x() + PAD * k, r.y() + head + 5 * k, r.width() - 2 * PAD * k, r.height() - head - 5 * k - 13 * k)


class HudPanel(QWidget):
    looked = Signal(object, bool)  # (deskCore.Focus o None, ¿elegido?): lo que se está viendo aquí
    BOX = ""  # el campo de deskGrid.Grid con su sitio
    DROPS = False  # ¿se le pueden soltar archivos?
    TITLE = ""  # el título, para cuando su sección está apagada

    def __init__(self, theme, parent):
        super().__init__(parent)
        self.setMouseTracking(True)
        self.theme, self.k = theme, 1.0
        self.on = True  # su sección de Kyora, encendida (Configuración › Escritorio)
        self.hits = []  # [(rect, clave)] de lo pintado
        self.hover, self._pressed = "", ""
        self.offset, self._rows_area, self._rows_tall = 0.0, QRectF(), 0.0  # el desplazamiento de la lista
        self._pix = None
        self._idle = QTimer(self)
        self._idle.setSingleShot(True)
        self._idle.setInterval(LOOK_MS)
        self._idle.timeout.connect(self._stop_looking)

    # ---------- sitio ----------

    def place(self, width, height):
        """Su sitio en una pantalla de ese tamaño (lo llama HudScreen)."""
        grid = deskGrid.grid(width, height)
        self.k = grid.k
        self.setGeometry(getattr(grid, self.BOX).toAlignedRect())
        self.arrange()
        self.refresh()

    def arrange(self):
        """Coloca lo que no se pinta (un campo de texto…)."""

    def set_on(self, on):
        """Enciende o apaga el panel con su sección. True si cambió."""
        if on == self.on:
            return False
        self.on = on
        self.setAcceptDrops(on and self.DROPS)
        self.refresh()
        return True

    # ---------- lo que escribe cada panel ----------

    def draw(self, kit):
        raise NotImplementedError

    def use(self, key):
        """Un clic en `key`."""

    def use_twice(self, key):
        """Doble clic en `key`."""

    def wheel(self, key, steps):
        """La rueda sobre `key`: True si la usó (si no, mueve la lista)."""
        return False

    def handle_key(self, event):
        """Una tecla con el escritorio al frente: True si la usó."""
        return False

    def clear_selection(self):
        """Un clic en vacío: quita lo elegido. True si había algo."""
        return False

    def pinned(self):
        """¿Hay algo elegido? Entonces el holograma se queda aunque el ratón se vaya."""
        return False

    # ---------- lo que se está viendo ----------

    def look(self, focus):
        self.looked.emit(focus, self.pinned())
        self._idle.stop()
        if focus is not None and not self.pinned() and not self.underMouse():
            self._idle.start()

    def _stop_looking(self):
        if not self.pinned():
            self.looked.emit(None, False)

    # ---------- listas ----------

    def draw_rows(self, kit, area, count, tall, paint, key="row"):
        """Las filas que se ven de una lista de `count` con `tall` de alto cada una: `paint(i, rect, estado)`. La lista se
        mueve con la rueda; cada fila responde como «row:N»."""
        self._rows_area, self._rows_tall = QRectF(area), count * tall
        self.offset = max(0.0, min(self.offset, self._rows_tall - area.height()))
        bar = 7 * kit.k if self._rows_tall > area.height() + 1 else 0.0
        kit.p.save()
        kit.p.setClipRect(area)
        first = int(self.offset // tall)
        for i in range(first, min(count, int((self.offset + area.height()) // tall) + 1)):
            rect = QRectF(area.x(), area.y() + i * tall - self.offset, area.width() - bar, tall)
            seen = rect.intersected(area)
            if seen.height() < 2:
                continue
            name = f"{key}:{i}"
            paint(i, rect, "hover" if self.hover == name else "")
            self.hits.insert(0, (seen, name))  # detrás de los botones que la fila haya apuntado
        kit.p.restore()
        if bar:
            share = area.height() / self._rows_tall
            top = area.y() + self.offset / self._rows_tall * area.height()
            kit.fill("blue_mid", 70)
            kit.p.drawRect(QRectF(area.right() - 1.6 * kit.k, area.y(), 1.6 * kit.k, area.height()))
            kit.fill("gold", 235)
            kit.p.drawRect(QRectF(area.right() - 3.4 * kit.k, top, 3.4 * kit.k, max(area.height() * share, 14 * kit.k)))

    def show_row(self, index, tall):
        """Mueve la lista lo justo para que se vea la fila `index`."""
        top, high = index * tall, self._rows_area.height()
        if high <= 0:
            return
        self.offset = max(top + tall - high, min(self.offset, top))
        self.refresh()

    # ---------- pintura ----------

    def hit(self, rect, key):
        """Apunta que `rect` responde como `key` y dice su estado («hover» o nada)."""
        self.hits.append((QRectF(rect), key))
        return "hover" if self.hover == key else ""

    def refresh(self):
        """Algo cambió: se vuelve a pintar."""
        self._pix = None
        self.update()

    def pixmap(self):
        dpr = self.devicePixelRatioF()
        size = (max(round(self.width() * dpr), 1), max(round(self.height() * dpr), 1))
        if self._pix is None or (self._pix.width(), self._pix.height()) != size:
            pix = QPixmap(*size)
            pix.setDevicePixelRatio(dpr)
            pix.fill(Qt.transparent)
            self.hits, self._rows_area = [], QRectF()
            p = QPainter(pix)
            p.setRenderHints(QPainter.Antialiasing | QPainter.TextAntialiasing | QPainter.SmoothPixmapTransform)
            kit = Kit(p, self.theme, self.k)
            if self.on:
                self.draw(kit)
            else:
                kit.text(kit.frame(QRectF(self.rect()), self.TITLE), "Apagada en Configuración", 12.5, "dim", Qt.AlignCenter)
            p.end()
            self._pix = pix
        return self._pix

    def paintEvent(self, event):
        p = QPainter(self)
        pix, dpr = self.pixmap(), self.devicePixelRatioF()
        for rect in event.region():
            p.drawPixmap(QRectF(rect), pix, QRectF(rect.x() * dpr, rect.y() * dpr, rect.width() * dpr, rect.height() * dpr))
        p.end()

    def retheme(self, theme):
        self.theme = theme
        self.refresh()

    # ---------- ratón ----------

    def key_at(self, pos):
        if self._pix is None:
            self.pixmap()
        point = QPointF(pos)
        return next((key for rect, key in reversed(self.hits) if rect.contains(point)), "")

    def _set_hover(self, key):
        if key != self.hover:
            self.hover = key
            self.setCursor(Qt.PointingHandCursor if key else Qt.ArrowCursor)
            self.setToolTip(self.tip(key) if key else "")
            self.refresh()

    def tip(self, _key):
        """La ayuda de `key` (lo que dice al dejar el ratón encima)."""
        return ""

    def enterEvent(self, event):
        self._idle.stop()
        super().enterEvent(event)

    def leaveEvent(self, _):
        self._set_hover("")
        if not self.pinned():
            self._idle.start()

    def mouseMoveEvent(self, event):
        self._set_hover(self.key_at(event.position()))

    def mousePressEvent(self, event):
        if not self.isAncestorOf(QApplication.focusWidget() or self):  # las teclas dejan el campo de otro panel
            self.window().setFocus()
        self._pressed = self.key_at(event.position()) if event.button() == Qt.LeftButton else ""
        if not self._pressed:
            event.ignore()  # un clic en vacío es del escritorio

    def mouseReleaseEvent(self, event):
        pressed, self._pressed = self._pressed, ""
        if not pressed:
            event.ignore()
        elif self.key_at(event.position()) == pressed:
            self.use(pressed)

    def mouseDoubleClickEvent(self, event):
        key = self.key_at(event.position())
        self._pressed = ""
        if key:
            self.use_twice(key)
        else:
            event.ignore()

    def wheelEvent(self, event):
        steps = event.angleDelta().y() / 120
        if self.wheel(self.key_at(event.position()), steps):
            event.accept()
            return
        if self._rows_area.contains(event.position()) and self._rows_tall > self._rows_area.height():
            self.offset = max(0.0, min(self.offset - steps * 60 * self.k, self._rows_tall - self._rows_area.height()))
            self.refresh()
            self._set_hover(self.key_at(event.position()))
        event.accept()


class FocusBoard:
    """Quién manda en el holograma del reactor: lo último que se miró. Al soltarlo vuelve lo anterior que siga elegido (la
    canción que suena, por ejemplo) y, si no queda nada, la PC."""

    def __init__(self, show):
        self._show, self._seen = show, []  # [(panel, focus, elegido)], lo último al final

    def follow(self, panel):
        panel.looked.connect(lambda focus, pinned: self.look(panel, focus, pinned))

    def look(self, panel, focus, pinned):
        self._seen = [row for row in self._seen if row[0] is not panel and row[2]]
        if focus is not None:
            self._seen.append((panel, focus, pinned))
        self._show(self._seen[-1][1] if self._seen else None)


def as_rect(rect):
    return QRect(round(rect.x()), round(rect.y()), round(rect.width()), round(rect.height()))
