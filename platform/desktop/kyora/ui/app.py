"""Arranque de la interfaz Qt: crea el escritorio de Kyora (el reactor, los paneles de las dos columnas y el mapa de la
familia; ver docs/design/designSystem.md), las ventanas
emergentes (el buscador con las notas, y la de música, wifi, Bluetooth, configuración y calendario) y las escuadras de
las ventanas, y los conecta con el núcleo. No hay marco: las ventanas usan toda la pantalla."""
import logging
import os
import threading
import time
from dataclasses import replace

from PySide6.QtCore import QObject, QPoint, QTimer, QUrl, Signal, Slot
from PySide6.QtGui import QDesktopServices
from PySide6.QtWidgets import QApplication, QToolTip, QWidget

from kyora import config as config_module
from kyora.core import deskMenu
from kyora.system.audioMeter import AudioMeter
from kyora.ui import fonts
from kyora.ui.accent import palette_from_path, wallpaper_palette
from kyora.ui.controlGrid import GridOverlay
from kyora.ui.desknotice import DesktopNotice
from kyora.ui.deskOptions import DeskOptions
from kyora.ui.deskScene import DeskScene
from kyora.ui.deskSide import DeskSide
from kyora.ui.explorer import fileIcons
from kyora.ui.familyMap import FamilyMap
from kyora.ui.familyPanel import FamilyPanel
from kyora.ui.foldersPanel import FoldersPanel
from kyora.ui.frame import RingOverlay
from kyora.ui.hudPanel import FocusBoard
from kyora.ui.hudscreen import HudScreen
from kyora.ui.musicPanel import MusicPanel
from kyora.ui.popcard import CardWindow
from kyora.ui.powerscreen import PowerScreen
from kyora.ui.search import SearchPopout, _css
from kyora.ui.serverView import ServerView
from kyora.ui.switcher import WaitingStack
from kyora.ui.theme import THEME, Theme
from kyora.ui.transition import WindowTransition
from kyora.ui.wallpaperMode import WallpaperMode
from kyora.ui.win import ScreenMap, hwnd_of

log = logging.getLogger("kyora.ui")

SIGNAL_POLL_MS = 300  # deja que Python atienda Ctrl+C aunque Qt tenga el control (y es el latido de la interfaz)
STALL_MS = 150  # un latido que llega más tarde que esto: la interfaz estuvo trabada
STALL_LOG_SECONDS = 10
MUSIC_AFTER_MS = 4000  # las canciones del panel se piden cuando Kyora ya arrancó


class UiBridge(QObject):
    """Señales del núcleo a la interfaz. Se pueden emitir desde cualquier hilo: Qt las entrega en el suyo."""

    state_changed = Signal(object)
    search_open = Signal(str)  # con el modo: "" o "notes"
    server_toggle = Signal()  # Ctrl+Shift+C: el escritorio al frente, con el teclado en el panel del Server
    search_close = Signal()
    toast = Signal(str)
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
    page_toggle = Signal(str)  # un atajo abre o cierra una página (Ctrl+Alt+C: la configuración)
    control_desk = Signal(str, object)  # el móvil maneja el escritorio: ("open" | "act" | "close", datos)
    controlGrid = Signal(str, object)  # la cuadrícula del Control del móvil: ("open" | "hover" | "close", datos)
    music_result = Signal(object)
    chat_event = Signal(object)  # lo que pasa en el Server: archivos, estados y conexión
    family_event = Signal(object)  # el chat y el mapa de la familia (kyora/family/service.py)
    sections_changed = Signal(object)  # {sección: encendida}: se encendió o se apagó una (Configuración o el móvil)
    bluetooth_result = Signal(object)
    directory_event = Signal(object)
    desktops_overview = Signal(object)  # Win+Alt+↑/↓: los números de los escritorios
    transition_end = Signal()  # las apps ya están en su sitio
    slide = Signal(object)  # cambio de escritorio: {old, new, offset, done}
    wallpaperMode = Signal(object)  # Win+W: {images, folder, current}
    desktops_hide = Signal()  # al soltar Win+Alt
    wallpaper_changed = Signal(str)  # el carrusel puso un fondo: se recolorea Kyora
    palette_ready = Signal(object)  # (turno, colores) calculados en un hilo
    quit = Signal()

    def __init__(self):
        super().__init__()
        self.quit.connect(self._quit_app)  # método de un objeto del hilo de Qt: la señal llega en ese hilo
        self.before_quit = None  # before_quit(listo): lo que se hace antes de salir

    @Slot()
    def _quit_app(self):
        before, self.before_quit = self.before_quit, None
        if before is not None:
            before(self._exit_app)
        else:
            self._exit_app()

    def _exit_app(self):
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
    fileIcons.shared().set_color(theme.second)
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


def wifi_name(wifi):
    """La red a la que está conectada la PC ("" si no lo está), para la tarjeta de accesos del equipo."""
    wifi = wifi or {}
    return (wifi.get("ssid") or "Conectado") if wifi.get("connected") else ""


def build_ui(kyora, app, theme=THEME):
    """Crea las ventanas y las conecta; devuelve (puente, contorno, escritorio, buscador, selector de ventanas, otras
    ventanas propias)."""
    app.setQuitOnLastWindowClosed(False)
    if not fonts.ensure():  # las letras van dentro del paquete; sin ellas Qt usa Segoe UI
        log.warning("No se cargaron las letras de Kyora")
    app.setFont(fonts.text(theme))
    desk_cfg = kyora.cfg.get("desk") or {}
    theme = replace(theme, desk_style=desk_cfg.get("style") or theme.desk_style)
    base_theme = theme
    hud_style = theme.desk_style == "hud"
    # con el fondo HUD el acento es fijo; con el fondo de pantalla, sus colores (sin él, los del tema por defecto)
    colors = None if hud_style else wallpaper_palette()
    theme = base_theme.for_desk(colors)
    if colors:
        log.info("Colores tomados del fondo de pantalla (acento %s)", colors.get("accent"))
    app.setStyleSheet(_app_style(theme))
    screen_map = ScreenMap(app.primaryScreen())
    kyora.cfg["insets"] = tuple(screen_map.to_physical(v) for v in theme.insets())

    bridge = UiBridge()

    def call(action, **payload):  # acciones rápidas del núcleo, en el hilo de Qt (SQLite, una carpeta…)
        return kyora.registry.invoke(action, payload)

    def children(path):
        result = call("files.children", path=path)
        return result["data"] if result["ok"] else []

    ring = RingOverlay(theme, screen_map)
    guard = kyora.taskbar.keep_hidden if kyora.cfg.get("hide_taskbar") else None
    # el escritorio de Kyora, siempre puesto detrás de las ventanas, y la ventana emergente de sus páginas
    hud = HudScreen(theme, screen_map, kyora.invoke_async, guard)
    card = CardWindow(theme, screen_map, kyora.invoke_async, kyora.config_data)
    notice = DesktopNotice(theme, screen_map)  # los números al cambiar de escritorio
    grid = GridOverlay(theme, screen_map, kyora.manager.work_rect)  # la cuadrícula del móvil, en vivo en la PC
    search = SearchPopout(
        theme, screen_map,
        query=kyora.search_query,
        launch=lambda r, files=False: kyora.invoke_async("search.launch", kind=r["kind"], id=r["id"], files=files),
        close=lambda refocus: kyora.invoke_async("search.close", refocus=refocus),
        set_wallpaper=lambda path: kyora.invoke_async("wallpaper.set", path=path),
        children=children,
        call=call,
    )
    # ---------- el escritorio: el reactor en el centro y los paneles en las dos columnas ----------
    def open_page(page):
        """Una página de Kyora (Música, Configuración, el calendario…) en su ventana emergente."""
        hud.send_back()
        card.show_page(page)

    def desk_awake():
        """¿Se ve el escritorio? Al frente, o sin ventanas a la vista en este escritorio (el reactor solo se mueve así)."""
        manager = getattr(kyora, "manager", None)
        return hud.front or manager is None or not manager.visible_windows()

    def quick(key):
        """Un acceso: una página de Kyora, una parte de Windows o algo que abre el núcleo."""
        if key in ("config", "wifi", "bluetooth"):
            open_page(key)
        elif key == "calendar":
            open_page("clock")
        elif key == "desk":  # las secciones y las apps destacadas
            open_page("config")
            card.config.show_desk()
        elif key == "map":
            hud.bring_front()
            family_map.toggle()
        else:
            hud.send_back()
            if key in ("photos", "tasks", "drives"):
                kyora.invoke_async("system.open", key=key)
            elif key == "search":
                kyora.invoke_async("search.toggle")
            elif key == "wallpaper":
                kyora.invoke_async("wallpaper.mode")
            elif key == "power":
                kyora.invoke_async("power.menu")

    def act(key):
        """Lo que se pulsó en el escritorio: «open:music», «action:wifi», «app:…», «server:images»…"""
        kind, _, name = key.partition(":")
        if kind == "action":
            quick(name)
        elif kind == "app":  # una app destacada del reactor: se abre (y el escritorio se va detrás)
            hud.send_back()
            kyora.invoke_async("search.launch", kind="app", id=name)
        elif kind == "server":
            wake_server(name)
        elif name == "music":
            open_page("music")
        elif name == "notes":
            hud.send_back()
            kyora.invoke_async("search.open_mode", mode="notes")

    def wake_server(category=""):
        """El escritorio al frente y el teclado en el panel del Server (con una de sus categorías)."""
        hud.bring_front()
        server.wake()
        if category:
            server.choose_category(category)

    def launch(path):  # una carpeta o un archivo, con lo que Windows tenga puesto
        hud.send_back()
        kyora.invoke_async("search.launch", kind="path", id=path)

    meter = AudioMeter(active=lambda: scene.watched)  # mide el audio solo mientras se ve el reactor
    scene = DeskScene(theme, hud, call, act=act, awake=desk_awake, audio=meter)
    side = DeskSide(theme, hud, act, lambda level, muted: kyora.invoke_async("audio.set", level=level, muted=muted), hud.now)
    server = ServerView(theme, hud, call, in_sight=desk_awake, step_back=hud.send_back)
    folders = FoldersPanel(theme, hud, call, launch)
    music = MusicPanel(theme, hud, kyora.invoke_async, card.music, act,
                       remember=lambda playlist: kyora.invoke_async("desk.remember", playlist=playlist),
                       playlist=desk_cfg.get("playlist"))
    family = FamilyPanel(theme, hud, call, open_map=lambda member="": family_map.toggle(member), launch=launch,
                         in_sight=desk_awake, step_back=hud.send_back)
    family_map = FamilyMap(theme, hud, os.path.join(config_module.data_dir(), "mapa"),
                           lambda url: QDesktopServices.openUrl(QUrl(url)))
    panels = {"server": server, "files": folders, "music": music, "chat": family}  # sección -> su panel
    hud.attach_layer(scene)
    board = FocusBoard(scene.set_focus)  # el holograma del reactor sigue a lo último que se mira
    for panel in (side, folders, music, family, server, family_map):  # las teclas van primero al último
        hud.attach_side(panel)
        board.follow(panel)
    family.people_changed.connect(family_map.set_people)

    # Configuración › Escritorio: las secciones y las apps de la lista del reactor
    options = DeskOptions(theme, card.config, call)
    card.config.set_desk(options)

    def apps_changed(items):
        scene.set_fact("apps", list(items))

    def sections_changed(current):
        for key, panel in panels.items():
            panel.set_on(bool(current.get(key, True)))
        if not family.on:
            family_map.close_map()

    options.changed.connect(apps_changed)
    bridge.sections_changed.connect(sections_changed)
    apps_changed(call("apps.featured").get("data") or [])
    sections_changed(call("config.sections").get("data") or {})
    meter.start()
    app.aboutToQuit.connect(meter.stop)
    scene.load_state()
    server.refresh_data()
    folders.load()
    scene.set_fact("now", hud.now())
    hud.minute_changed.connect(lambda: scene.set_fact("now", hud.now()))
    hud.minute_changed.connect(side.minute)
    QTimer.singleShot(MUSIC_AFTER_MS, music.load)
    QTimer.singleShot(MUSIC_AFTER_MS, lambda: kyora.invoke_async("bluetooth.status"))
    switcher = WaitingStack(
        theme, screen_map,
        items=kyora.switcher_items,
        thumb=kyora.manager.thumbnail,
        invoke=kyora.invoke_async,
    )
    bridge.music_panel.connect(lambda: card.toggle("music"))
    bridge.hud_toggle.connect(hud.toggle)
    power = PowerScreen(theme, screen_map, kyora.invoke_async)
    wallpapers = WallpaperMode(theme, screen_map, kyora.invoke_async, lambda path: bridge.wallpaper_changed.emit(path))
    bridge.page_open.connect(card.show_page)
    bridge.page_toggle.connect(card.toggle)
    bridge.music_result.connect(card.music.on_result)
    bridge.music_result.connect(music.on_result)
    card.music.playing_changed.connect(lambda now: scene.set_fact("playing", (now or {}).get("title") or ""))
    bridge.state_changed.connect(card.wifi.on_state)
    bridge.state_changed.connect(lambda state: scene.set_fact("wifi", wifi_name((state or {}).get("wifi"))))
    bridge.state_changed.connect(lambda state: side.set_wifi(wifi_name((state or {}).get("wifi"))))
    bridge.wifi_result.connect(card.wifi.on_result)
    bridge.bluetooth_result.connect(card.bluetooth.on_result)
    bridge.bluetooth_result.connect(side.set_bluetooth)
    bridge.devices_changed.connect(lambda data: scene.set_fact("devices", dict(data or {})))
    bridge.devices_changed.connect(side.set_devices)
    bridge.weather_changed.connect(lambda data: scene.set_fact("weather", data))
    # las ventanas fantasma: se acomodan primero y las apps se colocan debajo
    transition = WindowTransition(theme, screen_map, hud.snapshot)
    bridge.transition_end.connect(transition.finish)
    bridge.slide.connect(transition.slide)  # el cambio de escritorio desliza la pantalla
    bridge.slide.connect(lambda _: QTimer.singleShot(0, lambda: notice.raise_() if notice.shown else None))
    transition.slid.connect(notice.follow)  # la luz del aviso se mueve con el deslizamiento, en tiempo real
    bridge.switcher_toggle.connect(switcher.toggle)
    bridge.desktops_overview.connect(notice.peek)
    bridge.controlGrid.connect(grid.on_step)

    def on_desk(step, data):
        """El móvil va a una parte del escritorio, pulsa un botón o lo manda atrás."""
        if step == "open":
            hud.bring_front()
            where = deskMenu.target(int(data["level"]), str(data.get("card") or ""))
            if where:
                act(where)
        elif step == "act":
            act(str(data["key"]))
        elif step == "close":
            hud.send_back()

    bridge.control_desk.connect(on_desk)

    # ---------- una sola ventana emergente a la vez ----------
    def close_search():
        kyora.invoke_async("search.close", refocus=False)

    def close_popups():
        card.close_card(refocus=False)
        close_search()

    def card_visibility(on):
        if on:
            close_search()

    def empty_click():
        close_popups()
        family_map.close_map()
        server.clear_selection()  # un clic en vacío suelta el archivo elegido

    card.visibility.connect(card_visibility)
    hud.empty_clicked.connect(empty_click)
    bridge.server_toggle.connect(wake_server)
    bridge.search_open.connect(lambda mode: card.close_card(refocus=False))
    bridge.search_open.connect(search.open)
    bridge.search_close.connect(search.close_popout)
    bridge.power_toggle.connect(power.toggle)
    bridge.wallpaperMode.connect(wallpapers.open)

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
    bridge.chat_event.connect(server.on_event)  # el Server: archivos nuevos, estados y conexión
    bridge.chat_event.connect(scene.on_event)  # el escritorio: la conexión y lo que ocupa la nube
    bridge.family_event.connect(family.on_event)
    server.notify.connect(toast)
    family.notify.connect(toast)
    search.notify.connect(toast)
    bridge.focus_target.connect(ring.set_focus_target)

    # colores en marcha: el carrusel de fondos pone un fondo -> se sacan sus colores en un hilo -> se aplican
    roots = [ring, hud, card, notice, grid, search, switcher, transition, power, wallpapers]  # los paneles van dentro de hud
    turn = {"n": 0}  # solo vale la última petición (varias flechas seguidas)

    def wallpaper_changed(path):
        turn["n"] += 1
        n = turn["n"]
        threading.Thread(target=lambda: bridge.palette_ready.emit((n, palette_from_path(path))), daemon=True,
                         name="kyora-palette").start()

    def palette_ready(item):
        n, colors = item
        if n == turn["n"] and colors and not hud_style:  # con el fondo HUD los colores no cambian
            apply_theme(app, roots, base_theme.with_palette(colors))
            transition.refresh_wallpaper()  # el fondo nítido de las pantallas de arrastre, por si cambió
            hud.refresh_wallpaper()

    bridge.wallpaper_changed.connect(wallpaper_changed)
    bridge.wallpaper_changed.connect(lambda _: hud.refresh_wallpaper())
    hud.show_desktop()
    bridge.palette_ready.connect(palette_ready)
    kyora.ui = bridge
    return bridge, ring, hud, search, switcher, (transition, card, notice, grid, power, wallpapers)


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
