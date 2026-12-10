"""El aviso de cambio de escritorio: una ventanita con el marco de los componentes, abajo en el centro (justo encima de
la banda del escritorio), con los números de los
escritorios; la luz se desliza al nuevo al mismo ritmo que la pantalla. No toma el foco ni los clics y se va sola.
"""
from PySide6.QtCore import QEasingCurve, QRect, QRectF, Qt, QTimer
from PySide6.QtGui import QColor, QPainter
from PySide6.QtWidgets import QWidget

from kyora.ui import fonts, hud
from kyora.ui.anim import Tween
from kyora.ui.trace import Trace
from kyora.ui.win import make_tool_window

STAY_MS = 1700  # lo que se queda
ROLL_MS = 220
FOLLOW_WAIT_MS = 120  # lo que se espera a que empiece el deslizamiento de pantalla antes de mover la luz solos
CHIP = 32
GAP = 8


class DesktopNotice(QWidget):
    def __init__(self, theme, screen_map):
        super().__init__()
        make_tool_window(self, click_through=True)
        self.setWindowTitle("KyoraDesktops")
        self.theme, self.map = theme, screen_map
        self.count, self.active = 1, 0
        self._at = 0.0  # dónde está la luz (índice, con decimales mientras se desliza)
        self._moving_to = None  # (de, a, cuántos): el cambio de escritorio que la luz sigue
        self._followed = False
        self.shown = False
        self._slide = Tween(self, self._set_at)
        self.holo = Trace(self)
        self._hide = QTimer(self)
        self._hide.setSingleShot(True)
        self._hide.timeout.connect(self.dismiss)

    def peek(self, desktops):
        """`desktops`: [{index, active}] como quedarán tras el cambio."""
        active = next((i for i, d in enumerate(desktops) if d["active"]), 0)
        count = len(desktops)
        before = min(self.active, count - 1)
        self._followed = False
        self._moving_to = (before, active, count)
        self.count, self.active = count, active
        self._set_at(before)
        self._place()
        fresh = not self.shown
        if fresh:
            self.shown = True
            self.setWindowOpacity(0.0)
            self.show()
        self.holo.enter(self.pos(), start=0.0 if fresh else 0.4)
        self.raise_()
        self._hide.start(STAY_MS)
        QTimer.singleShot(FOLLOW_WAIT_MS, self._roll_if_alone)

    def follow(self, progress):
        """El cambio de escritorio avanza (0 a 1): la luz se mueve con él, en tiempo real."""
        if self._moving_to is None or not self.shown:
            return
        self._followed = True
        before, active, _ = self._moving_to
        self._set_at(before + (active - before) * progress)
        if progress >= 1.0:
            self._moving_to = None

    def _roll_if_alone(self):
        """Nadie movió la luz (no hubo deslizamiento de pantalla): rueda sola al escritorio nuevo."""
        if self._moving_to is not None and not self._followed and self.shown:
            _, active, _ = self._moving_to
            self._slide.start(self._at, float(active), ROLL_MS, QEasingCurve.OutQuint)
            self._moving_to = None

    def dismiss(self):
        if not self.shown:
            return
        self.shown = False
        self.holo.leave(self._faded)

    def _place(self):
        t = self.theme
        g = self.map.geometry
        width = max(256, self.count * (CHIP + GAP) + 2 * 24)
        height = t.card_head + CHIP + 32
        y = max(g.height() - t.band_height - t.desk_gap - height, 0)  # justo encima de la banda de abajo
        self.setGeometry(QRect(g.x() + g.width() // 2 - width // 2, g.y() + y, width, height))

    def _set_at(self, value):
        self._at = float(value)
        self.update()

    def _faded(self):
        if not self.shown:
            self.hide()

    def paintEvent(self, _):
        t = self.theme
        p = QPainter(self)
        hud.paint_panel(p, self.rect(), t, "Escritorio", f"{self.active + 1} de {self.count}", "DSK-07",
                        closer=False, drawn=self.holo.drawn)
        left = (self.width() - (self.count * (CHIP + GAP) - GAP)) // 2
        top = t.card_head + (self.height() - t.card_head - CHIP) // 2  # centrados en lo que queda debajo de la cabecera
        light = QRectF(left + self._at * (CHIP + GAP), top, CHIP, CHIP)
        p.fillRect(light, QColor(t.gold))
        p.setFont(fonts.mono(t, 13, bold=True))
        for i in range(self.count):
            box = QRectF(left + i * (CHIP + GAP), top, CHIP, CHIP)
            hud.paint_frame(p, box, t)
            near = max(0.0, 1.0 - abs(i - self._at))  # el número bajo la luz se lee en oscuro sobre el acento
            p.setPen(QColor(t.on_accent if near > 0.5 else t.dim))
            p.drawText(box, Qt.AlignCenter, str(i + 1))
