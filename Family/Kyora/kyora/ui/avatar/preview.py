"""Ventana para ver el avatar solo: estados, voz simulada y, con una referencia, herramientas de calco."""
import importlib
import statistics
import sys
import time
from collections import deque

from PySide6.QtCore import QPointF, QRectF, Qt, QTimer
from PySide6.QtGui import QColor, QPainter
from PySide6.QtWidgets import (
    QCheckBox,
    QHBoxLayout,
    QLabel,
    QPushButton,
    QSlider,
    QVBoxLayout,
    QWidget,
)

from kyora.core.avatar_motion import AvatarState, simulated_level
from kyora.ui.avatar.art.spec import CANVAS
from kyora.ui.avatar.compare import difference, load_reference, render
from kyora.ui.avatar.widget import AvatarWidget
from kyora.ui.theme import THEME

STATES = (("Reposo", AvatarState.IDLE), ("Escuchando", AvatarState.LISTENING), ("Pensando", AvatarState.THINKING),
          ("Hablando", AvatarState.SPEAKING))
VOICE_MS = 33


class Stage(AvatarWidget):
    """El avatar sobre negro, con la referencia encima, zoom (rueda), arrastre y coordenadas del cursor."""

    def __init__(self, reference=None, **options):
        super().__init__(**options)
        self.reference = reference
        self.mix = 0.0  # cuánto se ve la referencia encima del dibujo
        self.diff = False
        self.zoom = 1.0
        self.pan = QPointF(0, 0)
        self.costs = deque(maxlen=60)  # ms de cada pintada
        self.on_cursor = lambda text: None
        self._drag = None
        self.setMouseTracking(True)

    def target(self):
        base = super().target()
        side = base.width() * self.zoom
        center = base.center() + self.pan
        return QRectF(center.x() - side / 2, center.y() - side / 2, side, side)

    def _rebuild(self):
        self.renderer.reset()
        self.update()

    def paintEvent(self, event):
        began = time.perf_counter()
        p = QPainter(self)
        p.fillRect(self.rect(), QColor("#000000"))
        target = self.target()
        if self.diff and self.reference is not None:
            side = max(round(target.width()), 1)
            mine = render(side, self.pose, self.renderer)
            theirs = self.reference.scaled(side, side, Qt.IgnoreAspectRatio, Qt.SmoothTransformation)
            p.drawImage(target.topLeft(), difference(mine, theirs))
        else:
            self.renderer.paint(p, target, self.pose)
            if self.reference is not None and self.mix > 0:
                p.setOpacity(self.mix)
                p.setRenderHint(QPainter.SmoothPixmapTransform)
                p.drawImage(target, self.reference)
        p.end()
        self.costs.append((time.perf_counter() - began) * 1000)

    def wheelEvent(self, event):
        before = self.target()
        point = event.position()
        zoom = min(max(self.zoom * (1.25 if event.angleDelta().y() > 0 else 0.8), 1.0), 8.0)
        if zoom == self.zoom:
            return
        ratio = zoom / self.zoom
        self.zoom = zoom
        center = point + (before.center() - point) * ratio  # el punto bajo el cursor no se mueve
        self.pan = QPointF(0, 0) if zoom == 1.0 else center - super().target().center()
        self._resize.start()
        self.update()

    def mousePressEvent(self, event):
        self._drag = event.position()
        x, y = self._art(event.position())
        if self.reference is not None and 0 <= x < CANVAS and 0 <= y < CANVAS:
            self.on_cursor(f"x {x:.0f}  y {y:.0f}  color {self.reference.pixelColor(int(x), int(y)).name()}")

    def mouseMoveEvent(self, event):
        if event.buttons() & Qt.LeftButton and self._drag is not None and self.zoom > 1:
            self.pan += event.position() - self._drag
            self._drag = event.position()
            self.update()
        else:
            x, y = self._art(event.position())
            self.on_cursor(f"x {x:.0f}  y {y:.0f}")

    def _art(self, point):
        target = self.target()
        k = CANVAS / max(target.width(), 1)
        return (point.x() - target.left()) * k, (point.y() - target.top()) * k


class Preview(QWidget):
    def __init__(self, reference_path=None, animated=True):
        super().__init__()
        self.setWindowTitle("Kyora · avatar")
        reference = load_reference(reference_path) if reference_path else None
        self.stage = Stage(reference, animated=animated)
        self.status = QLabel("")
        self.cursor_label = QLabel("")
        self.stage.on_cursor = self.cursor_label.setText
        self._voice_t0 = time.monotonic()

        layout = QVBoxLayout(self)
        layout.setContentsMargins(0, 0, 0, 8)
        layout.addWidget(self.stage, 1)
        row = QHBoxLayout()
        for index, (text, state) in enumerate(STATES, 1):
            button = QPushButton(f"{index}  {text}")
            button.setShortcut(str(index))
            button.clicked.connect(lambda _=False, s=state: self.stage.set_state(s))
            row.addWidget(button)
        layout.addLayout(row)

        row = QHBoxLayout()
        row.addWidget(QLabel("Nivel de voz"))
        self.level = QSlider(Qt.Horizontal)
        self.level.setRange(0, 100)
        self.level.valueChanged.connect(lambda v: self.stage.set_level(v / 100))
        row.addWidget(self.level, 1)
        self.simulate = QCheckBox("Simular voz")
        self.simulate.setChecked(True)
        row.addWidget(self.simulate)
        still = QCheckBox("Reducir movimiento")
        still.setChecked(not animated)
        still.toggled.connect(lambda on: self.stage.set_animated(not on))
        row.addWidget(still)
        layout.addLayout(row)

        if reference is not None:
            row = QHBoxLayout()
            row.addWidget(QLabel("Referencia (Espacio: alternar)"))
            self.mix = QSlider(Qt.Horizontal)
            self.mix.setRange(0, 100)
            self.mix.valueChanged.connect(self._set_mix)
            row.addWidget(self.mix, 1)
            for text, key, action in (("Diferencia", "D", self._toggle_diff), ("Contornos", "W", self._toggle_wire),
                                      ("Recargar dibujo", "R", self._reload)):
                button = QPushButton(f"{key}  {text}")
                button.setShortcut(key)
                button.clicked.connect(action)
                row.addWidget(button)
            layout.addLayout(row)

        row = QHBoxLayout()
        row.addWidget(self.status, 1)
        row.addWidget(self.cursor_label)
        layout.addLayout(row)
        self.setStyleSheet(
            f"QWidget {{ background: #08090b; color: #f3f4f6; font-family: '{THEME.font_family}'; }}"
            "QPushButton { background: #14161a; border: 1px solid #3a3f48; padding: 6px 10px; }"
            "QPushButton:hover { background: #282c33; } QLabel, QCheckBox { padding: 0 8px; }"
            "QSlider::groove:horizontal { height: 2px; background: #3a3f48; }"
            "QSlider::handle:horizontal { width: 10px; margin: -6px 0; background: #f3f4f6; }"
            "QCheckBox::indicator { width: 12px; height: 12px; border: 1px solid #9aa1ac; }"
            "QCheckBox::indicator:checked { background: #f3f4f6; }")
        for kind in (QPushButton, QCheckBox, QSlider):  # el teclado es de la ventana: Espacio, 1-4, D, W, R
            for control in self.findChildren(kind):
                control.setFocusPolicy(Qt.NoFocus)

        self._voice = QTimer(self)
        self._voice.timeout.connect(self._speak)
        self._voice.start(VOICE_MS)
        self._stats = QTimer(self)
        self._stats.timeout.connect(self._report)
        self._stats.start(1000)
        self._frames = 0

    def keyPressEvent(self, event):
        if event.key() == Qt.Key_Space and self.stage.reference is not None:
            self.mix.setValue(0 if self.mix.value() else 100)
        else:
            super().keyPressEvent(event)

    def _set_mix(self, value):
        self.stage.mix = value / 100
        self.stage.update()

    def _toggle_diff(self):
        self.stage.diff = not self.stage.diff
        self.stage.update()

    def _toggle_wire(self):
        self.stage.renderer.wire = not self.stage.renderer.wire
        self.stage._rebuild()

    def _reload(self):
        """Vuelve a leer los módulos del dibujo sin cerrar la ventana."""
        from kyora.core.avatar_path import parse
        from kyora.ui.avatar import art, paint

        try:
            for name in art.MODULES:
                importlib.reload(sys.modules[f"{art.__name__}.{name}"])
            importlib.reload(art)
        except Exception as error:  # noqa: BLE001 - un error al editar el dibujo no debe cerrar la vista previa
            self.status.setText(f"error en el dibujo: {error}")
            return
        parse.cache_clear()
        paint.to_qpath.cache_clear()
        self.stage._rebuild()

    def _speak(self):
        if self.simulate.isChecked() and self.stage.motion.state == AvatarState.SPEAKING:
            self.stage.set_level(simulated_level(time.monotonic() - self._voice_t0))

    def _report(self):
        frames, self._frames = self.stage.frames - self._frames, self.stage.frames
        cost = statistics.median(self.stage.costs) if self.stage.costs else 0.0
        self.status.setText(f"{frames} cuadros/s · {cost:.1f} ms por cuadro")
