"""Configuración de Kyora en %APPDATA%\\Kyora\\config.json (se crea con los valores por defecto)."""
import copy
import json
import os
from pathlib import Path

from kyora.core.sections import SECTIONS

CONFIG_VERSION = 30  # súbelo cuando cambien los valores por defecto: el config.json anterior se guarda aparte


def data_dir():
    base = os.environ.get("APPDATA") or str(Path.home())
    path = Path(base) / "Kyora"
    path.mkdir(parents=True, exist_ok=True)
    return path


def _default_hotkeys():
    """Atajos globales por defecto: todos con Ctrl+Shift (la tecla Windows está bloqueada y los Alt+… quedan para las
    apps). Se pueden cambiar o añadir más en config.json (las acciones están en app.py)."""
    keys = {
        "ctrl+shift+space": ["search.toggle", {}],  # el buscador del borde de arriba
        "ctrl+shift+n": ["search.open_mode", {"mode": "notes"}],  # tus notas
        "ctrl+shift+c": ["search.open_mode", {"mode": "server"}],  # el Server del escritorio: se muestra u oculta
        "ctrl+shift+f": ["wm.focus_next", {}],  # el foco pasa a la siguiente ventana
        "ctrl+shift+r": ["switcher.toggle", {}],  # elegir otra ventana (también las minimizadas) y traerla
        "ctrl+shift+enter": ["wm.maximize", {}],  # la ventana con foco, a pantalla completa (otra vez, a su sitio)
        "ctrl+shift+d": ["wm.minimize", {}],  # minimizar la ventana con foco
        "ctrl+shift+w": ["wallpaper.mode", {}],  # los fondos de pantalla, con las flechas, y los colores de Kyora cambian
        "ctrl+shift+e": ["desktop.create", {}],  # escritorio nuevo
        "ctrl+shift+x": ["power.menu", {}],  # apagar, reiniciar o suspender, con todo desenfocado
        "ctrl+shift+q": ["wm.close", {}],  # cerrar la ventana con foco
        "ctrl+shift+alt+x": ["wm.close_all", {}],  # cerrar todo en todos los escritorios
        "ctrl+shift+m": ["music.panel", {}],  # tus listas de YouTube y su descarga en MP3
        "ctrl+shift+h": ["hud.toggle", {}],  # el escritorio de Kyora al frente (otra vez, de vuelta atrás)
    }
    keys["ctrl+shift+pageup"] = ["desktop.step", {"delta": -1}]  # escritorio anterior
    keys["ctrl+shift+pagedown"] = ["desktop.step", {"delta": 1}]  # escritorio siguiente
    keys["ctrl+shift+alt+e"] = ["desktop.close_current", {}]  # cerrar este escritorio (sus ventanas pasan al anterior)
    keys["ctrl+alt+shift+q"] = ["app.release", {}]  # salida de emergencia
    keys["ctrl+alt+q"] = ["app.release", {}]  # cerrar Kyora a mano (solo con el Alt izquierdo: AltGr+Q escribe @)
    keys["ctrl+alt+c"] = ["page.toggle", {"name": "config"}]  # la configuración (atajos y lo demás)
    return keys


# Atajos que llegaron después de la primera versión: el config.json de quien ya usa Kyora guarda sus atajos enteros y no los
# tomaría de los de fábrica, así que se le ofrecen UNA vez (si la combinación está libre) y se anota en `hotkeys_offered`.
NEW_HOTKEYS = {"chat": {"ctrl+shift+c": ["search.open_mode", {"mode": "server"}]},
               "hud": {"ctrl+shift+h": ["hud.toggle", {}]},
               "quit": {"ctrl+alt+q": ["app.release", {}]},
               "config": {"ctrl+alt+c": ["page.toggle", {"name": "config"}]},
               "windows": {"ctrl+shift+enter": ["wm.maximize", {}], "ctrl+shift+d": ["wm.minimize", {}]}}
SECOND_COMBOS = ("quit",)  # estos se añaden aunque su acción ya tenga otro atajo (solo si la combinación está libre)

DEFAULTS = {
    "config_version": CONFIG_VERSION,
    "hide_taskbar": True,
    "light_mode": True,  # equipos justos de RAM: sin animación de ventanas al cambiar de escritorio
    # el fondo del escritorio: "hud" (el propio, azul marino con el holograma y el estilo JARVIS) o "wallpaper" (tu
    # fondo de pantalla, que además da los colores)
    "desk": {"style": "hud"},
    "sections": {key: True for key in SECTIONS},  # las secciones encendidas (nivel de arriba de la torre)
    "animate_windows": True,  # holograma al cambiar de escritorio (False: cambia de golpe)
    "ignore_processes": [
        "TextInputHost.exe",
        "SearchHost.exe",
        "StartMenuExperienceHost.exe",
        "ShellExperienceHost.exe",
        "LockApp.exe",
    ],
    "hotkeys": _default_hotkeys(),
    "hotkeys_offered": sorted(NEW_HOTKEYS),  # qué atajos nuevos de NEW_HOTKEYS ya se ofrecieron a este config.json
    "music": {"browser": "chrome", "cookies_file": "", "sync": True},  # sync: lo que bajas sube a Supabase para tu móvil. Cookies de YouTube: del navegador, o de un cookies.txt (si existe %APPDATA%\Kyora\cookies.txt se usa solo)
    "web_shortcuts": [],  # páginas del buscador: [{"name": "youtube", "url": "https://youtube.com"}]
    "defaults": {"browser": ""},  # navegador con el que abren las páginas (ruta del .exe; vacío: el predeterminado de Windows)
    # el Server (Supabase; credenciales en Server/supabase/.env): límite por archivo, cuántos se cargan de una vez y la
    # carpeta donde esta PC guarda todos los archivos ("" = Documentos\Kyora Server)
    "chat": {"max_mb": 50, "history": 50, "folder": ""},
    "weather": {"city": ""},  # tu ciudad (por ejemplo "Madrid"): el clima de la banda del escritorio sale de Open-Meteo
}


# acciones del mosaico (automático y a pedido), del mover por celdas y del foco con el ratón, que ya no existen: las
# ventanas se manejan como en Windows (arrastrar arriba maximiza, Win+flechas)
RETIRED_ACTIONS = ("wm.move", "wm.arrange", "wm.show_count", "wm.orientation_toggle", "wm.flip", "wm.zoom_toggle",
                   "wm.rotate", "wm.park", "wm.float_toggle", "wm.retile", "wm.unpark", "wm.drag", "wm.move_to_slot",
                   "wm.resize", "wm.solo", "wm.unpark_next", "wm.park_last", "wm.swap_into_focused",
                   "app.focus_follows_mouse")


def _retired(spec):
    """¿Es un atajo de algo que Kyora ya no tiene (las tareas, el mosaico automático)? Un config.json antiguo puede
    traerlo."""
    if not isinstance(spec, (list, tuple)) or not spec:
        return False
    if str(spec[0]).startswith(("tasks.", "tags.")) or spec[0] in RETIRED_ACTIONS:
        return True
    return spec[0] == "search.open_mode" and len(spec) > 1 and (spec[1] or {}).get("mode") == "task"


def _renamed(spec):
    """El mismo atajo con los nombres de ahora: el chat pasó a llamarse Server."""
    if (isinstance(spec, (list, tuple)) and len(spec) > 1 and spec[0] == "search.open_mode"
            and (spec[1] or {}).get("mode") == "chat"):
        return ["search.open_mode", {**spec[1], "mode": "server"}]
    return spec


def default_hotkeys():
    """Una copia de los atajos por defecto (para restaurarlos)."""
    return copy.deepcopy(_default_hotkeys())


def save_option(key, value):
    """Guarda un ajuste en config.json sin tocar lo demás."""
    path = data_dir() / "config.json"
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(data, dict):
            data = copy.deepcopy(DEFAULTS)
    except (OSError, ValueError):
        data = copy.deepcopy(DEFAULTS)
    data[key] = value
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False), encoding="utf-8")


def save_hotkeys(hotkeys):
    """Guarda los atajos en config.json sin tocar lo demás."""
    path = data_dir() / "config.json"
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(data, dict):
            data = copy.deepcopy(DEFAULTS)
    except (OSError, ValueError):
        data = copy.deepcopy(DEFAULTS)
    data["hotkeys"] = hotkeys
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False), encoding="utf-8")


def _offer_new_hotkeys(config, user):
    """Añade (una sola vez) los atajos de NEW_HOTKEYS que este config.json aún no conocía, sin pisar ninguno suyo."""
    offered = set(user.get("hotkeys_offered") or [])
    pending = [name for name in NEW_HOTKEYS if name not in offered]
    if not pending:
        return
    hotkeys = config["hotkeys"]
    for name in pending:
        for combo, spec in NEW_HOTKEYS[name].items():
            taken = combo in hotkeys or (name not in SECOND_COMBOS
                                         and any(v == spec or list(v) == spec for v in hotkeys.values()))
            if not taken:
                hotkeys[combo] = copy.deepcopy(spec)
        offered.add(name)
    config["hotkeys_offered"] = sorted(offered)
    save_hotkeys(hotkeys)
    save_option("hotkeys_offered", config["hotkeys_offered"])


def load():
    """Lee la configuración; las claves que falten se completan con los valores por defecto.

    Si el archivo es de una versión anterior (o está dañado) se guarda como config.old.json y se
    crea uno nuevo, para que los valores por defecto nuevos (barra, atajos) se apliquen.
    """
    path = data_dir() / "config.json"
    config = copy.deepcopy(DEFAULTS)
    if path.exists():
        try:
            user = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            user = None
        if isinstance(user, dict) and user.get("config_version", 0) >= CONFIG_VERSION:
            hotkeys = user.pop("hotkeys", None)
            config.update(user)
            if isinstance(hotkeys, dict):
                config["hotkeys"] = kept = {c: _renamed(s) for c, s in hotkeys.items() if not _retired(s)}
                if kept != hotkeys:
                    save_hotkeys(kept)
                _offer_new_hotkeys(config, user)
            return config
        path.replace(path.with_name("config.old.json"))
    path.write_text(json.dumps(DEFAULTS, indent=2, ensure_ascii=False), encoding="utf-8")
    return config
