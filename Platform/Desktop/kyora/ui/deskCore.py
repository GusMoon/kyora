"""El reactor del escritorio (ver docs/design/designSystem.md, «El reactor»): el centro de la pantalla, calcado de la imagen de
referencia del usuario (la pantalla de Iron Man).

- **El núcleo**: la K holograma de Kyora dentro de un aro dentado. El micrófono enciende los dientes del aro.
- **El sonido**: barras alrededor del núcleo que crecen con lo que suena por el altavoz.
- **La escala** de arriba, con la «N»: sobre su arco van la hora (inclinada), la fecha y el clima.
- **Tres piezas** en cuña. Su base es un arco **concéntrico** con el núcleo (`WEDGE_IN`) y sus lados van hacia el centro, así la
  separación con el círculo es siempre la misma. Sin relleno: detrás se ve el fondo. **Diagnóstico** (CPU, RAM, red y batería,
  y el holograma que cambia con lo que se está viendo: `Focus`), **Disco** (el disco de la PC y la nube) y **Dispositivos** (la
  PC, el móvil y el servidor). Un clic abre lo suyo de Windows.
- **La lista de apps** destacadas, a la derecha, con su corchete.

Lo pinta deskCorePaint.py; aquí está lo que se prueba sin pantalla: la geometría, los textos y el audio.

Todo está en las **unidades de la referencia**: los píxeles de aquella imagen (1200 × 675) contados desde el centro del núcleo,
con la `y` hacia abajo. `CorePlan.unit` dice cuántos píxeles de esta pantalla mide una. Los ángulos van contra el reloj desde
el este.
"""
import math
import os
from dataclasses import dataclass

from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import QPolygonF

from kyora.ui import deskGrid, deskInfo
from kyora.ui.deskText import phone_entry, phone_text, supabase_text

REFERENCE_H = 675.0  # el alto de la imagen de referencia: una unidad es un píxel suyo
SLOTS = 12  # las filas de la lista de apps
GATE = 0.003  # por debajo de este pico, silencio
REACH = QRectF(-270, -182, 572, 374)  # todo lo que se pinta, en unidades
LIVE = QRectF(-172, -112, 286, 250)  # lo que se mueve: el núcleo, el sonido, el holograma y lo que suena
WEDGE_IN = 80.0  # dónde nacen las piezas: a la misma distancia del aro de fuera (76) en todo su arco
BAR_ARCS = ((-10.0, 138.0), (252.0, 306.0))  # los huecos entre piezas por donde salen las barras del sonido (grados)
BAR_STEP = 3.2
LIST_X, LIST_DOT, LIST_TOP, LIST_STEP = 179.0, 288.0, -47.0, 15.0  # la lista de apps: su línea, su punto y sus filas


# ---------------------------------------------------------------- dónde va

@dataclass
class CorePlan:
    center: QPointF
    unit: float  # los píxeles de esta pantalla que mide una unidad

    @property
    def radius(self):
        """El radio del núcleo con sus aros."""
        return 78.0 * self.unit


def core_plan(width, height, theme):
    """El reactor en el centro de la pantalla, sin tocar las columnas de los lados (deskGrid.py)."""
    unit = max(min(height / REFERENCE_H * theme.core_share, deskGrid.free_half(width, height) / REACH.right()), 0.3)
    return CorePlan(QPointF(round(width / 2), round(height / 2)), unit)


def to_screen(plan, rect):
    """Un rectángulo en unidades, en píxeles de la pantalla."""
    u, c = plan.unit, plan.center
    return QRectF(c.x() + rect.x() * u, c.y() + rect.y() * u, rect.width() * u, rect.height() * u)


def to_units(plan, pos):
    pos = QPointF(pos)
    return QPointF((pos.x() - plan.center.x()) / plan.unit, (pos.y() - plan.center.y()) / plan.unit)


def area(plan):
    """Todo lo que se pinta."""
    return to_screen(plan, REACH)


def live_area(plan):
    """Lo que se mueve en cada cuadro."""
    return to_screen(plan, LIVE)


def title_box(width, height):
    """El rótulo «Kyora Ecosystem» con su línea, arriba de la columna derecha."""
    return deskGrid.grid(width, height).title


def polar(radius, degrees):
    angle = math.radians(degrees)
    return QPointF(radius * math.cos(angle), -radius * math.sin(angle))


def outline(*steps):
    """Un contorno: puntos (x, y) y arcos ("a", radio, desde, hasta)."""
    points = []
    for step in steps:
        if step[0] == "a":
            _, radius, start, end = step
            count = max(round(abs(end - start) / 2), 2)
            points += [polar(radius, start + (end - start) * i / count) for i in range(count + 1)]
        else:
            points.append(QPointF(*step))
    return QPolygonF(points)


@dataclass(frozen=True)
class Piece:
    key: str
    outline: QPolygonF
    opens: str  # lo que abre un clic (ver app.py, `act`)


def spoke(radius, degrees):
    """Un punto de un lado: los lados de las piezas apuntan al centro del núcleo."""
    point = polar(radius, degrees)
    return point.x(), point.y()


PIECES = (  # lo de fuera, de la referencia; la base, un arco del propio núcleo
    Piece("diagnosis", outline(
        ("a", WEDGE_IN, 206, 147), spoke(251.5, 147), spoke(263.8, 150.2), ("a", 264, 150.5, 175.2), (-245, -10),
        ("a", 246, 178.5, 204), spoke(241, 206)), "action:tasks"),
    Piece("disk", outline(
        ("a", WEDGE_IN, 243.5, 209.5), spoke(198, 209.5), (-177, 110), (-140, 156), (-129, 153), (-94, 177), (-84, 172.5),
        spoke(163, 243.5)), "action:drives"),
    Piece("devices", outline(
        ("a", WEDGE_IN, -43.5, -15), spoke(180, -15), ("a", 188, -18.3, -40.4), spoke(180, -43.5)), "action:bluetooth"),
)


def piece_of(key):
    return next((piece for piece in PIECES if piece.key == key), None)


def row_rect(index):
    """La fila `index` de la lista de apps, en unidades (de línea a línea)."""
    return QRectF(LIST_X, LIST_TOP + (index - 1) * LIST_STEP, LIST_DOT + 8 - LIST_X, LIST_STEP)


def zone_at(plan, pos, count):
    """Lo que hay bajo `pos`: "app:N" (una fila de la lista), "add" (la lista vacía invita a llenarla), "piece:clave" o ""."""
    point = to_units(plan, pos)
    for i in range(min(count, SLOTS)):
        if row_rect(i).contains(point):
            return f"app:{i}"
    if not count and row_rect(0).contains(point):
        return "add"
    for piece in PIECES:
        if piece.outline.containsPoint(point, Qt.OddEvenFill):
            return f"piece:{piece.key}"
    return ""


# ---------------------------------------------------------------- el audio

def shape(peak):
    """El pico del medidor (0 a 1) hecho nivel visible: una raíz, para que una canción a poco volumen también se vea sin que
    una fuerte se quede pegada al máximo. Por debajo de `GATE`, silencio."""
    if peak is None or peak < GATE:
        return 0.0
    return min(1.0, math.sqrt(peak))


def smooth(previous, target, dt):
    """Sube rápido (30 ms) y cae despacio (250 ms): así la animación se lee y no parpadea."""
    tau = 0.03 if target > previous else 0.25
    return previous + (target - previous) * (1.0 - math.exp(-max(dt, 0.0) / tau))


def bar_angles():
    """Los ángulos de las barras del sonido: solo donde no hay piezas."""
    return [start + i * BAR_STEP for start, end in BAR_ARCS for i in range(int((end - start) / BAR_STEP) + 1)]


def bar_level(index, level, now):
    """La altura (0 a 1) de la barra `index` con el nivel `level`. Con un solo pico no hay espectro: cada barra lo sigue con un
    movimiento propio, suave. En reposo quedan bajas y desiguales, como en la referencia."""
    wobble = 0.5 + 0.5 * math.sin(now * (4.0 + (index * 7) % 5) + index * 1.7)
    rest = 0.16 + 0.10 * math.sin(index * 2.3) + 0.03 * math.sin(now * 1.3 + index * 0.4)
    return min(1.0, rest + level * (0.25 + 0.65 * wobble))


# ---------------------------------------------------------------- lo que dice

@dataclass(frozen=True)
class Gauge:
    label: str
    value: str
    percent: int  # -1: sin dato
    warn: bool = False


@dataclass(frozen=True)
class Chip:
    label: str
    value: str
    tone: str  # holo, dim o warn
    percent: int = 0  # la barrita de al lado


@dataclass(frozen=True)
class App:
    id: str
    name: str


@dataclass(frozen=True)
class Focus:
    """Lo que se está viendo: el modelo holograma de la pieza de diagnóstico (holoModels.py) y sus datos."""
    kind: str = "pc"
    title: str = ""
    lines: tuple = ()
    photo: str = ""  # la ruta de una foto que se ve ella misma


@dataclass(frozen=True)
class CoreView:
    """Todo lo que dice el reactor. Si no cambia, lo quieto no se vuelve a pintar."""
    time: str
    date: str
    weather: str
    playing: str
    cpu: Gauge
    ram: Gauge
    battery: Gauge
    disk: Gauge
    cloud: Gauge
    free: str  # lo que queda libre en el disco
    down: Gauge
    up: Gauge
    devices: tuple
    apps: tuple
    focus: Focus = Focus()


def percent_gauge(label, value, warn_at=101):
    if value is None:
        return Gauge(label, "—", -1)
    return Gauge(label, f"{round(value)} %", round(value), value >= warn_at)


def rate_text(rate):
    """Los bytes por segundo, cortos: «0 KB/s», «340 KB/s», «1,2 MB/s»."""
    if rate is None:
        return "—"
    if rate < 1_000_000:
        return f"{round(rate / 1000)} KB/s"
    size = rate / 1_000_000
    return (f"{size:.1f}" if size < 10 else f"{size:.0f}").replace(".", ",") + " MB/s"


def rate_gauge(label, rate):
    """La red no tiene un máximo conocido: la barra va por potencias de diez, de 1 KB/s (nada) a 100 MB/s (llena)."""
    share = 0 if not rate or rate < 1000 else min(round(math.log10(rate / 1000) * 20), 100)
    return Gauge(label, rate_text(rate), -1 if rate is None else share)


def battery_gauge(devices):
    level = devices.get("battery")
    if level is None:
        return Gauge("BATERÍA", "AC" if devices else "—", -1)
    return Gauge("CARGANDO" if devices.get("plugged") else "BATERÍA", f"{level} %", int(level),
                 level <= 15 and not devices.get("plugged"))


def device_chips(facts):
    """La PC (su red), el móvil y el servidor (Supabase)."""
    wifi = facts.get("wifi")
    if wifi == "":
        pc = Chip("PC", "Sin Wi-Fi", "dim")
    else:
        pc = Chip("PC", wifi or "En línea", "holo", 100)
    presence = facts.get("presence")
    text, tone = phone_text(presence)
    row = phone_entry(presence) or {}
    battery = (row.get("info") or {}).get("battery") if row.get("online") else None
    phone = Chip("MÓVIL", text, tone, round(battery) if isinstance(battery, (int, float)) else (100 if tone == "holo" else 0))
    state, state_tone = supabase_text(facts.get("state"))
    return pc, phone, Chip("SERVIDOR", state, state_tone, 100 if state_tone == "holo" else 0)


def apps_of(featured):
    """[App] de lo que guardó el usuario (`desk.apps`), como mucho `SLOTS`."""
    items = []
    for entry in featured or []:
        if isinstance(entry, dict) and entry.get("id"):
            items.append(App(str(entry["id"]), str(entry.get("name") or entry["id"])))
    return tuple(items[:SLOTS])


def uptime_text(seconds):
    """«4 h 33 min», «2 días 5 h»."""
    minutes = int(max(seconds, 0) // 60)
    if minutes < 60:
        return f"{minutes} min"
    hours, minutes = divmod(minutes, 60)
    if hours < 24:
        return f"{hours} h {minutes} min"
    days, hours = divmod(hours, 24)
    return f"{days} día{'s' if days != 1 else ''} {hours} h"


def focus_of(facts):
    """El holograma de ahora: lo que dijo un panel (`focus`) o, en reposo, la propia PC."""
    if isinstance(facts.get("focus"), Focus):
        return facts["focus"]
    d = facts.get("devices") or {}
    lines = []
    if d.get("uptime") is not None:
        lines.append(f"Hace {uptime_text(d['uptime'])}")
    if d.get("processes"):
        lines.append(f"{d['processes']} procesos")
    return Focus("pc", str(d.get("host") or "Esta PC"), tuple(lines))


def view(facts, wall, theme):
    """Todo lo que dice el reactor, con los datos del escritorio (`facts`, ver DeskScene.set_fact) y la hora `wall`."""
    weather, d, usage = facts.get("weather") or {}, facts.get("devices") or {}, facts.get("usage")
    temp, warn = weather.get("temp"), theme.warn_at
    free = d["disk_total"] - d["disk_used"] if d.get("disk_total") else None
    return CoreView(
        time=deskInfo.clock_text(wall), date=deskInfo.date_text(wall),
        weather=f"{temp}° C · {weather.get('text', '')}".rstrip(" ·") if temp is not None else "",
        playing=facts.get("playing") or "",
        cpu=percent_gauge("CPU", d.get("cpu"), warn), ram=percent_gauge("RAM", d.get("ram"), warn), battery=battery_gauge(d),
        disk=percent_gauge("PC", d.get("disk"), warn),
        cloud=percent_gauge("NUBE", 100 * usage[0] / usage[1] if usage and usage[1] else None, warn),
        free="" if free is None else f"{free / 1024 ** 3:.0f} GB",
        down=rate_gauge("BAJADA", d.get("down")), up=rate_gauge("SUBIDA", d.get("up")),
        devices=device_chips(facts), apps=apps_of(facts.get("apps")), focus=focus_of(facts),
    )


def icon_source(app_id):
    """Lo que se le pide a `icons.app_icon`: la ruta de un acceso directo, o la aplicación de la Tienda por su AppID."""
    if os.path.isabs(app_id) or app_id.lower().endswith((".lnk", ".exe")):
        return app_id
    return f"shell:AppsFolder\\{app_id}"
