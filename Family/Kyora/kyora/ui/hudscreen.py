"""El escritorio de Kyora (ver Docs/DISEÑO.md): está siempre puesto, detrás de las ventanas, en lugar del escritorio de
Windows. Ctrl+Shift+H lo trae al frente y Esc lo devuelve atrás.

El fondo es el fondo de pantalla muy oscurecido con la cuadrícula, y en el centro, el reactor (reactor.py): la hora, la
fecha y el clima en el núcleo; alrededor, las apps abiertas de cada escritorio, las pestañas de los escritorios y los
porcentajes del equipo. No enseña nada más. Aparece con el efecto holograma (hologram.py).

Un clic en una app te lleva a ella (arrastrar una de este escritorio la deja donde la sueltes), en una pestaña vas a
ese escritorio y en el núcleo sale el calendario, en una ventana emergente aparte.
"""
import datetime

from PySide6.QtCore import QEasingCurve, QEvent, QRectF, Qt, QTimer, Signal
from PySide6.QtGui import (
    QColor,
    QCursor,
    QPainter,
    QPainterPath,
    QPixmap,
    QRadialGradient,
)
from PySide6.QtWidgets import QApplication, QWidget

from kyora.system import wallpaper
from kyora.system.win32 import force_foreground
from kyora.ui import hologram, hud, reactor
from kyora.ui.anim import Tween
from kyora.ui.bar import LOW_BATTERY
from kyora.ui.icons import app_icon
from kyora.ui.wallpaper_bg import WallpaperBg
from kyora.ui.win import desktop_lost, hwnd_of, to_desktop, to_front
from kyora.ui.windrag import WindowDrag

VEIL = 0.82  # el velo oscuro sobre el fondo de pantalla (0 a 1)
REVEAL_MS = 560  # lo que tarda el reactor en materializarse
BLUR_CHECK_MS = 200
EDGE_MS = 100  # cada cuánto se mira si el cursor está haciendo salir la barra de Windows
EDGE_BAND = 3  # los px de abajo de la pantalla donde Windows la hace salir
TICK_MS = 1000
WALL_EVERY = 5  # cada cuántos tics se mira si el fondo de pantalla cambió por fuera
DRAG_START = 8  # px que hay que mover una app para que sea un arrastre y no un clic
SEED = 7  # la semilla del holograma del reactor
METRICS = (("cpu", "CPU"), ("ram", "RAM"), ("disk", "Disco"), ("battery", "Batería"), ("volume", "Volumen"),
           ("brightness", "Brillo"))


class HudScreen(QWidget):
    open_page = Signal(str)  # abrir una página en la ventana emergente
    empty_clicked = Signal()  # clic en un sitio vacío del escritorio: lo emergente se cierra

    def __init__(self, theme, screen_map, invoke, guard=None, wallpaper_path=None, thumb=lambda hwnd: None):
        """`invoke(acción, **datos)` pide cosas al núcleo; `guard()` esconde la barra de Windows si el cursor la hace
        salir; `wallpaper_path()` da el fondo de pantalla actual y `thumb(hwnd)` la captura de una ventana."""
        super().__init__()
        self.setWindowFlags(Qt.Tool | Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint)
        self.setAttribute(Qt.WA_ShowWithoutActivating)
        self.setAttribute(Qt.WA_OpaquePaintEvent, True)
        self.setWindowTitle("KyoraDesktop")
        self.setFocusPolicy(Qt.StrongFocus)
        self.setMouseTracking(True)
        self.theme, self.map, self._invoke, self._guard = theme, screen_map, invoke, guard
        self._wallpaper_path = wallpaper_path or wallpaper.current
        self.front = False  # traído delante de las ventanas (Ctrl+Shift+H)
        self.setGeometry(screen_map.geometry)
        # los datos
        self.devices = {}
        self.weather = None
        self.desktop = (0, 1)  # (activo, cuántos)
        self.apps = []  # las ventanas de todos los escritorios: [{hwnd, app, title, exe, index}]
        self.visible = set()  # las que se ven en pantalla en el escritorio actual
        self._seen_state = False
        # el fondo ya pintado: (clave, pixmap)
        self._bg = None
        self._wall = WallpaperBg(screen_map)
        self._wall_seen = None
        # lo que se pulsa
        self._hover = None
        self._press = None  # (app, punto) de una app pulsada
        self.drag = WindowDrag(theme, screen_map, invoke, thumb, self)
        # el holograma del reactor
        self.shown = 1.0
        self._reveal = Tween(self, self._set_shown, frame_ms=hologram.FRAME_MS)
        self._ticks = 0
        self._tick = QTimer(self)
        self._tick.setInterval(TICK_MS)
        self._tick.timeout.connect(self._clock_tick)
        self._edge = QTimer(self)
        self._edge.setInterval(EDGE_MS)
        self._edge.timeout.connect(self._watch_edge)

    # ---------- datos del núcleo ----------

    def on_devices(self, data):
        self.devices = dict(data or {})
        self._refresh()

    def on_weather(self, data):
        self.weather = data
        self._refresh()

    def on_state(self, state):
        before, had_windows = self.desktop[0], bool(self.visible)
        desktops = state.get("desktops") or []
        self.desktop = (state.get("active", 0), max(len(desktops), 1))
        self.apps = [{"hwnd": a["hwnd"], "app": a["app"], "title": a["title"], "exe": a.get("exe", ""),
                      "index": a["index"]} for a in state.get("apps") or []]
        self.visible = {w["hwnd"] for w in state.get("visible") or []}
        # al cambiar de escritorio o quedarse sin ventanas delante, el reactor se vuelve a materializar
        if self._seen_state and (self.desktop[0] != before or (had_windows and not self.visible)):
            self.play()
        self._seen_state = True
        self._refresh()

    def _refresh(self):
        if self.isVisible():
            self.update()

    def metrics(self):
        """[(clave, rótulo, valor 0-100, aviso)] del equipo: solo lo que el núcleo ha dicho."""
        d, rows = self.devices, []
        for key, label in METRICS:
            value = d.get(key)
            if value is None:
                continue
            warn = False
            if key in ("cpu", "ram", "disk"):
                warn = value >= self.theme.warn_at
            elif key == "battery":
                warn = value < LOW_BATTERY and not d.get("plugged")
                label = "Cargando" if d.get("plugged") else label
            elif key == "volume" and d.get("muted"):
                value, label = 0, "Silencio"
            rows.append((key, label, value, warn))
        return rows

    # ---------- el holograma ----------

    def play(self):
        """El reactor se materializa otra vez."""
        self._reveal.start(0.0, 1.0, REVEAL_MS, QEasingCurve.Linear)

    def _set_shown(self, value):
        self.shown = float(value)
        self.update()

    # ---------- tiempo ----------

    def _clock_tick(self):
        self._ticks += 1
        if self._ticks % WALL_EVERY == 0:
            if desktop_lost(self):  # se reinició el Explorador: la ventana se rehace
                self.destroy()
                self.show()
                to_desktop(self)
            if (self._wallpaper_path() or "") != self._wall_seen:
                self.update()  # el fondo cambió desde Windows: se rehace
        self.update(self.layout_now().circle(reactor.SECONDS + 0.03).toAlignedRect())  # la hora y los segundos

    def _watch_edge(self):
        g = self.map.geometry
        if QCursor.pos().y() >= g.y() + g.height() - EDGE_BAND:
            self._guard()

    # ---------- delante y detrás de las ventanas ----------

    def show_desktop(self):
        """Pone el escritorio de Kyora (detrás de todas las ventanas) y lo deja ahí."""
        self.setGeometry(self.map.geometry)
        self.show()
        to_desktop(self)
        self._tick.start()
        if self._guard is not None:
            self._edge.start()
        self.play()

    def toggle(self):
        self.send_back(refocus=True) if self.front else self.bring_front()

    def bring_front(self):
        self.front = True
        self.show()
        to_front(self)
        self.activateWindow()
        try:
            force_foreground(hwnd_of(self))
        except Exception:  # noqa: BLE001, S110 - fuera de Windows (las pruebas)
            pass
        self.setFocus()
        self.play()

    def send_back(self, refocus=False):
        if not self.front:
            return
        self.front = False
        to_desktop(self)
        self.update()
        if refocus:
            self._invoke("wm.refocus")

    def refresh_wallpaper(self):
        self._bg = None
        self.update()

    # ---------- teclado, foco y ratón ----------

    def keyPressEvent(self, event):
        if event.key() == Qt.Key_Escape:
            self.send_back(refocus=True)
        else:
            super().keyPressEvent(event)

    def changeEvent(self, event):
        if event.type() == QEvent.ActivationChange and self.front and not self.isActiveWindow():
            QTimer.singleShot(BLUR_CHECK_MS, self._check_blur)
        super().changeEvent(event)

    def _check_blur(self):
        if QApplication.activePopupWidget() is not None or QApplication.activeModalWidget() is not None:
            return
        if self.front and not self.isActiveWindow():
            self.send_back()

    def closeEvent(self, event):
        """Alt+F4 no quita el escritorio: solo lo manda atrás."""
        event.ignore()
        self.send_back(refocus=True)

    def layout_now(self):
        """La geometría del reactor con el tamaño de ahora."""
        return reactor.Geometry(self.width(), self.height())

    def spots(self):
        return self.layout_now().spots(self.apps, self.desktop[1])

    def name_at(self, pos):
        return self.layout_now().under(pos, self.spots(), self.desktop[1])

    def _app(self, name):
        """La app del nodo `name` ("win:123"), o None."""
        return next((a for a in self.apps if f"win:{a['hwnd']}" == name), None)

    def mousePressEvent(self, event):
        item = self._app(self.name_at(event.position()))
        if event.button() == Qt.LeftButton and item is not None and item["index"] == self.desktop[0]:
            self._press = (item, event.position().toPoint())

    def mouseMoveEvent(self, event):
        if self._press is not None and (event.position().toPoint() - self._press[1]).manhattanLength() > DRAG_START:
            item, self._press = self._press[0], None
            self.send_back()  # delante de las ventanas no se vería dónde soltarla
            self.drag.start(item)
            return
        name = self.name_at(event.position())
        if name != self._hover:
            self._hover = name
            self.setCursor(Qt.PointingHandCursor if name else Qt.ArrowCursor)
            self.update()

    def leaveEvent(self, _):
        if self._hover is not None:
            self._hover = None
            self.update()

    def mouseReleaseEvent(self, event):
        self._press = None
        if event.button() == Qt.LeftButton and self.drag.item is None:
            self.press(self.name_at(event.position()))

    def press(self, name):
        """Lo que hace pulsar `name` (None: un sitio vacío)."""
        if name is None:
            self.empty_clicked.emit()
            self.send_back(refocus=True)
        elif name.startswith("desk:"):
            self._invoke("desktop.switch", index=int(name.removeprefix("desk:")))
        elif name.startswith("win:"):
            item = self._app(name)
            if item is not None:
                self.send_back()
                self._invoke("search.launch", kind="window", id=item["hwnd"])
        elif name == "clock":
            self.send_back()
            self.open_page.emit("clock")

    # ---------- pintura ----------

    def _background(self):
        """El fondo de pantalla oscurecido, con la cuadrícula y un resplandor del acento en el centro; se pinta una vez
        por fondo, tema y tamaño."""
        dpr = self.devicePixelRatioF()
        path = self._wallpaper_path() or ""
        self._wall_seen = path
        t = self.theme
        key = (path, self.width(), self.height(), dpr, t.hud_line, t.hud_dot, t.frame, t.gold)
        if self._bg is not None and self._bg[0] == key:
            return self._bg[1]
        pix = QPixmap(round(self.width() * dpr), round(self.height() * dpr))
        pix.setDevicePixelRatio(dpr)
        pix.fill(QColor(t.frame))
        full = QRectF(0, 0, self.width(), self.height())
        p = QPainter(pix)
        wall = self._wall.pixmap(path) if path else None
        if wall is not None:
            p.setRenderHint(QPainter.SmoothPixmapTransform)
            p.drawPixmap(full, wall, QRectF(wall.rect()))
        veil = QColor(t.frame)
        veil.setAlphaF(VEIL)
        p.fillRect(full, veil)
        hud.paint_grid(p, full, t, hud.grid_origin(self.width(), t), line=t.hud_line, dot=t.hud_dot)
        g = self.layout_now()
        glow = QRadialGradient(g.center, g.radius * 1.35)
        glow.setColorAt(0.0, hud.tint(t.gold, 34))
        glow.setColorAt(1.0, hud.tint(t.gold, 0))
        p.fillRect(full, glow)
        p.end()
        self._bg = (key, pix)
        return pix

    def snapshot(self):
        """El escritorio tal como se ve (lo usa la pantalla que cubre el cambio de escritorio)."""
        return self.grab()

    def retheme(self, theme):
        self.theme = theme
        self._bg = None

    def paintEvent(self, _):
        p = QPainter(self)
        p.drawPixmap(0, 0, self._background())
        g = self.layout_now()
        shown = hologram.ease_out(self.shown)
        p.save()
        if shown < 1.0:
            p.setOpacity(hologram.glitch_opacity(shown, SEED))
            p.translate(hologram.glitch_shift(shown, SEED))
        self._paint_reactor(p, g)
        p.restore()
        if shown < 1.0:
            circle = QPainterPath()
            circle.addEllipse(g.bounds())
            hologram.paint_interference(p, g.bounds(), 1.0 - shown, SEED, hologram.tick_of(shown), self.theme.gold,
                                        circle)

    def _paint_reactor(self, p, g):
        t = self.theme
        now = datetime.datetime.now()
        active, count = self.desktop
        spots = g.spots(self.apps, count)
        reactor.paint_frame(p, g, t, now.second)
        reactor.paint_core(p, g, t, now, self.weather)
        reactor.paint_desktops(p, g, t, count, active, self._hover)
        reactor.paint_apps(p, g, t, spots, active, self.visible, self._hover, self._icon)
        reactor.paint_metrics(p, g, t, self.metrics())
        hovered = next((s for s in spots if s.kind == "win" and s.name == self._hover), None)
        if hovered is not None:
            reactor.paint_tooltip(p, g, t, hovered)

    def _icon(self, app, side):
        return app_icon(app["exe"], app["hwnd"], side, self.devicePixelRatioF())
