"""El avatar como pieza de la interfaz: cuadrado, centrado, apoyado abajo y sobre fondo transparente.

Solo trabaja mientras se ve. Con las animaciones apagadas (reducir movimiento) no tiene temporizador: se repinta
cuando cambia el estado o la boca.
"""
import time

from PySide6.QtCore import QRectF, QSize, QTimer
from PySide6.QtGui import QPainter
from PySide6.QtWidgets import QWidget

from kyora.core.avatar_motion import MOODS, STILL, AvatarMotion, AvatarState, Pose
from kyora.ui.avatar.renderer import AvatarRenderer, quantize

RESIZE_MS = 150  # al cambiar de tamaño se estira lo que hay y se repinta al parar
MINIMUM, PREFERRED = 160, 480


class AvatarWidget(QWidget):
    def __init__(self, parent=None, *, animated=True, clock=time.monotonic, seed=None):
        super().__init__(parent)
        self.renderer = AvatarRenderer()
        self.motion = AvatarMotion(seed)
        self.pose = STILL
        self.frames = 0  # cuadros pedidos (para medir)
        self._clock = clock
        self._animated = animated
        self._level = 0.0
        self._timer = QTimer(self)
        self._timer.timeout.connect(self.tick)
        self._resize = QTimer(self)
        self._resize.setSingleShot(True)
        self._resize.timeout.connect(self._rebuild)
        self.setMinimumSize(MINIMUM, MINIMUM)

    def sizeHint(self):
        return QSize(PREFERRED, PREFERRED)

    def target(self):
        side = min(self.width(), self.height())
        return QRectF((self.width() - side) / 2, self.height() - side, side, side)

    def set_state(self, state):
        self.motion.set_state(AvatarState(state), self._clock())
        if self._animated:
            self._sync_timer()
        else:
            self._show_still()

    def set_level(self, level):
        """El volumen de la voz (0-1): mueve la boca mientras habla."""
        self._level = min(max(float(level), 0.0), 1.0)
        self.motion.set_level(self._level)
        if not self._animated:
            self._show_still()

    def set_animated(self, animated):
        self._animated = bool(animated)
        if not self._animated:
            self._timer.stop()
            self._show_still()
        else:
            self._sync_timer()

    def running(self):
        return self._timer.isActive()

    def _show_still(self):
        """La pose quieta del estado actual: sin respiración ni parpadeo."""
        mood = MOODS[self.motion.state]
        mouth = self._level if self.motion.state == AvatarState.SPEAKING else 0.0
        self._apply(Pose(lid=mood.lid, gaze_x=mood.gaze[0], gaze_y=mood.gaze[1], brow_l=mood.brows[0],
                         brow_r=mood.brows[1], mouth=mouth, glow_color=mood.glow_color, glow=mood.glow))

    def _apply(self, pose):
        old, self.pose = self.pose, pose
        if quantize(old) == quantize(pose):
            return
        rect = self.renderer.dirty_rect(old, pose, self.target())
        if rect is not None:
            self.frames += 1
            self.update(rect)

    def _sync_timer(self):
        if not (self._animated and self.isVisible()):
            self._timer.stop()
            return
        interval = round(1000 / self.motion.fps())
        if not self._timer.isActive():
            self._timer.start(interval)
        elif self._timer.interval() != interval:
            self._timer.setInterval(interval)

    def tick(self):
        if self.window().isMinimized():
            return
        self._apply(self.motion.frame(self._clock()))
        self._sync_timer()

    def showEvent(self, event):
        super().showEvent(event)
        self._sync_timer()

    def hideEvent(self, event):
        super().hideEvent(event)
        self._timer.stop()
        self._resize.stop()

    def resizeEvent(self, event):
        super().resizeEvent(event)
        self._resize.start(RESIZE_MS)

    def _rebuild(self):
        self.renderer.reset()
        self.update()

    def paintEvent(self, _):
        p = QPainter(self)
        self.renderer.paint(p, self.target(), self.pose)
        p.end()
