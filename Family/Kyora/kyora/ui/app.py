"""Arranque de la interfaz Qt: crea el escritorio de Kyora, las ventanas emergentes (el buscador, con las tareas, las
notas y el chat, y la de música, wifi, Bluetooth, configuración y calendario) y el contorno de la ventana activa, y los
conecta con el núcleo. No hay marco: las ventanas usan toda la pantalla."""
import logging
import threading
import time

from PySide6.QtCore import QObject, QPoint, QTimer, Signal, Slot
from PySide6.QtWidgets import QApplication, QToolTip, QWidget

from kyora.ui import fonts
from kyora.ui.accent import palette_from_path, wallpaper_palette
from kyora.ui.desknotice import DesktopNotice
from kyora.ui.dropzones import DropZones
from kyora.ui.explorer import file_icons
from kyora.ui.frame import RingOverlay
from kyora.ui.hudscreen import HudScreen
from kyora.ui.popcard import CardWindow
from kyora.ui.powerscreen import PowerScreen
from kyora.ui.scrim import Scrim
from kyora.ui.search import SearchPopout, _css
from kyora.ui.switcher import WaitingStack
from kyora.ui.theme import THEME, Theme
from kyora.ui.transition import WindowTransition
from kyora.ui.wallpaper_mode import WallpaperMode
from kyora.ui.win import ScreenMap, hwnd_of

log = logging.getLogger("kyora.ui")

SIGNAL_POLL_MS = 300  # deja que Python atienda Ctrl+C aunque Qt tenga el control (y es el latido de la interfaz)
STALL_MS = 150  # un latido que llega más tarde que esto: la interfaz estuvo trabada
STALL_LOG_SECONDS = 10


class UiBridge(QObject):
    """Señales del núcleo a la interfaz. Se pueden emitir desde cualquier hilo: Qt las entrega en el suyo."""

    state_changed = Signal(object)
    search_open = Signal(str)  # con el modo: "", "task" o "notes"
    search_close = Signal()
    toast = Signal(str)
    drop_rect = Signal(object)
    focus_target = Signal(object)
    tiles_changed = Signal(object)
    switcher_toggle = Signal(object)
    power_toggle = Signal()
    devices_changed = Signal(object)
    weather_changed = Signal(object)
    wifi_result = Signal(object)
    music_panel = Signal()  # Ctrl+Shift+M: la ventana emergente de Música
    hud_toggle = Signal()  # Ctrl+Shift+H: el escritorio de Kyora al frente, o de vuelta atrás
    page_open = Signal(str)  # el buscador pidió una página: wifi, bluetooth, config o clock
    music_result = Signal(object)
    chat_event = Signal(object)  # lo que pasa en el chat: mensajes, estados y conexión
    bluetooth_result = Signal(object)
    directory_event = Signal(object)
    desktops_overview = Signal(object)  # Win+Alt+↑/↓: los números de los escritorios
    transition_end = Signal()  # las apps ya están en su sitio
    slide = Signal(object)  # cambio de escritorio: {old, new, offset, done}
    wallpaper_mode = Signal(object)  # Win+W: {images, folder, current}
    desktops_hide = Signal()  # al soltar Win+Alt
    wallpaper_changed = Signal(str)  # el carrusel puso un fondo: se recolorea Kyora
    palette_ready = Signal(object)  # (turno, colores) calculados en un hilo
    quit = Signal()

    def __init__(self):
        super().__init__()
        self.quit.connect(self._quit_app)  # método de un objeto del hilo de Qt: la señal llega en ese hilo

    @Slot()
    def _quit_app(self):
        # exit() y no quit(): en Qt 6 quit() intenta cerrar todas las ventanas y la barra lo rechaza a propósito
        # (Alt+F4 sobre ella pide la salida ordenada), así que quit() se anulaba y el proceso seguía vivo.
        QApplication.exit(0)


def _app_style(t):
    label = fonts.qss(t, "label")
    body = f"{t.font_px}px '{t.font_family}'"
    return (  # avisos, menús y el diálogo de texto: planos y rectos como el resto
        f"QToolTip {{ background: {t.frame}; color: {t.ink}; border: 1px solid {_css(t.gold_line)};"
        f" padding: 5px 8px; font: {label}; }}"
        f"QMenu {{ background: {t.frame}; color: {t.ink}; border: 1px solid {_css(t.line)}; padding: 4px;"
        f" font: {body}; }}"
        f"QMenu::item {{ padding: 6px 14px; }}"
        f"QMenu::item:selected {{ background: {_css(t.gold_soft)}; color: {t.accent_text}; }}"
        f"QInputDialog, QInputDialog QLabel {{ background: {t.frame}; color: {t.ink}; font: {body}; }}"
        f"QInputDialog QLineEdit {{ background: {_css(t.field)}; color: {t.ink}; border: 1px solid {_css(t.line)};"
        f" padding: 4px 8px; }}"
        f"QInputDialog QPushButton {{ background: {_css(t.field)}; color: {t.ink}; border: 1px solid {_css(t.line)};"
        f" padding: 5px 14px; font: {label}; }}"
    )


def apply_theme(app, roots, theme):
    """Pone colores nuevos en marcha: cada pieza que guarda `theme` recibe el nuevo, las que rehacen hojas de estilo
    lo hacen (`retheme`), y todo se repinta. Los tamaños no cambian, así que nada se recoloca."""
    app.setStyleSheet(_app_style(theme))
    file_icons.shared().set_color(theme.second)
    for root in roots:
        objects = [root] + (root.findChildren(QObject) if isinstance(root, QObject) else [])
        objects += getattr(root, "strips", [])  # el contorno de la ventana activa son cuatro ventanas sueltas
        for obj in objects:
            if isinstance(getattr(obj, "theme", None), Theme):
                obj.theme = theme
            hook = getattr(obj, "retheme", None)
            if callable(hook):
                hook(theme)
        for obj in objects:
            if isinstance(obj, QWidget):
                obj.update()


def build_ui(kyora, app, theme=THEME):
    """Crea las ventanas y las conecta; devuelve (puente, contorno, escritorio, buscador, selector de ventanas, otras
    ventanas propias)."""
    app.setQuitOnLastWindowClosed(False)
    if not fonts.ensure():  # las letras van dentro del paquete; sin ellas Qt usa Segoe UI
        log.warning("No se cargaron las letras de Kyora")
    app.setFont(fonts.text(theme))
    base_theme = theme
    colors = wallpaper_palette()  # colores sacados del fondo de pantalla; sin él se quedan los del tema por defecto
    if colors:
        theme = base_theme.with_palette(colors)
        log.info("Colores tomados del fondo de pantalla (acento %s)", colors.get("accent"))
    app.setStyleSheet(_app_style(theme))
    screen_map = ScreenMap(app.primaryScreen())
    kyora.cfg["insets"] = tuple(screen_map.to_physical(v) for v in theme.insets())
    gap, single, multi = (screen_map.to_physical(v) for v in theme.margins())
    kyora.cfg.update(gap=gap, outer_gap=single, outer_gap_multi=multi)

    bridge = UiBridge()

    def call(action, **payload):  # acciones rápidas del núcleo, en el hilo de Qt (SQLite, una carpeta…)
        return kyora.registry.invoke(action, payload)

    def children(path):
        result = call("files.children", path=path)
        return result["data"] if result["ok"] else []

    def roots():
        result = call("files.roots")
        return (result["data"]["roots"], result["data"]["expanded"]) if result["ok"] else ([], ())

    ring = RingOverlay(theme, screen_map)
    guard = kyora.taskbar.keep_hidden if kyora.cfg.get("hide_taskbar") else None
    # el escritorio de Kyora, siempre puesto detrás de las ventanas, y la ventana emergente de sus páginas
    hud = HudScreen(theme, screen_map, kyora.invoke_async, guard, thumb=kyora.manager.thumbnail)
    card = CardWindow(theme, screen_map, kyora.invoke_async, kyora.config_data)
    notice = DesktopNotice(theme, screen_map)  # los números al cambiar de escritorio
    search = SearchPopout(
        theme, screen_map,
        query=kyora.search_query,
        launch=lambda r, files=False: kyora.invoke_async("search.launch", kind=r["kind"], id=r["id"], files=files),
        close=lambda refocus: kyora.invoke_async("search.close", refocus=refocus),
        set_wallpaper=lambda path: kyora.invoke_async("wallpaper.set", path=path),
        children=children,
        roots=roots,
        act=lambda kind, id: call("search.launch", kind=kind, id=id),
        call=call,
    )
    switcher = WaitingStack(
        theme, screen_map,
        items=kyora.switcher_items,
        thumb=kyora.manager.thumbnail,
        invoke=kyora.invoke_async,
    )
    drops = DropZones(theme, screen_map)  # los huecos del mosaico mientras se arrastra una ventana
    bridge.drop_rect.connect(drops.show_zones)
    scrim = Scrim(theme, screen_map)  # oscurece la pantalla mientras hay una ventana emergente
    bridge.music_panel.connect(lambda: card.toggle("music"))
    bridge.hud_toggle.connect(hud.toggle)
    hud.open_page.connect(card.show_page)
    power = PowerScreen(theme, screen_map, kyora.invoke_async)
    wallpapers = WallpaperMode(theme, screen_map, kyora.invoke_async, lambda path: bridge.wallpaper_changed.emit(path))
    bridge.page_open.connect(card.show_page)
    bridge.music_result.connect(card.music.on_result)
    bridge.state_changed.connect(hud.on_state)
    bridge.state_changed.connect(card.wifi.on_state)
    bridge.wifi_result.connect(card.wifi.on_result)
    bridge.bluetooth_result.connect(card.bluetooth.on_result)
    bridge.devices_changed.connect(hud.on_devices)
    bridge.weather_changed.connect(hud.on_weather)
    # las ventanas fantasma: se acomodan primero y las apps se colocan debajo
    transition = WindowTransition(theme, screen_map, hud.snapshot)
    bridge.transition_end.connect(transition.finish)
    bridge.slide.connect(transition.slide)  # el cambio de escritorio desliza la pantalla
    bridge.slide.connect(lambda _: QTimer.singleShot(0, lambda: notice.raise_() if notice.shown else None))
    transition.slid.connect(notice.follow)  # la luz del aviso se mueve con el deslizamiento, en tiempo real
    bridge.switcher_toggle.connect(switcher.toggle)
    bridge.desktops_overview.connect(notice.peek)

    # ---------- una sola ventana emergente a la vez ----------
    def close_search():
        kyora.invoke_async("search.close", refocus=False)

    def close_popups():
        card.close_card(refocus=False)
        close_search()

    def card_visibility(on):
        if on:
            close_search()
        scrim.want("card", card, on)

    card.visibility.connect(card_visibility)
    hud.empty_clicked.connect(close_popups)
    bridge.search_open.connect(lambda mode: card.close_card(refocus=False))
    bridge.search_open.connect(search.open)
    bridge.search_open.connect(lambda mode: scrim.want("search", search, True))
    bridge.search_close.connect(search.close_popout)
    bridge.search_close.connect(lambda: scrim.want("search", search, False))
    bridge.power_toggle.connect(power.toggle)
    bridge.wallpaper_mode.connect(wallpapers.open)

    def full_screen(on):
        """Apagar o los fondos a pantalla completa: lo emergente se cierra."""
        if on:
            close_popups()
            hud.send_back()

    power.visibility.connect(full_screen)
    wallpapers.visibility.connect(full_screen)

    def toast(message):
        g = screen_map.geometry
        QToolTip.showText(QPoint(g.center().x(), g.y() + 90), message)

    bridge.toast.connect(toast)
    bridge.chat_event.connect(search.chat.on_event)  # el chat: mensajes nuevos, estados y conexión
    search.chat.notify.connect(toast)
    bridge.focus_target.connect(ring.set_focus_target)

    # colores en marcha: el carrusel de fondos pone un fondo -> se sacan sus colores en un hilo -> se aplican
    roots = [ring, hud, hud.drag.ghost, card, notice, search, switcher, transition, power, wallpapers,
             drops]  # el velo es negro: no tiene colores
    turn = {"n": 0}  # solo vale la última petición (varias flechas seguidas)

    def wallpaper_changed(path):
        turn["n"] += 1
        n = turn["n"]
        threading.Thread(target=lambda: bridge.palette_ready.emit((n, palette_from_path(path))), daemon=True,
                         name="kyora-palette").start()

    def palette_ready(item):
        n, colors = item
        if n == turn["n"] and colors:
            apply_theme(app, roots, base_theme.with_palette(colors))
            transition.refresh_wallpaper()  # el fondo nítido de las pantallas de arrastre, por si cambió
            hud.refresh_wallpaper()

    bridge.wallpaper_changed.connect(wallpaper_changed)
    bridge.wallpaper_changed.connect(lambda _: hud.refresh_wallpaper())
    hud.show_desktop()
    bridge.palette_ready.connect(palette_ready)
    kyora.ui = bridge
    return bridge, ring, hud, search, switcher, (transition, card, notice, hud.drag.ghost, power, wallpapers, scrim,
                                                 drops)


def run_ui(kyora):
    app = QApplication.instance() or QApplication([])
    _, ring, hud, search, switcher, panels = build_ui(kyora, app)
    own = [hwnd_of(w) for w in (*ring.strips, hud, search, switcher, *panels)]

    def start_core():
        try:
            kyora.start(own)
        except Exception:
            log.exception("Kyora no pudo arrancar")
            kyora.release()

    QTimer.singleShot(0, lambda: threading.Thread(target=start_core, daemon=True, name="kyora-start").start())
    keepalive = QTimer()
    keepalive.timeout.connect(watchdog(time.monotonic))
    keepalive.start(SIGNAL_POLL_MS)
    return app.exec()


def watchdog(clock, log_every=STALL_LOG_SECONDS):
    """El latido de la interfaz: si un tic llega con mucho retraso, la interfaz estuvo trabada; se anota en kyora.log
    (como mucho un aviso cada `log_every` segundos) para saber qué la alenta."""
    state = {"last": clock(), "worst": 0.0, "count": 0, "logged": float("-inf")}

    def beat():
        now = clock()
        late = (now - state["last"]) * 1000 - SIGNAL_POLL_MS
        state["last"] = now
        if late > STALL_MS:
            state["count"] += 1
            state["worst"] = max(state["worst"], late)
        if state["count"] and now - state["logged"] > log_every:
            log.info("La interfaz se trabó %s veces (la peor, %.0f ms)", state["count"], state["worst"])
            state.update(count=0, worst=0.0, logged=now)

    return beat
