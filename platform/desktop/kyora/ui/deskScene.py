"""El centro del escritorio (ver docs/design/designSystem.md, «Una sola pantalla»): una capa del propio fondo, que nunca queda
encima de las ventanas, con **el reactor** (deskCore.py), el rótulo «KYORA ECOSYSTEM» y la **onda** que sale del centro hacia
toda la pantalla (hudBackdrop.py). Los paneles de los lados van encima (deskSide.py, serverView.py, foldersPanel.py,
musicPanel.py y familyPanel.py) y le dicen al reactor qué se está viendo (`set_focus`): su holograma cambia con ello.

Un clic en una app la abre; en una pieza, lo suyo de Windows; en la lista vacía, el sitio para llenarla. Solo se mueve
mientras alguien ve el escritorio (`awake()`).
"""
import datetime
import logging
import threading
import time

from PySide6.QtCore import QPointF, Qt, QTimer, Signal
from PySide6.QtGui import QPainter
from PySide6.QtWidgets import QWidget

from kyora.ui import deskCore, deskCorePaint, holoArt, hudBackdrop

log = logging.getLogger(__name__)
PRESENCE_MS = 30_000
AWAKE_EVERY = 1.0  # cada cuántos segundos se vuelve a preguntar si el escritorio se ve
WAVE_EVERY = 2  # la onda es lenta: se mueve uno de cada tantos cuadros


class DeskScene(QWidget):
    shown_changed = Signal(bool)
    _presence_ready = Signal(object)  # lo que devolvió `chat.devices` (llega de un hilo)

    def __init__(self, theme, parent, call, act=lambda key: None, awake=lambda: True, run=None, clock=time.monotonic,
                 audio=None, wall=datetime.datetime.now):
        """`call(acción, **datos)`: el núcleo; `act(clave)`: lo que abre un clic («app:<id>», «action:tasks»…); `awake()`: ¿se
        ve el escritorio? (si no, nada se mueve); `run(job)`: dónde va lo que usa la red (un hilo; las pruebas lo hacen al
        momento); `clock()`: los segundos del latido (las pruebas lo fijan); `audio`: algo con `levels()` -> (salida,
        entrada), el pico del audio (0 a 1); `wall()`: la hora de la pared."""
        super().__init__(parent)
        self.setMouseTracking(True)
        self.theme, self._call, self._act, self._awake, self._clock = theme, call, act, awake, clock
        self._run = run or (lambda job: threading.Thread(target=job, daemon=True, name="kyora-desk").start())
        self._audio_source, self._wall = audio, wall
        self.reactor = deskCorePaint.Reactor()
        self.sound = [0.0, 0.0]  # el audio ya suavizado: (altavoz, micrófono)
        self.watched = False  # ¿alguien ve el reactor? (lo lee el hilo del medidor de audio)
        self.title = holoArt.Art(holoArt.ECOSYSTEM, seed=2.6)
        self.hover_zone = ""  # lo que hay bajo el cursor en el reactor (deskCore.zone_at)
        self.shown = True
        self.facts = {"state": "connecting"}  # lo que sabe el escritorio de la PC y del móvil (ver set_fact)
        self.now = 0.0  # el segundo del latido que se pinta
        self._start, self._last_pulse, self._beat = clock(), None, 0
        self._wave_at = None  # la franja donde se pintó la onda la última vez
        self._pressed = ""
        self._awake_at, self._awake_seen = -AWAKE_EVERY, True
        self._presence_ready.connect(self.set_presence)
        self._pulse = QTimer(self)
        self._pulse.setInterval(max(1000 // max(theme.model_fps, 1), 16))
        self._pulse.setTimerType(Qt.PreciseTimer)
        self._pulse.timeout.connect(self.pulse)
        self._pulse.start()
        self._poll = QTimer(self)
        self._poll.setInterval(PRESENCE_MS)
        self._poll.timeout.connect(self.refresh_presence)
        self._poll.start()

    # ---------- sitio ----------

    def core_plan(self):
        """Dónde va el reactor."""
        return deskCore.core_plan(self.width(), self.height(), self.theme)

    def title_box(self):
        return deskCore.title_box(self.width(), self.height())

    def core_view(self):
        return deskCore.view(self.facts, self._wall(), self.theme)

    # ---------- lo que sabe ----------

    def set_fact(self, key, value):
        """Un dato nuevo (`devices`, `weather`, `now`, `playing`, `apps`, `wifi`, `focus`…): se repinta."""
        if self.facts.get(key) == value:
            return
        self.facts[key] = value
        self._update_core()

    def set_focus(self, focus):
        """Lo que se está viendo en un panel (un deskCore.Focus), o None para volver a la PC."""
        self.set_fact("focus", focus)

    def on_event(self, event):
        kind = event.get("kind")
        if kind == "connection":
            self.set_fact("state", event.get("state") or self.facts.get("state"))
        elif kind == "usage":
            self.set_fact("usage", (event.get("bytes") or 0, event.get("limit") or 0))

    def load_state(self):
        """La conexión de ahora (sin red: lo que sabe el servicio)."""
        result = self._call("chat.history", limit=1)
        if result.get("ok") and result.get("data"):
            info = result["data"]
            self.set_fact("state", info.get("state") or self.facts.get("state"))
            if info.get("limit"):
                self.set_fact("usage", (info.get("usage") or 0, info["limit"]))

    def refresh_presence(self):
        if self.isVisible():
            self._run(lambda: self._presence_ready.emit(self._call("chat.devices")))

    def set_presence(self, result):
        self.set_fact("presence", result)

    def showEvent(self, event):
        super().showEvent(event)
        self.refresh_presence()

    def _update_core(self, live=False):
        """Repinta el reactor y el rótulo, nada más; con `live`, solo lo que se mueve."""
        self.update((deskCore.live_area if live else deskCore.area)(self.core_plan()).toAlignedRect())
        self.update(self.title_box().toAlignedRect().adjusted(-2, -2, 2, 2))

    # ---------- lo que se mueve ----------

    def awake(self):
        """¿Se ve el escritorio? Se pregunta como mucho una vez por segundo."""
        now = time.monotonic()
        if now - self._awake_at >= AWAKE_EVERY:
            self._awake_at = now
            try:
                self._awake_seen = bool(self._awake())
            except Exception:  # noqa: BLE001 - si no se sabe, que se mueva
                self._awake_seen = True
        return self._awake_seen

    def animating(self):
        return self.isVisible() and self.awake()

    def pulse(self):
        """Un latido (lo llama el temporizador): solo si alguien lo ve, y solo se repinta lo que se mueve."""
        self.watched = bool(self.animating())  # el medidor de audio solo mide si el reactor se ve
        if not self.watched:
            self._last_pulse = None
            return False
        before, self.now = self.now, self._clock() - self._start
        self._follow_audio(self.now - before if self._last_pulse is not None else 0.0)
        self._last_pulse = self.now
        self._update_core(live=True)
        self._beat += 1
        if self._beat % WAVE_EVERY == 0:
            self._move_wave()
        return True

    def _move_wave(self):
        """La onda avanza: se repinta por donde estaba y por donde está, no toda la pantalla."""
        if self._wave_at is not None:
            self.update(self._wave_at)
        plan = self.core_plan()
        radius, light = hudBackdrop.wave_ring(self.now, self.reach())
        self._wave_at = hudBackdrop.wave_region(plan, radius) if light > 0.02 else None
        if self._wave_at is not None:
            self.update(self._wave_at)

    def reach(self):
        """Del centro del reactor a la esquina de la pantalla, en unidades."""
        return hudBackdrop.corner(self.core_plan(), self.width(), self.height())

    def _follow_audio(self, dt):
        """El audio de ahora (lo que mide el hilo de audio) suavizado hacia lo que se pinta."""
        out, mic = self._audio_source.levels() if self._audio_source is not None else (0.0, 0.0)
        for i, raw in enumerate((out, mic)):
            self.sound[i] = deskCore.smooth(self.sound[i], deskCore.shape(raw), dt)

    # ---------- lo que pide el escritorio a sus capas ----------

    def handle_key(self, _event):
        return False

    def paint_shade(self, _p, _screen):
        pass  # el fondo ya es oscuro

    def set_shown(self, shown):
        if shown != self.shown:
            self.shown = shown
            self.setVisible(shown)
            self.shown_changed.emit(shown)

    def retheme(self, theme):
        self.theme = theme
        self.update()

    # ---------- ratón ----------

    def featured_apps(self):
        return deskCore.apps_of(self.facts.get("apps"))

    def _zone(self, pos):
        """Lo que hay bajo `pos` en el reactor: una app, una pieza o nada."""
        return deskCore.zone_at(self.core_plan(), QPointF(pos), len(self.featured_apps()))

    def _use(self, zone):
        kind, _, name = zone.partition(":")
        if kind == "app":
            self._act(f"app:{self.featured_apps()[int(name)].id}")
        elif kind == "add":
            self._act("action:desk")
        elif kind == "piece":
            self._act(deskCore.piece_of(name).opens)

    def _set_hover(self, zone):
        if zone != self.hover_zone:
            self.hover_zone = zone
            self.setCursor(Qt.PointingHandCursor if zone else Qt.ArrowCursor)
            self._update_core()

    def mouseMoveEvent(self, event):
        self._set_hover(self._zone(event.position()))
        event.accept() if self.hover_zone else event.ignore()

    def leaveEvent(self, _):
        self._set_hover("")

    def mousePressEvent(self, event):
        self._pressed = self._zone(event.position()) if event.button() == Qt.LeftButton else ""
        if not self._pressed:
            event.ignore()  # un clic en vacío es del escritorio

    def mouseReleaseEvent(self, event):
        pressed, self._pressed = self._pressed, ""
        if not pressed:
            event.ignore()
        elif self._zone(event.position()) == pressed:
            self._use(pressed)

    def mouseDoubleClickEvent(self, event):
        self._pressed = ""
        if not self._zone(event.position()):
            event.ignore()

    # ---------- pintura ----------

    def paintEvent(self, event):
        t, dpr, region = self.theme, self.devicePixelRatioF(), event.region()
        p = QPainter(self)
        p.setRenderHints(QPainter.Antialiasing | QPainter.TextAntialiasing)
        plan = self.core_plan()
        hudBackdrop.paint_wave(p, plan, t, self.now, self.reach())
        if region.intersects(deskCore.area(plan).toAlignedRect()):
            self.reactor.paint(p, plan, t, self.core_view(), self.now, tuple(self.sound), self.hover_zone, dpr)
        if region.intersects(self.title_box().toAlignedRect()):
            deskCorePaint.paint_title(p, self.title_box(), t, self.title, self.now, dpr)
        p.end()
