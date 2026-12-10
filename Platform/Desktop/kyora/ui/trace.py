"""El trazado: cómo aparecen y se van los componentes (ver Docs/DISEÑO.md, «Componentes» y «Estilo JARVIS»).

Al aparecer, el componente ya está en su sitio: parpadea un instante (como un holograma que se enciende), salen las
escuadras en L de las esquinas, desde ellas se traza el contorno y una línea de barrido baja por el panel mientras el
contenido sube de opacidad, muy rápido. Al irse, lo mismo al revés (la línea sube) y aún más rápido. Nada salta. `drawn`
va de 0 (nada) a 1 (entero); la ventana lo lee al pintar (`hud.paint_panel(..., drawn=)`).

`Trace` es para las ventanas propias (mueve su opacidad de ventana); `LayerTrace`, para las capas del escritorio (el
panel de carpetas, el Server), que son widgets hijos: ellas mismas aplican `opacity()` al pintar.
"""
from PySide6.QtCore import QEasingCurve, QObject, QPoint

from kyora.ui.anim import Tween

FRAME_MS = 12
FLICKER = (0.06, 0.16)  # el tramo de `drawn` en el que el holograma parpadea al encenderse
FLICKER_DIM = 0.35  # lo que baja la opacidad en ese parpadeo


def opacity_for(drawn, leaving=False):
    """La opacidad del contenido para `drawn`: aparece algo después que las escuadras y se apaga antes que ellas; al
    encenderse, un parpadeo corto."""
    value = min(1.0, max(drawn, 0.0) * 1.6)
    if not leaving and FLICKER[0] < drawn < FLICKER[1]:
        value *= FLICKER_DIM
    return value


class Trace(QObject):
    """El trazado de una ventana propia: mueve su opacidad y su `drawn` y la repinta. `enter(home)` la deja en `home`
    (QPoint) y la traza; `leave(done)` la recoge y llama a `done()`."""

    def __init__(self, window, enter_ms=None, leave_ms=None):
        super().__init__(window)
        self.window = window
        theme = getattr(window, "theme", None)
        self.enter_ms = enter_ms or getattr(theme, "trace_in_ms", 180)
        self.leave_ms = leave_ms or getattr(theme, "trace_out_ms", 110)
        self.drawn = 1.0
        self.leaving = False
        self.home = None  # el sitio de la ventana ya quieta
        self._done = None
        self._tween = Tween(window, self._set, self._finished, frame_ms=FRAME_MS)

    @property
    def shown(self):
        return self.drawn

    def enter(self, home=None, start=0.0):
        """Se traza en `home`. `start` > 0: un retrazado corto, para un cambio dentro de la ventana."""
        if home is not None:
            self.home = QPoint(home)
            self._place()
        self.leaving, self._done = False, None
        self.drawn = start
        ms = max(round(self.enter_ms * (1.0 - start)), 1)
        self._tween.start(start, 1.0, ms, QEasingCurve.OutCubic)

    def leave(self, done=None, ms=None):
        """Se recoge y al terminar llama a `done()`."""
        self.leaving, self._done = True, done
        ms = self.leave_ms if ms is None else min(ms, self.leave_ms)
        self._tween.start(self.drawn, 0.0, max(round(ms * self.drawn), 1), QEasingCurve.InCubic)

    def settle(self):
        """Entero ya mismo."""
        self._tween.stop()
        self.leaving = False
        self._set(1.0)

    def running(self):
        return self._tween.running()

    def opacity(self):
        return opacity_for(self.drawn, self.leaving)

    def _place(self):
        self.window.move(self.home)

    def _set(self, value):
        self.drawn = float(value)
        self._apply()
        self.window.update()

    def _apply(self):
        self.window.setWindowOpacity(self.opacity())

    def _finished(self):
        done, self._done = self._done, None
        if done is not None:
            done()


class LayerTrace(Trace):
    """El trazado de una capa del escritorio (un widget hijo): no toca la opacidad de la ventana; la capa pinta con
    `opacity()` y, si quiere, se desliza con `offset(px)`. `on_drawn(drawn)`: se llama en cada paso."""

    def __init__(self, window, enter_ms=None, leave_ms=None, on_drawn=None):
        super().__init__(window, enter_ms, leave_ms)
        self._on_drawn = on_drawn

    def _place(self):
        pass

    def _apply(self):
        if self._on_drawn is not None:
            self._on_drawn(self.drawn)

    def offset(self, px):
        """Cuánto se corre aún hacia la izquierda (de `px` a 0 al aparecer)."""
        return -px * (1.0 - min(max(self.drawn, 0.0), 1.0)) ** 2
