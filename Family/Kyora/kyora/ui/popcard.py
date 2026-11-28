"""La ventana emergente de Kyora para Música, Wi-Fi, Bluetooth, Configuración y el calendario: una sola, centrada en la
cuadrícula de la pantalla y del tamaño de su contenido; al pedir otra página cambia a ella. Sale encima de lo que haya
(el escritorio de Kyora o un programa) y se cierra con Esc, con su ✕ o al pasar a otra ventana. El buscador (tareas,
notas y chat) es la otra ventana emergente y usa el mismo estilo (`hud.paint_card`).
"""
from PySide6.QtCore import QEvent, QPointF, QRectF, Qt, QTimer, Signal
from PySide6.QtGui import QColor, QPainter
from PySide6.QtWidgets import QAbstractButton, QApplication, QStackedLayout, QWidget

from kyora.system.win32 import force_foreground
from kyora.ui import glyphs, hud
from kyora.ui.configpage import ConfigPage
from kyora.ui.hologram import Hologram
from kyora.ui.musicpage import MusicPage
from kyora.ui.panels import BluetoothPage, ClockPage
from kyora.ui.wifi_panel import WifiPage
from kyora.ui.win import hwnd_of, make_tool_window

PAD = 16  # el aire del contenido con los lados de la tarjeta
PAGE_MARGIN = 8  # las páginas declaran su tamaño con este margen alrededor
BLUR_CHECK_MS = 200
CLOSE_SIDE = 28
PAGES = ("music", "wifi", "bluetooth", "config", "clock")
TITLES = {"music": ("Música", "Tus listas y descargas"), "wifi": ("Wi-Fi", "Redes cercanas"),
          "bluetooth": ("Bluetooth", "Dispositivos emparejados"), "config": ("Configuración", "Atajos y apariencia"),
          "clock": ("Calendario", "Fecha y hora")}


class CloseButton(QAbstractButton):
    """La ✕ de una ventana emergente."""

    def __init__(self, theme, parent):
        super().__init__(parent)
        self.theme = theme
        self.setFixedSize(CLOSE_SIDE, CLOSE_SIDE)
        self.setCursor(Qt.PointingHandCursor)
        self.setFocusPolicy(Qt.NoFocus)
        self.setAttribute(Qt.WA_Hover)
        self.setToolTip("Cerrar (Esc)")

    def paintEvent(self, _):
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        if self.underMouse():
            hud.paint_frame(p, self.rect(), self.theme, hover=True)
        p.setPen(glyphs.pen(QColor(self.theme.ink if self.underMouse() else self.theme.dim), 1.4))
        glyphs.cross(p, QRectF(self.rect()).adjusted(8, 8, -8, -8))


class CardWindow(QWidget):
    visibility = Signal(bool)  # se abrió o se cerró
    music_control = Signal(str)

    def __init__(self, theme, screen_map, invoke, config_data=dict):
        super().__init__()
        make_tool_window(self)
        self.setWindowTitle("KyoraCard")
        self.setFocusPolicy(Qt.StrongFocus)
        self.theme, self.map, self._invoke = theme, screen_map, invoke
        self.opened = False
        self.name = None
        self._home = None  # dónde queda la tarjeta ya quieta
        self.music = MusicPage(theme, invoke)
        self.wifi = WifiPage(theme, invoke)
        self.bluetooth = BluetoothPage(theme, invoke)
        self.clock = ClockPage(theme)
        self.config = ConfigPage(theme, invoke, config_data)
        self.pages = {"music": self.music, "wifi": self.wifi, "bluetooth": self.bluetooth, "config": self.config,
                      "clock": self.clock}
        self.body = QWidget(self)
        self.stack = QStackedLayout(self.body)
        for page in self.pages.values():
            self.stack.addWidget(page)
            page.close_requested.connect(lambda: self.close_card(refocus=False))
            page.fitted.connect(self._fitted)
        self.close_button = CloseButton(theme, self)
        self.close_button.clicked.connect(lambda: self.close_card())
        self.holo = Hologram(self)  # aparece y se va con el holograma

    # ---------- tamaño: el del contenido ----------

    def page_size(self, name):
        """(ancho, alto) de la página: el que pide su contenido o, si no dice nada, el suyo."""
        page = self.pages[name]
        height = page.wanted_height()
        return page.size[0] - 2 * PAGE_MARGIN, height or page.size[1] - 2 * PAGE_MARGIN

    def _place(self):
        t = self.theme
        g = self.map.geometry
        w, h = self.page_size(self.name)
        h = min(h, g.height() - t.card_head - PAD)  # nunca más alta que la pantalla
        self._home = hud.popup_rect(g, w + 2 * PAD, h + t.card_head + PAD, t)
        w, h = self._home.width() - 2 * PAD, self._home.height() - t.card_head - PAD  # lo que ganó al encajar
        page = self.pages[self.name]
        page.setFixedSize(w, h)
        self.setGeometry(self._home)
        self.body.setGeometry(PAD, t.card_head, w, h)
        self.holo.home = self._home.topLeft()
        self.close_button.move(self.width() - CLOSE_SIDE - 12, 12)

    def _fitted(self):
        """El contenido de una página cambió de alto (llegaron las redes, los dispositivos…)."""
        if self.opened and self.sender() is self.pages.get(self.name):
            self._place()
            self.update()

    # ---------- abrir y cerrar ----------

    def toggle(self, name):
        if self.opened and self.name == name:
            self.close_card()
        else:
            self.show_page(name)

    def show_page(self, name):
        if name not in PAGES:
            return
        changed = name != self.name
        self.name = name
        page = self.pages[name]
        self.stack.setCurrentWidget(page)
        page.activate()
        self._place()
        if not self.opened:
            self.opened = True
            self.visibility.emit(True)
            self.setWindowOpacity(0.0)
            self.show()
            self.holo.enter(self._home.topLeft())
        elif changed:
            self.holo.enter(self._home.topLeft(), start=0.35)  # otra página: un parpadeo corto
        self.raise_()
        self.activateWindow()
        try:
            force_foreground(hwnd_of(self))
        except Exception:  # noqa: BLE001, S110 - fuera de Windows (las pruebas)
            pass
        page.focus_first()
        self.update()

    def close_card(self, refocus=True):
        if not self.opened:
            return
        self.opened = False
        self.music.list.clearFocus()
        self.visibility.emit(False)
        self.holo.leave(self._finished)
        if refocus:
            self._invoke("wm.refocus")

    def _finished(self):
        if not self.opened:
            self.hide()

    # ---------- teclado y foco ----------

    def keyPressEvent(self, event):
        if event.key() == Qt.Key_Escape:
            self.close_card()
        else:
            super().keyPressEvent(event)

    def changeEvent(self, event):
        if event.type() == QEvent.ActivationChange and self.opened and not self.isActiveWindow():
            QTimer.singleShot(BLUR_CHECK_MS, self._check_blur)
        super().changeEvent(event)

    def _check_blur(self):
        if QApplication.activePopupWidget() is not None or QApplication.activeModalWidget() is not None:
            return
        if self.opened and not self.isActiveWindow():
            self.close_card(refocus=False)

    def closeEvent(self, event):
        """Alt+F4 sobre la tarjeta solo la cierra."""
        event.ignore()
        self.close_card()

    # ---------- pintura ----------

    def paintEvent(self, _):
        t = self.theme
        p = QPainter(self)
        g = self.map.geometry
        home = self._home or self.geometry()
        origin = hud.grid_origin(g.width(), t) - QPointF(home.x() - g.x(), home.y() - g.y())
        title, subtitle = TITLES.get(self.name, ("", ""))
        hud.paint_card(p, self.rect(), t, title, subtitle, origin)
