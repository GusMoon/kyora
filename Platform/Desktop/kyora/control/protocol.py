"""Qué hace la PC con cada mensaje del Control del móvil. No sabe nada de sockets: se prueba con objetos falsos.

Mensajes del móvil (JSON, campo `t`):
- `text {s}` escribe texto; `key {k, mods}` una tecla especial o una combinación (ver typing.py).
- `volume {delta}` o `volume {mute: true|false}`; `brightness {delta}`.
- `windows` pide la lista de ventanas; `window {hwnd, do, desktop?, where?}` con `do` = focus | minimize | close | move
  (a otro escritorio) | place (`where` = left | right | max).
- `apps` pide las aplicaciones del Menú Inicio; `launch {id}` abre una.
- `wheel {dy}` gira la rueda del ratón (clics, con decimales; positivo, hacia arriba).
- `grid {do, …}` la cuadrícula para acomodar una ventana, que se ve a la vez en la PC: `open {hwnd, cols, rows}`,
  `hover {c0, r0, c1, r1}` (las celdas bajo el dedo), `drop {hwnd, cols, rows, c0, r0, c1, r1}` (la ventana ocupa ese
  rectángulo de celdas) y `cancel`.
- `ctx_pick {id}` elige un elemento de lo que se ve en la PC (un perfil, una pestaña, un resultado) y `ctx_action {id}`
  hace una de las acciones del contexto (ver context.py).
- `levels` pide los cuatro niveles del escritorio de Kyora y lo que hay en cada uno; `desk {do, …}` maneja ese escritorio:
  `open {level, card?}` abre el nivel (con esa tarjeta elegida), `act {key}` hace un botón de su detalle (solo los de
  `DESK_KEYS`) y `close` lo manda atrás.
- `sections` pide qué secciones de Kyora están encendidas y `section {key, on}` enciende o apaga una.
- `ping` → `pong`.

Respuestas de la PC: `windows {desktops}`, `apps {items}`, `state {volume, muted, brightness}`,
`context {…}` (lo que hay en la ventana de delante, ver context.py), `levels {items, quick, settings, sections}`,
`sections {on}` y `error {message}`.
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
MAX_CELLS = 12  # columnas o filas de la cuadrícula
MAX_LEVEL = 3  # los niveles del escritorio van de 0 (abajo) a 3 (arriba)
# los botones del detalle de un nivel que el móvil puede pulsar (los mismos que en la PC; nada de apagar ni cerrar Kyora)
DESK_KEYS = frozenset({"action:config", "action:wifi", "action:bluetooth", "action:search", "action:wallpaper",
                       "action:power", "action:calendar", "open:music", "open:notes"})


class Source:
    """Lo que el Control necesita de Kyora. Kyora lo rellena con sus propias funciones (ver app.py)."""

    def __init__(self, invoke, typer, windows, devices, apps, launch, context=None, grid=None, desk=None, levels=None):
        self.invoke = invoke  # ActionRegistry.invoke
        self.typer = typer  # typing.Typer
        self.windows = windows  # () -> [{index, name, active, windows: [...]}] o None si el gestor está ocupado
        self.devices = devices  # () -> {volume, muted, brightness}
        self.apps = apps  # () -> [{id, name}]
        self.launch = launch  # (id) -> None
        self.context = context  # el vigilante del contexto (context.Watcher) o None: sin él no hay contexto
        self.grid = grid  # (qué, datos) -> None: enseña o quita la cuadrícula en la PC ("open", "hover" o "close")
        self.desk = desk  # (qué, datos) -> None: maneja el escritorio de Kyora en la PC ("open", "act" o "close")
        self.levels = levels  # () -> {items, quick, settings, sections}: los niveles del escritorio y lo que hay en ellos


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


def context_of(source):
    """El contexto de ahora (lo que hay en la ventana de delante) o None si esta PC no lo vigila."""
    watcher = source.context
    if watcher is None:
        return None
    return {"t": "context", **watcher.current()}


def levels_of(source):
    data = source.levels() if source.levels else None
    return {"t": "levels", **data} if data else None


def cells_rect(cols, rows, c0, r0, c1, r1):
    """El rectángulo (x, y, ancho, alto), en fracciones de la pantalla, de las celdas de (c0, r0) a (c1, r1), en cualquier
    orden, dentro de una cuadrícula de `cols` × `rows`."""
    cols, rows = int(cols), int(rows)
    if not (1 <= cols <= MAX_CELLS and 1 <= rows <= MAX_CELLS):
        raise ValueError("Cuadrícula no válida")
    a, b = sorted((int(c0), int(c1))), sorted((int(r0), int(r1)))
    if a[0] < 0 or b[0] < 0 or a[1] >= cols or b[1] >= rows:
        raise ValueError("Esas celdas no están en la cuadrícula")
    return a[0] / cols, b[0] / rows, (a[1] - a[0] + 1) / cols, (b[1] - b[0] + 1) / rows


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
        if kind == "context":
            reply = context_of(source)
            return [reply] if reply else []
        if kind == "wheel":
            source.typer.wheel(float(message.get("dy", 0)))
            return []
        if kind == "levels":
            reply = levels_of(source)
            return [reply] if reply else []
        if kind == "desk":
            return _desk(source, message)
        if kind in ("sections", "section"):
            return _sections(source, kind, message)
        if kind == "grid":
            return _grid(source, message)
        if kind in ("ctx_pick", "ctx_action"):
            return _context(source, kind, message)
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


def _grid(source, message):
    """La cuadrícula: enseñarla, seguir el dedo, soltar la ventana en las celdas o cancelar."""
    step = message.get("do")
    show = source.grid or (lambda *_: None)
    if step == "open":
        cols, rows = int(message["cols"]), int(message["rows"])
        cells_rect(cols, rows, 0, 0, 0, 0)  # que la cuadrícula sea válida
        show("open", {"cols": cols, "rows": rows, "hwnd": int(message["hwnd"])})
        return []
    if step == "hover":
        show("hover", {key: int(message[key]) for key in ("c0", "r0", "c1", "r1")})
        return []
    if step == "cancel":
        show("close", {})
        return []
    if step == "drop":
        x, y, w, h = cells_rect(*(message[key] for key in ("cols", "rows", "c0", "r0", "c1", "r1")))
        show("close", {})
        replies = _action(source, "wm.place_rect", {"hwnd": int(message["hwnd"]), "x": x, "y": y, "w": w, "h": h})
        reply = windows_of(source)
        return replies + ([reply] if reply else [])
    return [_error("Paso de cuadrícula desconocido")]


def _desk(source, message):
    """El escritorio de Kyora en la PC: abrir un nivel (con una tarjeta), pulsar un botón de su detalle o cerrarlo."""
    step = message.get("do")
    show = source.desk or (lambda *_: None)
    if step == "open":
        level = int(message["level"])
        if not 0 <= level <= MAX_LEVEL:
            return [_error("Ese nivel no existe")]
        show("open", {"level": level, "card": str(message.get("card") or "")})
        return []
    if step == "act":
        key = str(message.get("key", ""))
        if key not in DESK_KEYS:
            return [_error("Ese botón no se puede pulsar desde el móvil")]
        show("act", {"key": key})
        return []
    if step == "close":
        show("close", {})
        return []
    return [_error("Paso del escritorio desconocido")]


def _sections(source, kind, message):
    """Qué secciones de Kyora están encendidas y encender o apagar una; la respuesta es siempre el estado de ahora."""
    replies = []
    if kind == "section":
        if message.get("key") == "control":
            return [_error("Control desde el móvil no se apaga desde el móvil")]
        replies += _action(source, "config.set_section", {"key": str(message.get("key", "")), "on": bool(message.get("on"))})
    result = source.invoke("config.sections", {})
    if result.get("ok"):
        replies.append({"t": "sections", "on": result.get("data") or {}})
    return replies


def _context(source, kind, message):
    """Elegir algo de lo que se ve en la PC o hacer una de sus acciones; la respuesta es el contexto ya cambiado."""
    watcher = source.context
    if watcher is None:
        return [_error("Esta PC no lee lo que hay en pantalla")]
    if kind == "ctx_pick":
        watcher.pick(str(message.get("id", "")))
    else:
        watcher.action(str(message.get("id", "")))
    reply = context_of(source)
    return [reply] if reply else []
