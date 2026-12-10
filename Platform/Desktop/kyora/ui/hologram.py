"""El efecto holograma de Mobile (Platform/Mobile/lib/ui/widgets/section_motion.dart), aquí en Qt.

Lo que aparece **se materializa**: salta de lado a saltos, parpadea y lo cruzan franjas de interferencia del acento y
líneas de barrido, hasta quedar nítido en su sitio. Lo que se va **se apaga** rápido y limpio, con un temblor leve y sin
parpadeo. `shown` es siempre 0 (oculto) → 1 (nítido).
"""
from PySide6.QtCore import QEasingCurve, QObject, QPoint, QPointF, QRectF, Qt
from PySide6.QtGui import QColor, QPainter
from PySide6.QtWidgets import QWidget

from kyora.ui.anim import Tween

ENTER_MS = 360
EXIT_MS = 180
TICKS = 9  # cuántos saltos da a lo largo de una aparición
JITTER = 14.0  # cuánto salta como mucho mientras se materializa (px)
DRIFT = 10.0  # lo que viene desde abajo
SHAKE = 6.0  # el temblor al apagarse (px, de lado a lado)
BANDS = 4
SCAN = 3  # separación de las líneas de barrido (px)
FRAME_MS = 16


def noise(seed, tick):
    """Un número «al azar» entre 0 y 1, el mismo para la misma semilla y el mismo paso: salta a saltos."""
    x = (seed * 374761393 + tick * 668265263) & 0x7FFFFFFF
    x = ((x ^ (x >> 13)) * 1274126177) & 0x7FFFFFFF
    return (x & 0xFFFF) / 0xFFFF


def ease_out(t):
    t = min(max(t, 0.0), 1.0)
    return 1.0 - (1.0 - t) ** 2


def tick_of(shown):
    return int(shown * TICKS)


def glitch_opacity(shown, seed):
    """Lo visible que está al materializarse: sube con el avance pero en algunos saltos casi se apaga."""
    if shown <= 0:
        return 0.0
    if shown >= 1:
        return 1.0
    return shown * 0.3 if noise(seed, tick_of(shown)) < 0.3 else shown


def glitch_shift(shown, seed):
    """Dónde está al materializarse: salta de lado (más cuanto menos se ve) y llega un poco desde abajo."""
    if shown >= 1:
        return QPointF()
    gone = 1.0 - max(shown, 0.0)
    jump = (noise(seed + 11, tick_of(shown)) - 0.5) * 2 * JITTER * gone
    return QPointF(jump, DRIFT * gone)


def quiet_opacity(shown):
    """Lo visible que está al apagarse: baja de forma continua."""
    return min(max(shown, 0.0), 1.0) ** 2


def quiet_shift(shown, seed):
    if shown >= 1:
        return QPointF()
    gone = 1.0 - max(shown, 0.0)
    return QPointF((noise(seed, int(shown * 6)) - 0.5) * SHAKE * gone, 0.0)


def paint_interference(p, rect, amount, seed, tick, color, clip=None):
    """Las franjas de interferencia sobre `rect` (unas del color del acento y otras oscuras) y las líneas de barrido.
    `amount` 0 (nada) a 1; `clip`: un QPainterPath para recortarlas a una forma."""
    rect = QRectF(rect)
    if amount <= 0 or rect.isEmpty():
        return
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    if clip is not None:
        p.setClipPath(clip, Qt.IntersectClip)
    p.setClipRect(rect, Qt.IntersectClip)
    band, cut, scan = QColor(color), QColor(0, 0, 0), QColor(color)
    band.setAlphaF(0.35 * amount)
    cut.setAlphaF(0.55 * amount)
    scan.setAlphaF(0.18 * amount)
    for i in range(BANDS):
        y = rect.top() + noise(seed + i * 5, tick) * rect.height()
        h = 2 + noise(seed + i * 9, tick) * rect.height() * 0.08
        x = rect.left() + (noise(seed + i * 13, tick) - 0.5) * rect.width() * 0.3 * amount
        p.fillRect(QRectF(x, y, rect.width(), h), band if i % 2 == 0 else cut)
    y = rect.top()
    while y < rect.bottom():
        p.fillRect(QRectF(rect.left(), y, rect.width(), 1), scan)
        y += SCAN
    p.restore()


class _Veil(QWidget):
    """Las franjas, por encima de todo lo de la ventana (sin recibir el ratón)."""

    def __init__(self, window, owner):
        super().__init__(window)
        self.setAttribute(Qt.WA_TransparentForMouseEvents)
        self.setFocusPolicy(Qt.NoFocus)
        self._owner = owner
        self.hide()

    def paintEvent(self, _):
        owner = self._owner
        shown = ease_out(owner.shown)
        paint_interference(QPainter(self), owner.area(), 1.0 - shown, owner.seed, tick_of(shown),
                           owner.window.theme.gold)


class Hologram(QObject):
    """El holograma de una ventana propia: mueve su opacidad y su sitio y pinta las franjas encima. `area()` es la parte
    de la ventana que se ve (por omisión, entera)."""

    def __init__(self, window, area=None, seed=3):
        super().__init__(window)
        self.window, self.seed = window, seed
        self.area = area or (lambda: QRectF(window.rect()))
        self.shown = 1.0
        self.leaving = False
        self.home = None  # el sitio de la ventana ya quieta
        self._done = None
        self.veil = _Veil(window, self)
        self._tween = Tween(window, self._set, self._finished, frame_ms=FRAME_MS)

    def enter(self, home, start=0.0):
        """Se materializa en `home` (QPoint). `start` > 0: un parpadeo corto, para un cambio dentro de la ventana."""
        self.home, self.leaving, self._done = QPoint(home), False, None
        self.shown = start
        self._tween.start(start, 1.0, max(round(ENTER_MS * (1.0 - start)), 1), QEasingCurve.Linear)

    def leave(self, done=None, ms=EXIT_MS):
        """Se apaga y al terminar llama a `done()`."""
        self.leaving, self._done = True, done
        self._tween.start(self.shown, 0.0, max(round(ms * self.shown), 1), QEasingCurve.Linear)

    def settle(self):
        """Quieta y nítida ya mismo."""
        self._tween.stop()
        self.leaving = False
        self._set(1.0)

    def running(self):
        return self._tween.running()

    def _set(self, value):
        self.shown = float(value)
        if self.leaving:
            opacity, shift = quiet_opacity(self.shown), quiet_shift(self.shown, self.seed)
        else:
            shown = ease_out(self.shown)
            opacity, shift = glitch_opacity(shown, self.seed), glitch_shift(shown, self.seed)
        self.window.setWindowOpacity(opacity)
        if self.home is not None:
            self.window.move(self.home + shift.toPoint())
        if self.leaving or self.shown >= 1.0:
            self.veil.hide()
        else:
            self.veil.setGeometry(self.window.rect())
            self.veil.show()
            self.veil.raise_()
            self.veil.update()

    def _finished(self):
        done, self._done = self._done, None
        if done is not None:
            done()
