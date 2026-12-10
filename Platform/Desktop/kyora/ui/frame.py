"""El contorno de las ventanas (ver Docs/DISEÑO.md, «Componentes»): **sin bordes, solo las escuadras en L** en sus
cuatro esquinas, del color del acento en la que tiene el
foco y blancas tenues en las demás.

Por cada ventana hay cuatro ventanas pequeñas (una por esquina), transparentes y que dejan pasar los clics. Como las
ventanas se pueden superponer, cada escuadra se recorta con las que tenga encima; las maximizadas no llevan. Es
estático: se pinta al aparecer o al moverse la ventana y no gasta nada mientras tanto.
"""
import time

from PySide6.QtCore import QRect, QRectF, Qt, QTimer
from PySide6.QtGui import QColor, QImage, QPainter, QRegion
from PySide6.QtWidgets import QWidget

from kyora.core.ring import RingMotion
from kyora.ui import hud
from kyora.ui.win import make_tool_window

FRAME_MS = 16  # ~60 fotogramas por segundo mientras el contorno aparece (después, ninguno)
IDLE_ALPHA = 0.7  # las escuadras de una ventana sin foco
CORNER_OUT = 1  # las escuadras salen este tanto por fuera de la ventana
CORNER_EXTRA = 6  # las ventanas son grandes: sus escuadras, algo más largas que las de los componentes


def paint_outline(p, theme, rect, focused):
    """Las cuatro escuadras en L de una ventana (del acento si tiene el foco). No se pinta ningún borde."""
    grow = theme.focus_gap + theme.focus_width / 2 + CORNER_OUT
    corners = QRectF(rect).adjusted(-grow, -grow, grow, grow)
    color = QColor(theme.focus_color if focused else theme.corner_color)
    if not focused:
        color.setAlphaF(color.alphaF() * IDLE_ALPHA)
    hud.paint_brackets(p, corners, color, theme, ("tl", "tr", "bl", "br"), length=theme.corner_len + CORNER_EXTRA,
                       inset=0)


class RingCorner(QWidget):
    """Una de las cuatro ventanitas del contorno: pinta solo la escuadra que le cae dentro."""

    def __init__(self, ring):
        super().__init__()
        make_tool_window(self, click_through=True)
        self.setWindowTitle("KyoraRing")
        self.ring = ring
        self.local = QRectF()  # dónde está, en coordenadas de la pantalla (las del contorno)
        self._cache = (None, None)  # (clave, imagen): la escuadra ya pintada

    def _image(self, rect):
        """La escuadra ya pintada, una sola vez; en cada fotograma solo se compone."""
        theme, dpr = self.ring.theme, self.devicePixelRatioF()
        key = (rect.x(), rect.y(), rect.width(), rect.height(), self.local.x(), self.local.y(), id(theme), dpr,
               self.ring.focused)
        if self._cache[0] != key:
            image = QImage((self.local.size() * dpr).toSize(), QImage.Format_ARGB32_Premultiplied)
            image.setDevicePixelRatio(dpr)
            image.fill(Qt.transparent)
            p = QPainter(image)
            p.translate(-self.local.x(), -self.local.y())
            paint_outline(p, theme, rect, self.ring.focused)
            p.end()
            self._cache = (key, image)
        return self._cache[1]

    def shown_region(self):
        """La parte de esta ventanita que no tapa ninguna ventana de encima (en sus coordenadas)."""
        local = self.local.toAlignedRect()
        region = QRegion(QRect(0, 0, local.width(), local.height()))
        for above in self.ring.above:
            region = region.subtracted(QRegion(above.toAlignedRect().translated(-local.topLeft())))
        return region

    def paintEvent(self, _):
        if self.ring.current is None:
            return
        rect, opacity = self.ring.current
        region = self.shown_region()
        if region.isEmpty():
            return
        p = QPainter(self)
        p.setClipRegion(region)
        p.setOpacity(min(1.0, opacity / 0.85))
        p.drawImage(0, 0, self._image(rect))


class Ring:
    """El contorno de una ventana repartido en cuatro ventanitas, una por esquina."""

    def __init__(self, theme, screen_map):
        self.theme = theme
        self.map = screen_map
        self.hwnd = None  # la ventana a la que rodea ahora
        self.focused = False  # la que tiene el foco lleva las escuadras del acento; las demás, blancas tenues
        self.above = []  # los rectángulos (lógicos) de las ventanas que tiene encima
        self.corners = [RingCorner(self) for _ in range(4)]
        self.current = None  # (QRectF lógico, opacidad) del contorno en este fotograma
        self._motion = RingMotion()
        self._placed = None  # rectángulo para el que están colocadas las ventanitas
        self._timer = QTimer()
        self._timer.setTimerType(Qt.PreciseTimer)  # el temporizador normal de Windows va a saltos de ~15 ms
        self._timer.setInterval(FRAME_MS)
        self._timer.timeout.connect(self._tick)

    def set_focus_target(self, target):
        """`target` = (hwnd, (izq, arriba, der, abajo) en px físicos) o None para ocultarlo."""
        hwnd, rect = target if target else (None, None)
        self._motion.retarget(hwnd, rect, time.monotonic())
        self._tick()
        if not self._timer.isActive():
            self._timer.start()

    def _tick(self):
        t = self.theme
        now = time.monotonic()
        frame = self._motion.frame(now, t.focus_rest, t.focus_fade_ms / 1000)
        if frame is None:
            self.current = None
            self._placed = None
            for corner in self.corners:
                corner.hide()
            self._timer.stop()
            return
        (left, top, right, bottom), opacity = frame
        self.current = (self.map.rect_to_logical(left, top, right, bottom), opacity)
        if self.current[0] != self._placed:
            self._place(self.current[0])
        for corner in self.corners:
            corner.update()
        if self._motion.settled(now, t.focus_fade_ms / 1000):
            self._timer.stop()  # dibujada y quieta: no hacen falta más fotogramas hasta que algo cambie

    def _place(self, rect):
        t = self.theme
        reach = abs(t.focus_gap) + t.focus_width + CORNER_OUT + 2  # lo que la escuadra asoma por fuera
        side = t.corner_len + CORNER_EXTRA + 2 * reach
        left, top = rect.left() - reach, rect.top() - reach
        right, bottom = rect.right() + reach - side, rect.bottom() + reach - side
        g = self.map.geometry
        for corner, (x, y) in zip(self.corners, ((left, top), (right, top), (left, bottom), (right, bottom))):
            aligned = QRectF(x, y, side, side).toAlignedRect()
            corner.local = QRectF(aligned)
            corner.setGeometry(aligned.translated(g.x(), g.y()))
            corner.show()
        self._placed = rect


MAX_RINGS = 12  # ventanas que a la vez llevan escuadras (las de más abajo se quedan sin ellas)


class RingOverlay:
    """Las escuadras de las ventanas que se ven: un `Ring` por ventana, de una reserva fija (así sus ventanitas ya
    existen al arrancar y se registran como ventanas propias)."""

    def __init__(self, theme, screen_map, count=MAX_RINGS):
        self.map = screen_map
        self.rings = [Ring(theme, screen_map) for _ in range(count)]
        self._theme = theme

    def _get_theme(self):
        return self._theme

    def _set_theme(self, value):
        self._theme = value
        for ring in self.rings:
            ring.theme = value

    theme = property(_get_theme, _set_theme)

    @property
    def strips(self):
        """Todas las ventanitas (para registrarlas como propias)."""
        return [corner for ring in self.rings for corner in ring.corners]

    def set_focus_target(self, targets):
        """`targets` = [(hwnd, (izq, arriba, der, abajo) en px físicos, con_foco, maximizada)] de las ventanas a la
        vista, de la de más arriba a la de más abajo, o None."""
        wanted, above = {}, []
        for hwnd, rect, focused, maximized in targets or ():
            if not maximized:  # ocupa la pantalla entera: sus esquinas no se verían como esquinas
                wanted[hwnd] = (rect, focused, list(above))
            above.append(self.map.rect_to_logical(*rect))
        for ring in self.rings:
            if ring.hwnd is not None and ring.hwnd not in wanted:
                ring.hwnd = None
                ring.set_focus_target(None)
        bound = {ring.hwnd: ring for ring in self.rings if ring.hwnd is not None}
        for hwnd, (rect, focused, over) in wanted.items():
            ring = bound.get(hwnd) or next((r for r in self.rings if r.hwnd is None), None)
            if ring is None:
                continue  # más ventanas que contornos: las que sobran no llevan
            ring.hwnd, ring.focused, ring.above = hwnd, focused, over
            ring.set_focus_target((hwnd, rect))
