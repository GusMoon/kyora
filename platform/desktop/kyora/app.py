"""Arranque de Kyora: junta la interfaz (Qt), el gestor de ventanas, los atajos y las acciones.

La interfaz vive en el hilo principal (Qt). Los hilos de Windows (avisos, atajos, wifi...) le hablan
solo con señales de `UiBridge`, que Qt entrega en el hilo principal.
"""
import argparse
import atexit
import ctypes
import logging
import logging.handlers
import os
import queue
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import unicodedata
from pathlib import Path

import pythoncom
import pywintypes
import win32api
import win32event
import winerror

from kyora import config as config_module
from kyora.chat.service import ChatService
from kyora.control import protocol as control_protocol
from kyora.control.context import Watcher
from kyora.control.server import DEFAULT_PORT as CONTROL_PORT
from kyora.control.server import ControlServer, load_key
from kyora.control.typing import Typer
from kyora.core import deskMenu
from kyora.core import sections as sections_module
from kyora.core.actions import ActionError, ActionRegistry
from kyora.core.commands import (
    KYORA_OPTIONS,
    config_data,
)
from kyora.core.hotkeyEdit import normalize as normalize_combo
from kyora.directory.service import DirectoryService
from kyora.family.service import FamilyService
from kyora.music.service import MusicService
from kyora.music.sync import MusicSync
from kyora.notes.service import NotesService
from kyora.search import folders, web
from kyora.search.apps import AppIndex, score
from kyora.search.filesIndex import FileIndex, default_roots
from kyora.system import (
    audio,
    bluetooth,
    browsers,
    display,
    launch,
    shell,
    snap,
    stats,
    wallpaper,
    weather,
    wifi,
    wlan,
)
from kyora.system.events import EVENT_MOVESIZEEND, EVENT_MOVESIZESTART, EventHook
from kyora.system.hotkeys import Hotkeys, split_bindings
from kyora.system.keys import KeyHookProcess
from kyora.system.win32 import Taskbar, Win32System, make_dpi_aware
from kyora.wm.manager import WindowManager

log = logging.getLogger("kyora")

SYNC_DEBOUNCE = 0.12
PUSH_DEBOUNCE = 0.05
WIFI_INTERVAL = 30
TASKBAR_INTERVAL = 0.2  # Explorer la muestra con la tecla Windows: se vuelve a ocultar enseguida

RING_INTERVAL = 0.04  # cada cuánto se mira qué ventana tiene el foco para rodearla
RING_IDLE_INTERVAL = 0.15  # lo mismo cuando lleva un rato sin cambiar nada
RING_QUIET_AFTER = 1.0  # segundos sin cambios para pasar al intervalo lento
TRANSITION_WAIT = 0.7  # lo máximo que se espera a que las ventanas fantasma lleguen a su hueco
WINDOWS_CACHE_SECONDS = 1.0  # el buscador reutiliza la lista de ventanas mientras se escribe
SEARCH_RESULTS = 6
MIXED_FOLDERS = 3  # sin prefijo, las carpetas y archivos que se suman a las ventanas y apps
MIXED_FILES = 4
MIXED_PATHS = MIXED_FOLDERS + MIXED_FILES
RESTART_WAIT = 15  # segundos que una Kyora nueva (--restart) espera a que se cierre la anterior
DEVICES_INTERVAL = 2  # segundos entre lecturas de CPU, RAM y volumen
DISK_EVERY = 30  # el disco, cada tantas lecturas (1 minuto)
BRIGHTNESS_EVERY = 5  # el brillo (WMI, más lento), cada tantas lecturas
WEATHER_INTERVAL = 30 * 60
WEATHER_RETRY = 5 * 60


def setup_logging():
    handler = logging.handlers.RotatingFileHandler(
        config_module.data_dir() / "kyora.log", maxBytes=500_000, backupCount=2, encoding="utf-8"
    )
    handlers = [handler]
    if sys.stderr:  # con pythonw (sin consola) no hay salida de error: solo se escribe el archivo
        handlers.append(logging.StreamHandler())
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s", handlers=handlers)


def _volume(state):
    return {"volume": state["level"], "muted": state["muted"]}


def _as_tuple(rect):
    return (rect.left, rect.top, rect.right, rect.bottom) if rect else None


# los ajustes que la interfaz puede cambiar: el modo ligero (en configuración)
OPTIONS = ("light_mode",)
# las ventanas de Kyora sin atajo: salen en el buscador al escribir su nombre (o el principio de una de sus palabras)
PAGES = (("wifi", "Wi-Fi", "Redes cercanas", ("wifi", "wi-fi", "red", "internet")),
         ("bluetooth", "Bluetooth", "Encender y ver tus dispositivos", ("bluetooth",)),
         ("config", "Configuración", "Atajos, ejecutables, fondos y rendimiento", ("configuracion", "ajustes")),
         ("clock", "Calendario", "La fecha y el mes", ("calendario", "fecha")),
         ("server", "Server", "Mostrar u ocultar tus archivos en el escritorio", ("server", "servidor", "archivos")))


def _plain(text):
    """En minúsculas y sin acentos."""
    return "".join(c for c in unicodedata.normalize("NFD", text.lower()) if unicodedata.category(c) != "Mn")


def _page_rows(text):
    """Las páginas de Kyora cuyo nombre empieza por lo escrito (dos letras como poco)."""
    typed = _plain(text.strip())
    if len(typed) < 2:
        return []
    return [{"kind": "page", "id": key, "name": name, "detail": detail, "exe": "", "hwnd": 0}
            for key, name, detail, words in PAGES if any(word.startswith(typed) for word in words)]


class Kyora:
    def __init__(self, cfg):
        self.cfg = cfg
        self.system = Win32System(cfg)
        self.taskbar = Taskbar()
        self.manager = WindowManager(self.system, cfg, notify=self._request_push)
        self.system.transition_done = self._transition_done
        self.system.slide = self._slide
        self.index = AppIndex()
        self.files = FileIndex(lambda: default_roots(folders.drives))  # "/carpeta" y "@archivo" del buscador
        self.registry = ActionRegistry()
        self.registry.gate = self.section_off
        self.ui = None  # UiBridge: se crea al arrancar la interfaz
        self.hook = None
        self.hotkeys = None
        self.winkey = None
        self.wifi = dict(wifi.OFF)
        self.search_open = False
        self._search_mode = ""  # "" o "notes": cómo se abrió el buscador
        self.devices = {}  # CPU, RAM, disco, volumen y brillo: lo que muestra la barra
        self._device_jobs = queue.Queue()  # cambios de volumen y brillo: los hace el hilo de dispositivos (COM)
        self._net = stats.NetRate()  # lo que baja y sube la red, para la pieza de diagnóstico del escritorio
        self._history = stats.History()  # CPU y RAM de los últimos minutos, para la gráfica de Sistema
        self._moving = 0  # ventana que el usuario está arrastrando o redimensionando
        self._ui_lock = threading.Lock()
        self._stop = threading.Event()
        self._sync_needed = threading.Event()
        self._ring_wake = threading.Event()  # un aviso de Windows: el contorno mira ya, sin esperar su turno
        self._windows_cache = (0.0, [])  # (cuándo, lista de ventanas) para el buscador
        self._push_needed = threading.Event()
        self._down = False
        self._down_lock = threading.Lock()
        self._wallpaper_lock = threading.Lock()
        self.directory = DirectoryService(
            config_module.data_dir(), lambda event: self._emit("directory_event", event),
            shell.known_folder, shell.recycle, shell.open_with,
        )
        self.notes = NotesService(shell.known_folder("documents"), shell.recycle)
        # «Descargar» ya no guarda en la carpeta Música: baja a una carpeta temporal y lo manda a quien elijas
        self.music = MusicService(
            config_module.data_dir(), Path(tempfile.gettempdir()) / "Kyora" / "music",
            lambda: self.cfg.get("music"), lambda result: self._emit("music_result", result),
        )
        self.chat = ChatService(config_module.data_dir(), lambda event: self._emit("chat_event", event),
                                lambda: self.cfg.get("chat"))
        # lo que se baja en Música sube solo a tu cuenta de Supabase, y la app del móvil lo ve (con la sesión del chat)
        self.music_sync = MusicSync(config_module.data_dir(), self.chat, lambda result: self._emit("music_result", result),
                                    lambda: self.cfg.get("music"))
        # el chat y el mapa de la familia (HERA), con la misma sesión y en una conexión aparte
        self.family = FamilyService(config_module.data_dir(), self.chat.client_ready,
                                    lambda event: self._emit("family_event", event), enabled=lambda: self.sections()["chat"])
        self.music.on_done = self.music_sync.enqueue
        self.music.can_send = self.music_sync.enabled
        self.music.uploaded = self.music_sync.is_uploaded
        self.music.fetch_recipients = self.music_sync.recipients
        self.music_sync.on_sent = self.music.mark_sent
        self.music_sync.on_failed = self.music.mark_failed
        # el Control del móvil: maneja esta PC por la red local; el latido le dice al móvil dónde está
        typer = Typer()
        self.context = Watcher(self.manager.sys, typer)  # lee la ventana de delante para que el móvil se adapte
        self.control = ControlServer(
            control_protocol.Source(self.registry.invoke, typer, self.manager.desktop_windows, self._control_devices,
                                    self._control_apps, self._control_launch, context=self.context,
                                    grid=self._control_grid, desk=self._control_desk, levels=self._control_levels),
            load_key(config_module.data_dir()), port=int(cfg.get("control_port") or CONTROL_PORT),
        )
        self.chat.beat_lan = self.control.lan_info
        self._register_actions()

    # ---------- acciones ----------

    def _register_actions(self):
        r, m = self.registry, self.manager
        r.register("state.get", self.get_state)
        r.register("wm.focus", lambda dir: m.focus_dir(dir))
        r.register("wm.focus_next", m.focus_next)
        r.register("wm.maximize", m.maximize_toggle)  # Ctrl+Shift+Enter
        r.register("wm.minimize", m.minimize_focused)  # Ctrl+Shift+D
        r.register("wm.close", m.close_focused, destructive=True)
        r.register("wm.activate", lambda hwnd: m.activate(hwnd))
        r.register("wm.close_window", lambda hwnd: m.close_window(hwnd), destructive=True)
        r.register("wm.close_all", self.close_all, destructive=True)
        r.register("wm.refocus", m.refocus)
        r.register("switcher.toggle", self.toggle_switcher)
        r.register("switcher.pick", self.switcher_pick)
        r.register("wm.send_to_desktop", lambda index: m.send_to_desktop(index))
        r.register("wm.minimize_window", lambda hwnd: m.minimize_window(hwnd))
        r.register("wm.move_window", lambda hwnd, index: m.move_window(hwnd, index))
        r.register("wm.place_window", lambda hwnd, where: m.place_window(hwnd, where))
        r.register("wm.place_rect", lambda hwnd, x, y, w, h: m.place_rect(hwnd, x, y, w, h))
        r.register("desktop.switch", self.desktop_switch)
        r.register("desktop.step", self.desktop_step)
        r.register("desktop.overview_hide", lambda: self._emit("desktops_hide"))
        r.register("desktop.create", self.desktop_create)
        r.register("desktop.rename", lambda index, name: m.desktop_rename(index, name))
        r.register("desktop.close", lambda index: m.desktop_close(index))
        r.register("desktop.close_current", lambda: m.desktop_close(m.active))
        r.register("power.menu", self.toggle_power)
        r.register("system.shutdown", lambda: self.power_off(restart=False), destructive=True)
        r.register("system.restart", lambda: self.power_off(restart=True), destructive=True)
        r.register("system.sleep", self.sleep)
        r.register("app.restart", self.restart)
        self.directory.register(r)
        self.notes.register(r)
        self.music.register(r)
        self.chat.register(r)
        self.family.register(r)
        r.register("music.panel", lambda: self._emit("music_panel"))
        r.register("page.toggle", lambda name="config": self._emit("page_toggle", str(name)))  # Ctrl+Alt+C
        r.register("hud.toggle", lambda: self._emit("hud_toggle"))
        r.register("bluetooth.status", self.bluetooth_status)
        r.register("bluetooth.set", self.bluetooth_set)
        r.register("wifi.networks", self.wifi_networks)
        r.register("wifi.connect", self.wifi_connect)
        r.register("wifi.disconnect", self.wifi_disconnect)
        r.register("audio.set", self.set_audio)
        r.register("display.set_brightness", self.set_brightness)
        r.register("system.stats", lambda: dict(self.devices))
        r.register("app.run_script", self.run_script)
        r.register("search.open", self.open_search)
        r.register("search.close", self.close_search)
        r.register("search.toggle", self.toggle_search)
        r.register("search.open_mode", self.open_mode)  # Ctrl+Shift+N (notas) y Ctrl+Shift+C (el Server)
        r.register("server.toggle", self.toggle_server)
        r.register("search.query", self.search_query)
        r.register("search.launch", self.search_launch)
        r.register("wallpaper.set", self.set_wallpaper)
        r.register("wallpaper.mode", self.wallpaperMode)  # Win+W
        r.register("files.children", self.files_children)
        r.register("files.roots", self.files_roots)

        r.register("app.release", self.release, destructive=True)
        r.register("app.quit", self.quit)
        r.register("config.set_hotkeys", self.set_hotkeys)
        r.register("config.reset_hotkeys", self.reset_hotkeys)
        r.register("config.set_option", self.set_option)
        r.register("config.sections", self.sections)
        r.register("apps.featured", self.featured_apps)
        r.register("desk.remember", self.remember_desk)
        r.register("system.open", launch.open_part)
        r.register("apps.search", self.search_apps)
        r.register("apps.feature", self.feature_app)
        r.register("apps.unfeature", self.unfeature_app)
        r.register("config.set_section", self.set_section)
        r.register("config.set_web_shortcuts", self.set_web_shortcuts)
        r.register("config.set_default_browser", self.set_default_browser)

    def invoke_async(self, action, **payload):
        """Lo usan los botones de la interfaz: la acción corre fuera del hilo de Qt para no congelarla."""

        def run():
            result = self.registry.invoke(action, payload)
            if not result["ok"]:
                log.warning("Acción %s: %s", action, result["error"]["message"])
                self._emit("toast", result["error"]["message"])

        threading.Thread(target=run, daemon=True, name="kyora-action").start()

    def _emit(self, name, *args):
        if self.ui is not None:
            getattr(self.ui, name).emit(*args)

    def _transition_done(self):
        self._emit("transition_end")

    def _slide(self, payload):
        """Desliza lo que hay en pantalla al escritorio de al lado (ver ui/transition.py) y espera a que llegue; las
        ventanas del escritorio nuevo se muestran después, debajo. False si no hay interfaz o tardó demasiado."""
        if self.ui is None:
            return False
        done = threading.Event()
        self._emit("slide", {**payload, "done": done})
        return done.wait(TRANSITION_WAIT)

    def get_state(self):
        state = self.manager.snapshot()
        state.update(
            wifi=self.wifi,
            search_open=self.search_open,
            indexing=not self.index.ready.is_set(),
            hotkey_failures=self.hotkeys.failed if self.hotkeys else [],
        )
        return state

    def desktop_step(self, delta):
        """Ctrl+Shift+RePág/AvPág: va al escritorio de al lado. Los números salen antes de que la pantalla se deslice, para que se
        vean mientras tanto."""
        target = self.manager.active + delta
        if 0 <= target < len(self.manager.desktops):
            self._emit("desktops_overview", self.desktops_overview(target))
        self.manager.desktop_step(delta)

    def desktop_switch(self, index):
        index = int(index)
        if 0 <= index < len(self.manager.desktops) and index != self.manager.active:
            self._emit("desktops_overview", self.desktops_overview(index))
        self.manager.desktop_switch(index)

    def desktop_create(self):
        """Ctrl+Shift+E: un escritorio nuevo (y se va a él); sus números salen mientras la pantalla se desliza."""
        count = len(self.manager.desktops)
        self._emit("desktops_overview", [{"index": i, "active": i == count} for i in range(count + 1)])
        return self.manager.desktop_create()

    def desktops_overview(self, active=None):
        """[{index, active}] de cada escritorio, para sus números (con `active`, como quedarán tras el cambio)."""
        rows = self.manager.snapshot()["desktops"]
        return [{"index": d["index"], "active": (d["index"] == active) if active is not None else d["active"]}
                for d in rows]

    def close_all(self):
        """Cierra todas las ventanas de todos los escritorios (Ctrl+Shift+Alt+X)."""
        return self.manager.close_all()

    # ---------- wifi: las respuestas llegan a la interfaz con la señal wifi_result ----------

    def wifi_networks(self, scan=True):
        try:
            if scan:
                wlan.scan()
            result = {"kind": "networks", "networks": wlan.networks()}
        except wlan.LocationDenied:
            result = {"kind": "networks", "networks": [], "location": True,
                      "error": "Windows solo deja ver las redes si las apps de escritorio pueden usar la ubicación"}
        except OSError as err:
            result = {"kind": "networks", "networks": [], "error": str(err)}
        self._emit("wifi_result", result)

    def wifi_connect(self, ssid, password=None):
        try:
            state = wlan.connect(ssid, password or None)
            result = {"kind": "connect", "ok": True, "ssid": ssid, "message": f"Conectado a {ssid}"}
            self.wifi = state
        except (OSError, ValueError) as err:
            result = {"kind": "connect", "ok": False, "ssid": ssid, "message": str(err)}
        self._emit("wifi_result", result)
        self._request_push()
        self.wifi_networks(scan=False)

    def wifi_disconnect(self):
        wlan.disconnect()
        self.wifi = wifi.status()
        self._request_push()
        self.wifi_networks(scan=False)

    # ---------- Bluetooth: la respuesta llega a la interfaz con la señal bluetooth_result ----------

    def bluetooth_status(self):
        try:
            self._emit("bluetooth_result", bluetooth.status())
        except OSError as err:
            self._emit("bluetooth_result", {"available": False, "on": False, "devices": [], "error": str(err)})

    def bluetooth_set(self, on):
        try:
            self._emit("bluetooth_result", bluetooth.set_radio(bool(on)))
        except OSError as err:
            self._emit("toast", str(err))
            self.bluetooth_status()

    # ---------- datos del equipo: CPU, RAM, disco, volumen, brillo y clima ----------

    def set_audio(self, level=None, muted=None, delta=None):
        """Volumen 0-100 (`level`, o `delta` sobre el actual) y/o silencio. Lo aplica el hilo de dispositivos."""
        self._device_jobs.put(("audio", level, muted, delta))

    def set_brightness(self, level=None, delta=None):
        if self.devices.get("brightness") is None:
            raise ActionError("no_brightness", "Esta pantalla no deja cambiar el brillo")
        self._device_jobs.put(("brightness", level, None, delta))

    def _device_job(self, job):
        kind, level, muted, delta = job
        if kind == "audio":
            if delta is not None:
                level = self.devices.get("volume", 0) + delta
            self.devices.update(_volume(audio.set_volume(level=level, muted=muted)))
        else:
            if delta is not None:
                level = (self.devices.get("brightness") or 0) + delta
            self.devices["brightness"] = display.set_brightness(level)

    def _devices_loop(self):
        """Lee el equipo cada pocos segundos y aplica los cambios pedidos. Es el único hilo que usa COM para esto."""
        pythoncom.CoInitialize()
        tick = 0
        while not self._stop.is_set():
            try:
                job = self._device_jobs.get(timeout=DEVICES_INTERVAL)
            except queue.Empty:
                job = None
            if self._stop.is_set():
                return
            before = dict(self.devices)
            try:
                if job:
                    self._device_job(job)
                else:
                    usage = stats.usage(disk=tick % DISK_EVERY == 0)
                    usage.update(self._net.read())
                    self._history.add(usage)
                    self.devices.update(usage, history=self._history.as_dict())
                    self.devices.update(_volume(audio.get()))
                    if tick % BRIGHTNESS_EVERY == 0:
                        self.devices["brightness"] = display.get()
                    tick += 1
            except (OSError, ValueError, pywintypes.com_error) as err:
                log.warning("Lectura del equipo: %s", err)
                if job:
                    self._emit("toast", f"No se pudo cambiar: {err}")
            if self.devices != before:
                self._emit("devices_changed", dict(self.devices))

    def _weather_loop(self):
        city = (self.cfg.get("weather") or {}).get("city", "").strip()  # vacía: se usa la ubicación de la IP
        cache = config_module.data_dir() / "weather.json"
        while not self._stop.is_set():
            try:
                self._emit("weather_changed", weather.current(city, cache))
                wait = WEATHER_INTERVAL
            except (OSError, LookupError, ValueError) as err:  # sin red, ciudad desconocida o respuesta rara
                log.warning("Clima: %s", err)
                if not city and isinstance(err, LookupError):
                    text = 'No se pudo saber dónde estás: pon tu ciudad en config.json ("weather": {"city": "…"})'
                else:
                    text = f"Sin clima: {err}"
                self._emit("weather_changed", {"error": text})
                wait = WEATHER_RETRY
            self._stop.wait(wait)

    # ---------- energía y la propia Kyora ----------

    def toggle_power(self):
        self._emit("power_toggle")

    def power_off(self, restart):
        """Devuelve todo a Windows (así los avisos de "¿guardar?" se ven) y apaga o reinicia el equipo."""
        self.shutdown()
        subprocess.Popen(["shutdown", "/r" if restart else "/s", "/t", "0"], creationflags=launch.CREATE_NO_WINDOW)
        self._emit("quit")

    @staticmethod
    def sleep():
        ctypes.windll.powrprof.SetSuspendState(False, False, False)  # vuelve cuando el equipo despierta

    def restart(self):
        launch.relaunch()  # la nueva espera a que esta suelte el mutex
        self.release()

    def run_script(self, name):
        if name not in launch.SCRIPTS:
            raise ActionError("unknown_script", f"No existe el script {name}")
        if launch.closes_kyora(name):
            self.shutdown()
            launch.run_script(name)
            self._emit("quit")
        else:
            launch.run_script(name)

    # ---------- búsqueda ----------

    def open_mode(self, mode=""):
        """Ctrl+Shift+N abre (o cierra) las notas en el buscador; Ctrl+Shift+C, la vista del Server ("chat" es su nombre
        de antes)."""
        if mode in ("server", "chat"):
            self.toggle_server()
        else:
            self.toggle_search(mode)

    def toggle_server(self):
        """Ctrl+Shift+C: trae el escritorio al frente y deja el teclado en el panel del Server."""
        self.close_search(refocus=False)
        self._emit("server_toggle")

    def open_search(self, mode=""):
        """Abre el buscador; con `mode` ("notes", de Ctrl+Shift+N) se abre directamente en las notas."""
        with self._ui_lock:
            if self.search_open and mode == self._search_mode:
                return
            self.search_open = True
            self._search_mode = mode
        self._emit("search_open", mode)
        self._request_push()

    def close_search(self, refocus=True):
        with self._ui_lock:
            if not self.search_open:
                return
            self.search_open = False
            self._search_mode = ""
        self._emit("search_close")
        if refocus:
            self.manager.refocus()
        self._request_push()

    def toggle_search(self, mode=""):
        """Ctrl+Shift+Espacio o N: abre el buscador o las notas; el mismo atajo otra vez lo cierra."""
        if self.search_open and mode == self._search_mode:
            self.close_search()
        else:
            self.open_search(mode)

    def config_data(self):
        """Lo que enseña la página de configuración (el botón de la barra de arriba): los atajos, por secciones o por su
        tecla principal, y los ejecutables."""
        data = config_data(self.cfg["hotkeys"])
        folder, images = folders.wallpapers(shell.known_folder)
        current = os.path.normcase(wallpaper.current())
        rows = [{"keys": os.path.basename(path), "text": path, "action": "wallpaper.set", "payload": {"path": path},
                 "current": os.path.normcase(path) == current} for path in images]
        data["wallpapers"] = [{"title": r"Imágenes\wallpapers", "info": folder, "rows": rows}] if rows else []
        data["options"] = [{"title": "Rendimiento", "info": "Para equipos con poca RAM; se aplica al momento.", "rows": [
            {"keys": "Modo ligero", "option": "light_mode", "value": bool(self.cfg.get("light_mode", True)),
             "text": "Sin la animación de las ventanas al cambiar de escritorio."}]}]
        data["web"] = {"shortcuts": list(self.cfg.get("web_shortcuts") or []), "browser": self._browser_exe(),
                       "chosen": self._chosen_browser(), "default": browsers.default_exe(),
                       "browsers": browsers.installed()}
        return data

    def _chosen_browser(self):
        """El navegador que eligió Gustavo, o "" si no eligió ninguno o ya no existe."""
        exe = (self.cfg.get("defaults") or {}).get("browser") or ""
        return exe if exe and os.path.isfile(exe) else ""

    def _browser_exe(self):
        """El navegador de las páginas web: el elegido o, si no, el predeterminado de Windows (da el icono y abre)."""
        return self._chosen_browser() or browsers.default_exe()

    def set_web_shortcuts(self, items):
        """Desde la configuración: guarda las páginas web del buscador (nombre y dirección)."""
        try:
            cleaned = web.clean(items)
        except ValueError as err:
            raise ActionError("bad_web", str(err)) from err
        self.cfg["web_shortcuts"] = cleaned
        config_module.save_option("web_shortcuts", cleaned)
        self._request_push()

    def set_default_browser(self, exe):
        """Desde la configuración: el navegador con el que se abren las páginas web ("" = el predeterminado de Windows)."""
        exe = (exe or "").strip()
        if exe and os.path.normcase(exe) not in {os.path.normcase(b["exe"]) for b in browsers.installed()}:
            raise ActionError("bad_browser", "Ese navegador no está instalado")
        defaults = {**(self.cfg.get("defaults") or {}), "browser": exe}
        self.cfg["defaults"] = defaults
        config_module.save_option("defaults", defaults)
        self._request_push()

    def set_option(self, key, value):
        """Desde la configuración: cambia un ajuste y lo guarda en config.json."""
        if key not in OPTIONS:
            raise ActionError("bad_option", f"Ajuste desconocido: {key}")
        self.cfg[key] = bool(value)
        config_module.save_option(key, bool(value))
        self._request_push()

    def sections(self):
        """{sección: encendida} de todas las secciones de Kyora (Configuración › Escritorio)."""
        return sections_module.normalized(self.cfg.get("sections"))

    # ---------- las apps destacadas del escritorio (ver ui/deskCore.py) ----------

    FEATURED_MAX = 12  # las filas de la lista de apps del escritorio (deskCore.SLOTS)

    def featured_apps(self):
        """[{id, name}] de las apps que el usuario puso en la lista del escritorio, en su orden."""
        items = (self.cfg.get("desk") or {}).get("apps") or []
        return [{"id": str(e["id"]), "name": str(e.get("name") or e["id"])} for e in items
                if isinstance(e, dict) and e.get("id")][:self.FEATURED_MAX]

    def remember_desk(self, playlist=None):
        """Lo último que se usó en el escritorio: la lista de música del panel."""
        desk = dict(self.cfg.get("desk") or {})
        if isinstance(playlist, dict) and playlist.get("id"):
            desk["playlist"] = {"id": str(playlist["id"]), "title": str(playlist.get("title") or "")}
        self.cfg["desk"] = desk
        config_module.save_option("desk", desk)
        return desk

    def _save_featured(self, items):
        desk = dict(self.cfg.get("desk") or {})
        desk["apps"] = items
        self.cfg["desk"] = desk
        config_module.save_option("desk", desk)
        return items

    def search_apps(self, query="", limit=8):
        """Las apps instaladas que se parecen a `query` (para elegir cuáles destacar)."""
        found = self.index.search(str(query), int(limit)) if str(query).strip() else []
        return [{"id": e["target"], "name": e["name"]} for e in found]

    def feature_app(self, id):
        """Pone una app instalada en la lista del escritorio (si cabe y no estaba)."""
        items = self.featured_apps()
        if any(e["id"] == id for e in items):
            return items
        entry = next((e for e in self.index.entries if e["target"] == id), None)
        if entry is None:
            raise ActionError("unknown_app", "Esa aplicación no está en el índice")
        if len(items) >= self.FEATURED_MAX:
            raise ActionError("full", f"La lista admite {self.FEATURED_MAX} apps: quita una antes")
        return self._save_featured(items + [{"id": entry["target"], "name": entry["name"]}])

    def unfeature_app(self, id):
        return self._save_featured([e for e in self.featured_apps() if e["id"] != id])

    def section_off(self, name, payload):
        """La sección apagada a la que pertenece la acción `name`, o "" (lo usa el registro de acciones)."""
        key = sections_module.section_of(name, payload)
        return key if key and not sections_module.is_on(self.cfg.get("sections"), key) else ""

    def set_section(self, key, on):
        """Enciende o apaga una sección de Kyora y lo guarda en config.json; apagada, no se abre, sus atajos no hacen nada
        y su servicio se detiene."""
        if key not in sections_module.SECTIONS:
            raise ActionError("bad_section", f"Sección desconocida: {key}")
        current = self.sections()
        current[key] = bool(on)
        self.cfg["sections"] = current
        config_module.save_option("sections", current)
        self._apply_sections(current)
        self._emit("sections_changed", current)
        self._request_push()
        return current

    def _apply_sections(self, current):
        """Lo que se detiene o se reanuda con las secciones: el servicio del Server y el Control del móvil."""
        if current["server"] or current["chat"]:
            self.chat.resume()
        else:
            self.chat.pause()
        if current["control"]:
            if not self.control.running and not self._stop.is_set():
                self.control.start()
        elif self.control.running:
            self.control.stop()

    def search_query(self, text="", mode=""):
        """Lo que enseña el buscador para `text`: con Ctrl+Shift+N ("notes"), las notas; si no, solo apps ("<"), solo carpetas ("/"), solo archivos ("@") o, sin prefijo, ventanas, apps,
        carpetas y archivos juntos."""
        text = (text or "").strip()
        if mode == "notes":
            return {"mode": "notes", "results": [], "indexing": False}
        if text.startswith("<"):  # solo aplicaciones
            rest = text[1:].strip()
            return {"results": self._app_rows(rest, SEARCH_RESULTS * 2) if rest else [],
                    "indexing": not self.index.ready.is_set()}
        if text == "/":  # la barra sola: el árbol con el acceso rápido y Equipos
            return {"mode": "tree", "results": [], "indexing": False, **self.files_roots()}
        if text.startswith(("/", "@")):
            only = "dir" if text[0] == "/" else "file"
            rows = [self._path_row(e) for e in self.files.search(text[1:], only=only)]
            return {"results": rows, "indexing": not self.files.ready.is_set(), "indexing_text":
                    f"Indexando archivos… ({len(self.files)})"}
        windows = []
        for w in self._window_list():
            scores = [s for s in (score(text, w["app"]), score(text, w["title"])) if s is not None] if text else [0]
            if scores:
                windows.append((min(scores), w))
        windows.sort(key=lambda t: t[0])
        results = [
            {
                "kind": "window", "id": w["hwnd"], "name": w["app"], "exe": w["exe"], "hwnd": w["hwnd"],
                "detail": f"{w['title']} · escritorio {w['desktop']}",
            }
            for _, w in windows[: 3 if text else SEARCH_RESULTS]
        ]
        indexing = not self.index.ready.is_set()
        if text:
            results = _page_rows(text) + results
            results += self._web_rows(text)
            results += self._app_rows(text, SEARCH_RESULTS - len(results))
            found = self.files.search(text, limit=MIXED_PATHS * 6)  # un solo recorrido: carpetas y archivos a la vez
            dirs = [e for e in found if e["is_dir"]][:MIXED_FOLDERS]
            files = [e for e in found if not e["is_dir"]][:MIXED_FILES]
            results += [self._path_row(e) for e in dirs + files]
            indexing = indexing and not results  # si ya hay algo que enseñar, no se avisa de que se está indexando
        return {"results": results, "indexing": indexing}

    def _app_rows(self, text, limit):
        return [
            {
                "kind": "app", "id": a["target"], "name": a["name"], "detail": "Abrir aplicación",
                "exe": a["target"] if a["kind"] == "lnk" else rf"shell:AppsFolder\{a['target']}", "hwnd": 0,
            }
            for a in self.index.search(text, limit)
        ]

    def _web_rows(self, text):
        """Las páginas web guardadas cuyo nombre coincide; llevan el icono del navegador elegido."""
        exe = self._browser_exe()
        return [{"kind": "web", "id": w["url"], "name": w["name"], "detail": w["url"], "exe": exe, "hwnd": 0}
                for w in web.search(self.cfg.get("web_shortcuts"), text)]

    def _window_list(self):
        """Las ventanas para el buscador. Se reutilizan un momento: al escribir, cada letra no vuelve a pedir el
        título de todas a Windows ni espera al candado del gestor."""
        stamp, windows = getattr(self, "_windows_cache", (0.0, []))
        now = time.monotonic()
        if now - stamp > WINDOWS_CACHE_SECONDS:
            fresh = self.manager.window_list(blocking=False)  # si el gestor está acomodando ventanas, sirve la anterior
            if fresh is not None:
                windows = fresh
                self._windows_cache = (now, windows)
        return windows

    @staticmethod
    def _path_row(entry):
        if entry.get("computer"):
            detail = ""
        elif entry.get("drive"):
            detail = "Unidad"
            try:
                detail = f"Unidad · {folders.human_size(shutil.disk_usage(entry['path']).free)} libres"
            except OSError:
                pass
        elif entry["is_dir"]:
            detail = folders.short_path(os.path.dirname(entry["path"]))
        else:
            size = entry.get("size")
            if size is None:
                try:
                    size = os.path.getsize(entry["path"])
                except OSError:
                    size = 0
            detail = f"{folders.human_size(size)} · {folders.short_path(os.path.dirname(entry['path']))}"
        return {"kind": "path", "id": entry["path"], "name": entry["name"], "detail": detail, "hwnd": 0, "exe": "",
                "is_dir": entry["is_dir"], "drive": bool(entry.get("drive"))}

    def files_roots(self):
        """Las raíces del árbol de archivos (el de "/" y el del chat): {roots, expanded}. Documentos y Equipos salen abiertos."""
        rows = [self._path_row(e) for e in folders.tree_roots(shell.known_folder)]
        return {"roots": rows, "expanded": [r["id"] for r in rows if r["name"] in ("Documentos", "Equipos")]}

    def files_children(self, path):
        """Los hijos de una carpeta para el árbol de "/" (carpetas primero); de Equipos, las unidades."""
        if path == folders.THIS_PC:
            return [self._path_row(e) for e in folders.pc_entries()]
        if not os.path.isdir(path):
            raise ActionError("missing", "Esa carpeta ya no existe")
        return [self._path_row(e) for e in folders.listing(path)]

    def wallpaperMode(self):
        """Ctrl+Shift+W: la interfaz enseña solo los fondos y el escritorio (ver ui/wallpaperMode.py); ←/→ los prueban y
        Enter deja el elegido (con `wallpaper.set`)."""
        folder, images = folders.wallpapers(shell.known_folder)
        self._emit("wallpaperMode", {"images": images, "folder": folder, "current": wallpaper.current()})

    def set_wallpaper(self, path):
        """Pone el fondo de pantalla (">wallpaper"); la interfaz cambia sus colores al recibir el aviso."""
        with self._wallpaper_lock:  # varias flechas seguidas: los cambios van en orden
            try:
                wallpaper.set_wallpaper(path)
            except OSError as err:
                raise ActionError("wallpaper", f"No se pudo poner el fondo: {err}") from err
        self._emit("wallpaper_changed", path)

    def search_launch(self, kind, id, files=False):
        if kind == "window":
            self.close_search(refocus=False)
            self.manager.activate(int(id))
        elif kind == "app":
            entry = next((e for e in self.index.entries if e["target"] == id), None)
            if entry is None:
                raise ActionError("unknown_app", "Esa aplicación ya no está en el índice")
            self.close_search(refocus=False)
            self.index.launch(entry)
        elif kind == "path":  # un archivo se abre con su programa; una carpeta (Ctrl+Enter), en el Explorador
            self.close_search(refocus=False)
            self.directory.open(id)
        elif kind == "page" and id == "server":
            self.toggle_server()
        elif kind == "page":  # wifi, bluetooth, configuración o calendario: su ventana emergente
            self.close_search(refocus=False)
            self._emit("page_open", str(id))
        elif kind == "web":  # `id` es la dirección
            self.close_search(refocus=False)
            browsers.open_url(id, self._chosen_browser())
        elif kind == "config":
            _, _, action, payload = KYORA_OPTIONS[int(id)]
            self.close_search(refocus=False)
            self.invoke_async(action, **payload)
        else:
            raise ActionError("bad_kind", f"Tipo de resultado desconocido: {kind}")

    # ---------- el Control del móvil (kyora/control) ----------

    def _control_devices(self):
        return {key: self.devices.get(key) for key in ("volume", "muted", "brightness")}

    def _control_apps(self):
        return [{"id": e["target"], "name": e["name"]} for e in self.index.entries]

    def _control_grid(self, step, data):
        """La cuadrícula del móvil se ve también en la PC (ver ui/controlGrid.py)."""
        self._emit("controlGrid", step, data)

    def _control_desk(self, step, data):
        """El móvil maneja el escritorio de Kyora: ir a una de sus partes, pulsar un botón o mandarlo atrás."""
        self._emit("control_desk", step, data)

    def _control_levels(self):
        """Lo que hay en el escritorio, en cuatro grupos (core/deskMenu.py): el móvil los pinta como botones."""
        return deskMenu.for_phone()

    def _control_launch(self, id):
        entry = next((e for e in self.index.entries if e["target"] == id), None)
        if entry is None:
            raise ValueError("Esa aplicación ya no está en la PC")
        self.index.launch(entry)

    # ---------- el panel de ventanas (Ctrl+Shift+R) ----------

    def toggle_switcher(self):
        """Abre (o cierra) el panel de ventanas en el centro de la pantalla."""
        self.manager.capture_visible()  # en este hilo: PrintWindow tarda y la interfaz no debe pararse
        self._emit("switcher_toggle", _as_tuple(self.manager.switcher_rect()))

    def switcher_items(self):
        """Las demás ventanas de este escritorio (las minimizadas al final), con la enfocada arriba de la pila."""
        items = [{"hwnd": w["hwnd"], "name": w["app"], "title": w["title"], "exe": w["exe"]}
                 for w in self.manager.other_windows()]
        current = self.manager.focused_window()
        if current:  # la que está delante, pequeña arriba de la pila
            name, title = self.system.describe(current)
            items.insert(0, {"hwnd": current, "name": name, "title": title, "exe": self.system.exe_path(current),
                             "current": True})
        return items

    def switcher_pick(self, hwnd):
        """La ventana elegida pasa al frente (restaurada si estaba minimizada)."""
        self.manager.activate(int(hwnd))

    # ---------- el usuario mueve o redimensiona una ventana ----------

    def _on_window_event(self, event, hwnd):
        """Se ejecuta en el hilo de avisos de Windows: debe ser rápido."""
        if event == EVENT_MOVESIZESTART:
            self._moving = hwnd  # mientras tanto no se pintan las escuadras: la seguirían a saltos
        elif event == EVENT_MOVESIZEEND:
            self._moving = 0
            self._request_sync()
        else:
            self._request_sync()
        self._ring_wake.set()

    # ---------- contorno de las ventanas ----------

    def _ring_targets(self):
        """Las ventanas que se ven, de la de más arriba a la de más abajo: (ventana, rectángulo, con foco, maximizada).
        Cada una lleva sus escuadras en L, recortadas por las que tenga encima (las maximizadas no llevan)."""
        focused = self.manager.focused_window(keep_last=self.search_open)
        targets = []
        for hwnd in self.manager.visible_windows():
            rect = _as_tuple(self.system.frame_rect(hwnd))
            if rect[2] > rect[0] and rect[3] > rect[1]:  # una ventana que acaba de cerrarse no cuenta
                targets.append((hwnd, rect, hwnd == focused, self.system.is_maximized(hwnd)))
        return tuple(targets)

    def _ring_loop(self):
        """Mira cada poco dónde están las ventanas y cuál tiene el foco: para sus escuadras."""
        shown = None
        quiet_since = time.monotonic()
        while not self._stop.is_set():
            changed = bool(self._moving)
            targets = () if self._moving else self._ring_targets()
            if targets != shown:
                shown, changed = targets, True
                self._emit("focus_target", targets)
            now = time.monotonic()
            if changed:
                quiet_since = now
            # mientras algo cambia, deprisa; tras un rato quieto, más despacio (menos trabajo para Python)
            self._ring_wake.wait(RING_INTERVAL if now - quiet_since < RING_QUIET_AFTER else RING_IDLE_INTERVAL)
            self._ring_wake.clear()

    # ---------- hilos de trabajo ----------

    def _request_sync(self):
        self._sync_needed.set()

    def _request_push(self):
        self._push_needed.set()

    def _worker(self, trigger, delay, fn, name):
        while True:
            trigger.wait()
            if self._stop.is_set():
                return
            time.sleep(delay)  # agrupa ráfagas de eventos en una sola pasada
            trigger.clear()
            try:
                fn()
            except Exception:
                log.exception("Fallo en el trabajo %s", name)

    def _sync(self):
        if not self._moving:  # durante un arrastre, Kyora no pelea con el usuario
            self.manager.sync()

    def _push(self):
        self._emit("state_changed", self.get_state())

    def _wifi_loop(self):
        while not self._stop.is_set():
            current = wifi.status()
            if current != self.wifi:
                self.wifi = current
                self._request_push()
            self._stop.wait(WIFI_INTERVAL)

    def _taskbar_loop(self):
        while not self._stop.wait(TASKBAR_INTERVAL):
            self.taskbar.keep_hidden()

    def _start_threads(self):
        for trigger, delay, fn, name in (
            (self._sync_needed, SYNC_DEBOUNCE, self._sync, "sync"),
            (self._push_needed, PUSH_DEBOUNCE, self._push, "push"),
        ):
            threading.Thread(target=self._worker, args=(trigger, delay, fn, name), daemon=True, name=f"kyora-{name}").start()
        threading.Thread(target=self._wifi_loop, daemon=True, name="kyora-wifi").start()
        threading.Thread(target=self._ring_loop, daemon=True, name="kyora-ring").start()
        threading.Thread(target=self._devices_loop, daemon=True, name="kyora-devices").start()
        threading.Thread(target=self._weather_loop, daemon=True, name="kyora-weather").start()
        current = self.sections()
        if current["control"]:
            self.control.start()  # antes que el chat: el primer latido ya lleva dónde encontrar esta PC
        if not (current["server"] or current["chat"]):
            self.chat.pause()
        self.chat.start()  # sin credenciales en server/supabase/.env, solo avisa de que faltan
        self.music_sync.start()  # retoma las canciones que quedaron sin mandar al móvil
        self.family.start()
        self.files.start(self._stop)
        if self.cfg["hide_taskbar"]:
            threading.Thread(target=self._taskbar_loop, daemon=True, name="kyora-taskbar").start()

    # ---------- ciclo de vida ----------

    def _hotkey_call(self, spec):
        action, payload = spec[0], (spec[1] if len(spec) > 1 else {})

        def call():
            result = self.registry.invoke(action, payload)
            if not result["ok"]:
                log.warning("Atajo %s: %s", action, result["error"]["message"])

        return call

    def _bind_hotkeys(self, hotkeys):
        """Registra los atajos normales de `hotkeys` (los de dos teclas con Alt los lleva el gancho del teclado). Devuelve
        los que Windows no dejó registrar."""
        normal, _chords, _taps, bad = split_bindings(hotkeys)
        fresh = Hotkeys({combo: self._hotkey_call(spec) for combo, spec in normal.items()})
        fresh.start()
        fresh.ready.wait(5)
        fresh.failed.extend(bad)
        self.hotkeys = fresh
        return fresh.failed

    def set_hotkeys(self, hotkeys):
        """Desde la configuración: cambia los atajos al momento y los guarda en config.json. Si Windows rechaza alguno,
        se deja todo como estaba."""
        if not isinstance(hotkeys, dict) or not hotkeys:
            raise ActionError("bad_hotkeys", "Los atajos no son válidos")
        hotkeys = {normalize_combo(c): spec for c, spec in hotkeys.items()}
        previous = self.cfg["hotkeys"]
        old = self.hotkeys
        if old is not None:
            old.stop()
            old.join(2)  # sus combinaciones se sueltan al terminar el hilo: así no chocan con las nuevas
        failed = self._bind_hotkeys(hotkeys)
        if failed:
            self._bind_hotkeys(previous)
            raise ActionError("hotkey_failed", "Windows no deja usar: " + ", ".join(failed[:3]))
        self.cfg["hotkeys"] = hotkeys
        config_module.save_hotkeys(hotkeys)
        _, chords, taps, _ = split_bindings(hotkeys)
        _, old_chords, old_taps, _ = split_bindings(previous)
        if self.winkey is not None and (chords, taps) != (old_chords, old_taps):
            self.winkey.stop()
            self._start_key_hook(chords, taps)
        self._request_push()

    def reset_hotkeys(self):
        """Vuelve a los atajos por defecto."""
        self.set_hotkeys(config_module.default_hotkeys())

    def _start_key_hook(self, chords, taps):
        """El gancho del teclado: bloquea la tecla Windows y resuelve lo que Windows no sabe registrar bien (Ctrl+Alt
        con el Alt izquierdo, y las combinaciones de dos teclas con Alt)."""
        self.winkey = KeyHookProcess(  # en su propio proceso: las teclas nunca esperan a Kyora
            {key: self._hotkey_call(spec) for key, spec in chords.items()},
            {key: self._hotkey_call(spec) for key, spec in taps.items()},
        )
        self.winkey.start()
        self.winkey.ready.wait(3)

    def start(self, own_windows):
        """Arranca la parte de Windows; la interfaz ya está a la vista y fijó el hueco del marco (insets)."""
        for hwnd in own_windows:
            self.system.add_own_window(hwnd)
        if self.cfg["hide_taskbar"]:
            self.taskbar.hide()
        snap.repair()  # el acople de Windows, encendido (una versión anterior lo apagaba para la sesión)
        normal, chords, taps, bad = split_bindings(self.cfg["hotkeys"])
        self.hotkeys = Hotkeys({combo: self._hotkey_call(spec) for combo, spec in normal.items()})
        self.hotkeys.start()
        self.hotkeys.ready.wait(5)
        self.hotkeys.failed.extend(bad)
        self._start_key_hook(chords, taps)
        if self.winkey.failed:
            self._emit("toast", "No se pudo desactivar la tecla Windows")
        self.manager.adopt_existing()
        self.hook = EventHook(self._on_window_event)
        self.hook.start()
        self._start_threads()
        self._request_push()
        if self.hotkeys.failed:
            self._emit("toast", "Atajos no disponibles: " + ", ".join(self.hotkeys.failed[:3]))
        log.info("Kyora listo. Atajos que fallaron: %s", self.hotkeys.failed or "ninguno")

    def shutdown(self):
        """Deja Windows como estaba: ventanas visibles y barra de tareas restaurada. Se puede llamar varias veces."""
        with self._down_lock:
            if self._down:
                return
            self._down = True
        self._stop.set()
        self.control.stop()
        self.context.stop()
        self.family.stop()
        self.chat.stop()
        self.music_sync.stop()
        self._ring_wake.set()
        self._sync_needed.set()
        self._push_needed.set()
        self._device_jobs.put(None)
        for part in (self.hook, self.hotkeys, self.winkey):
            if part:
                part.stop()
        shown = self.manager.release_all()
        self.taskbar.restore()
        self.system.recover()
        log.info("Kyora cerrado; ventanas devueltas: %s", shown)

    def release(self):
        """Emergencia y salida: devuelve todo a Windows y cierra Kyora."""
        self.shutdown()
        self._emit("quit")

    def quit(self):
        threading.Timer(0.1, self.release).start()

    def run(self):
        from kyora.ui.app import (
            run_ui,  # Qt se importa aquí para que --rescue funcione aunque falle
        )

        atexit.register(self.shutdown)
        try:
            win32api.SetConsoleCtrlHandler(lambda _: self.shutdown() or False, True)
        except Exception:
            log.debug("No se pudo registrar el cierre de consola", exc_info=True)
        try:
            return run_ui(self)
        finally:
            self.shutdown()


def main(argv=None):
    parser = argparse.ArgumentParser(prog="kyora", description="Kyora, tu entorno de ventanas")
    parser.add_argument("--rescue", action="store_true", help="devuelve ventanas ocultas y la barra de tareas, y sale")
    parser.add_argument("--no-taskbar", action="store_true", help="no oculta la barra de tareas de Windows")
    parser.add_argument("--restart", action="store_true", help="espera a que se cierre la Kyora abierta y arranca")
    args = parser.parse_args(argv)

    setup_logging()
    # el gancho de teclado es Python: con un relevo de hilos más corto, cada tecla espera menos a que le toque
    sys.setswitchinterval(0.002)
    cfg = config_module.load()
    if args.no_taskbar:
        cfg["hide_taskbar"] = False

    if args.rescue:
        make_dpi_aware()
        restored = Win32System(cfg).recover()
        Taskbar().restore(force=True)
        snap.repair()
        print(f"Listo: barra de tareas restaurada y {restored} ventana(s) devuelta(s).")
        return 0

    deadline = time.monotonic() + (RESTART_WAIT if args.restart else 0)
    while True:
        mutex = win32event.CreateMutex(None, False, "Local\\KyoraSingleInstance")
        if win32api.GetLastError() != winerror.ERROR_ALREADY_EXISTS:
            break
        mutex.Close()
        if time.monotonic() >= deadline:
            print("Kyora ya está en marcha.")
            return 1
        time.sleep(0.25)  # --restart: la anterior todavía se está cerrando
    recovered = Win32System(cfg).recover()
    if recovered:
        log.info("Recuperadas %s ventanas de una sesión anterior", recovered)
    kyora = Kyora(cfg)
    signal.signal(signal.SIGINT, lambda *_: kyora.release())
    try:
        return kyora.run()
    finally:
        del mutex
