"""El escritorio de Kyora (ver Docs/DISEÑO.md): está siempre puesto, detrás de las ventanas, en lugar del escritorio de
Windows. Ctrl+Shift+H lo trae al frente y Esc lo devuelve atrás.

El fondo es el HUD propio (hud_backdrop.py: azul marino con el holograma, quieto) o, con la opción
`desk.style = "wallpaper"`, el fondo de pantalla con un velo ligero. Encima van (desk_info.py) la hora en grande con la
fecha debajo, arriba a la izquierda, y abajo, sobre el fondo oscurecido, la ubicación, el clima, la CPU, la RAM y el
almacenamiento. Las capas del escritorio (los modelos del árbol, la PC y el servidor: desk_scene.py; el panel de
carpetas y el Server) viven aquí mismo, como parte del fondo: nunca quedan por encima de las ventanas. Un clic en un
sitio vacío cierra lo emergente y lo elegido en el panel abierto (o el panel).
"""
import datetime

from PySide6.QtCore import QEvent, QRectF, Qt, QTimer, Signal
from PySide6.QtGui import QColor, QCursor, QPainter, QPixmap
from PySide6.QtWidgets import QApplication, QWidget

from kyora.system import wallpaper
from kyora.system.win32 import force_foreground
from kyora.ui import desk_info
from kyora.ui.hud_backdrop import paint_hud_backdrop
from kyora.ui.wallpaper_bg import WallpaperBg
from kyora.ui.win import desktop_lost, hwnd_of, to_desktop, to_front

BLUR_CHECK_MS = 200
EDGE_MS = 100  # cada cuánto se mira si el cursor está haciendo salir la barra de Windows
EDGE_BAND = 3  # los px de abajo de la pantalla donde Windows la hace salir
TICK_MS = 1000
WALL_EVERY = 5  # cada cuántos tics se mira si el fondo de pantalla cambió por fuera


class HudScreen(QWidget):
    empty_clicked = Signal()  # clic en un sitio vacío del escritorio: lo emergente se cierra

    def __init__(self, theme, screen_map, invoke, guard=None, wallpaper_path=None, clock=datetime.datetime.now):
        """`invoke(acción, **datos)` pide cosas al núcleo; `guard()` esconde la barra de Windows si el cursor la hace
        salir; `wallpaper_path()` da el fondo de pantalla actual y `clock()` la hora (las pruebas la fijan)."""
        super().__init__()
        self.setWindowFlags(Qt.Tool | Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint)
        self.setAttribute(Qt.WA_ShowWithoutActivating)
        self.setAttribute(Qt.WA_OpaquePaintEvent, True)
        self.setWindowTitle("KyoraDesktop")
        self.setFocusPolicy(Qt.StrongFocus)
        self.theme, self.map, self._invoke, self._guard = theme, screen_map, invoke, guard
        self._wallpaper_path = wallpaper_path or wallpaper.current
        self._clock = clock
        self.front = False  # traído delante de las ventanas (Ctrl+Shift+H)
        self.setGeometry(screen_map.geometry)
        self.devices = {}
        self.weather = None
        self._minute = None  # el minuto pintado (la hora se repinta solo al cambiar)
        self._bg = None  # el fondo ya pintado: (clave, pixmap)
        self._wall = WallpaperBg(screen_map)
        self._wall_seen = None
        self._ticks = 0
        self.server = None  # el Server, si está puesto (ver attach_server)
        self.layers = []  # las capas del escritorio (la escena, las carpetas, el Server): todo menos la banda
        self._tick = QTimer(self)
        self._tick.setInterval(TICK_MS)
        self._tick.timeout.connect(self._clock_tick)
        self._edge = QTimer(self)
        self._edge.setInterval(EDGE_MS)
        self._edge.timeout.connect(self._watch_edge)

    # ---------- el Server, parte del fondo ----------

    def attach_server(self, server):
        """El Server pasa a ser parte del escritorio: ocupa todo menos la banda de abajo."""
        self.server = server
        self.attach_layer(server)

    def attach_layer(self, layer):
        """Una capa más del escritorio (la escena, el panel de carpetas o el Server): ocupa todo menos la banda de abajo
        y se repinta el fondo cuando aparece o se va. Las teclas van a las capas en el orden en que se ponen."""
        if layer not in self.layers:
            self.layers.append(layer)
        self._place_server()
        layer.shown_changed.connect(lambda _: self.update())

    def _place_server(self):
        for layer in self.layers:
            layer.setGeometry(0, 0, self.width(), max(self.height() - self.theme.band_height, 1))

    def resizeEvent(self, event):
        self._place_server()
        super().resizeEvent(event)

    # ---------- datos del núcleo ----------

    def on_devices(self, data):
        self.devices = dict(data or {})
        self._repaint_band()

    def on_weather(self, data):
        self.weather = data
        self._repaint_band()

    def band_columns(self):
        return desk_info.columns(self.weather, self.devices, self.theme.warn_at)

    def _repaint_band(self):
        if self.isVisible():
            self.update(desk_info.band_rect(self.width(), self.height(), self.theme).toAlignedRect())

    # ---------- tiempo ----------

    def _clock_tick(self):
        self._ticks += 1
        if self._ticks % WALL_EVERY == 0:
            if desktop_lost(self):  # se reinició el Explorador: la ventana se rehace
                self.destroy()
                self.show()
                to_desktop(self)
            if self._wall_seen is not None and (self._wallpaper_path() or "") != self._wall_seen:
                self.update()  # el fondo cambió desde Windows: se rehace
        now = self._clock()
        if (now.hour, now.minute, now.day) != self._minute:
            self.update(desk_info.clock_rect(self.width(), self.height(), self.theme).toAlignedRect())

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

    def send_back(self, refocus=False):
        """Lo devuelve detrás de las ventanas; con `refocus` (Esc, el atajo, un clic en vacío) la ventana de antes
        recupera el foco."""
        if not self.front:
            return
        self.front = False
        to_desktop(self)
        if refocus:
            self._invoke("wm.refocus")

    def refresh_wallpaper(self):
        self._bg = None
        self.update()

    # ---------- teclado, foco y ratón ----------

    def focusNextPrevChild(self, _next):
        return False  # Tab es del Server (cambia de categoría)

    def keyPressEvent(self, event):
        for layer in self.layers:
            if layer.shown and layer.handle_key(event):
                return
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

    def mouseReleaseEvent(self, event):
        if event.button() == Qt.LeftButton:
            self.empty_clicked.emit()
            self.send_back(refocus=True)

    # ---------- pintura ----------

    def _background(self):
        """El fondo: el HUD propio (hud_backdrop.py) o el fondo de pantalla con su velo ligero, y la sombra de abajo; se
        pinta una vez por fondo, tema y tamaño."""
        dpr = self.devicePixelRatioF()
        t = self.theme
        hud_style = t.desk_style == "hud"
        path = "" if hud_style else (self._wallpaper_path() or "")
        self._wall_seen = None if hud_style else path
        key = (path, self.width(), self.height(), dpr, t)
        if self._bg is not None and self._bg[0] == key:
            return self._bg[1]
        pix = QPixmap(round(self.width() * dpr), round(self.height() * dpr))
        pix.setDevicePixelRatio(dpr)
        pix.fill(QColor(t.frame))
        full = QRectF(0, 0, self.width(), self.height())
        p = QPainter(pix)
        if hud_style:
            paint_hud_backdrop(p, self.width(), self.height(), t)
        else:
            wall = self._wall.pixmap(path) if path else None
            if wall is not None:
                p.setRenderHint(QPainter.SmoothPixmapTransform)
                p.drawPixmap(full, wall, QRectF(wall.rect()))
            veil = QColor(t.frame)
            veil.setAlphaF(t.desk_veil)
            p.fillRect(full, veil)
        desk_info.paint_band_shade(p, desk_info.shade_rect(self.width(), self.height(), t), t)
        p.end()
        self._bg = (key, pix)
        return pix

    def snapshot(self):
        """El escritorio tal como se ve (lo usa la pantalla que cubre el cambio de escritorio)."""
        return self.grab()

    def retheme(self, theme):
        self.theme = theme
        self._bg = None

    def paintEvent(self, event):
        t = self.theme
        p = QPainter(self)
        p.drawPixmap(0, 0, self._background())
        for layer in self.layers:  # lo que oscurece detrás del Server, bajo la hora y la banda
            if layer.shown:
                layer.paint_shade(p, QRectF(0, 0, self.width(), self.height()))
        clock = desk_info.clock_rect(self.width(), self.height(), t)
        if event.rect().intersects(clock.toAlignedRect()):
            now = self._clock()
            self._minute = (now.hour, now.minute, now.day)
            desk_info.paint_clock(p, clock, t, now)
        band = desk_info.band_rect(self.width(), self.height(), t)
        if event.rect().intersects(band.toAlignedRect()):
            desk_info.paint_columns(p, band, t, self.band_columns())
