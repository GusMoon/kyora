"""Qué hace la PC con cada mensaje del Control del móvil. No sabe nada de sockets: se prueba con objetos falsos.

Mensajes del móvil (JSON, campo `t`):
- `text {s}` escribe texto; `key {k, mods}` una tecla especial o una combinación (ver typing.py).
- `volume {delta}` o `volume {mute: true|false}`; `brightness {delta}`.
- `windows` pide la lista de ventanas; `window {hwnd, do, desktop?, where?}` con `do` = focus | minimize | close | move
  (a otro escritorio) | place (`where` = left | right | max).
- `apps` pide las aplicaciones del Menú Inicio; `launch {id}` abre una.
- `ping` → `pong`.

Respuestas de la PC: `windows {desktops}`, `apps {items}`, `state {volume, muted, brightness}`, `error {message}`.
"""
import logging

from kyora.control.typing import TypingError

log = logging.getLogger("kyora.control")

WINDOW_ACTIONS = {
    "focus": ("wm.activate", ()),
    "minimize": ("wm.minimize_window", ()),
    "close": ("wm.close_window", ()),
    "move": ("wm.move_window", ("index",)),
    "place": ("wm.place_window", ("where",)),
}
MAX_DELTA = 100


class Source:
    """Lo que el Control necesita de Kyora. Kyora lo rellena con sus propias funciones (ver app.py)."""

    def __init__(self, invoke, typer, windows, devices, apps, launch):
        self.invoke = invoke  # ActionRegistry.invoke
        self.typer = typer  # typing.Typer
        self.windows = windows  # () -> [{index, name, active, windows: [...]}] o None si el gestor está ocupado
        self.devices = devices  # () -> {volume, muted, brightness}
        self.apps = apps  # () -> [{id, name}]
        self.launch = launch  # (id) -> None


def _error(message):
    return {"t": "error", "message": str(message)}


def _delta(value):
    number = int(value)
    return max(-MAX_DELTA, min(MAX_DELTA, number))


def state_of(source):
    devices = source.devices() or {}
    return {"t": "state", "volume": devices.get("volume"), "muted": devices.get("muted"),
            "brightness": devices.get("brightness")}


def windows_of(source):
    desktops = source.windows()
    return None if desktops is None else {"t": "windows", "desktops": desktops}


def handle(source, message):
    """Atiende un mensaje y devuelve las respuestas que hay que mandar al móvil (puede no haber ninguna)."""
    if not isinstance(message, dict):
        return [_error("Mensaje no válido")]
    kind = message.get("t")
    try:
        if kind == "text":
            source.typer.text(message.get("s", ""))
            return []
        if kind == "key":
            source.typer.key(message.get("k", ""), message.get("mods") or ())
            return []
        if kind == "ping":
            return [{"t": "pong"}]
        if kind == "volume":
            payload = {"muted": bool(message["mute"])} if "mute" in message else {"delta": _delta(message.get("delta", 0))}
            return _action(source, "audio.set", payload)
        if kind == "brightness":
            return _action(source, "display.set_brightness", {"delta": _delta(message.get("delta", 0))})
        if kind == "windows":
            reply = windows_of(source)
            return [reply] if reply else []
        if kind == "window":
            return _window(source, message)
        if kind == "apps":
            return [{"t": "apps", "items": source.apps()}]
        if kind == "launch":
            source.launch(str(message.get("id", "")))
            return []
    except (TypingError, ValueError, TypeError, KeyError) as err:
        return [_error(err)]
    except OSError as err:
        log.warning("Control: %s", err)
        return [_error(err)]
    return [_error(f"No sé hacer «{kind}»")]


def _action(source, name, payload):
    result = source.invoke(name, payload)
    if not result.get("ok"):
        return [_error(result.get("error", {}).get("message", "No se pudo"))]
    return []


def _window(source, message):
    spec = WINDOW_ACTIONS.get(message.get("do"))
    if spec is None:
        return [_error("Acción de ventana desconocida")]
    action, extra = spec
    payload = {"hwnd": int(message["hwnd"])}
    if "index" in extra:
        payload["index"] = int(message["desktop"])
    if "where" in extra:
        payload["where"] = str(message.get("where", ""))
    replies = _action(source, action, payload)
    reply = windows_of(source)  # el móvil ve el cambio enseguida, sin esperar al siguiente repaso
    return replies + ([reply] if reply else [])
