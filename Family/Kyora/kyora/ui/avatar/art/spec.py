"""Cómo se describe el dibujo del avatar: formas, degradados y grupos. Solo datos, en coordenadas de 1024 x 1024.

Los colores son `#rrggbb` o `#aarrggbb` (con la opacidad delante, como los entiende Qt).
"""
from dataclasses import dataclass, field

CANVAS = 1024

# Paleta del avatar (excepción a la rúbrica: ver Docs/DISEÑO.md)
INK = "#170e30"  # tinta de los contornos
NIGHT = "#120d28"  # sombras casi negras
TOP = "#1d1747"  # prenda oscura
SHADOW_HAIR = "#2c2150"  # mechones en sombra
BLUE = "#2b37a4"
INDIGO = "#4a37c0"
VIOLET = "#6846f0"  # violeta base
LILAC = "#8f6cf2"
LIME = "#8ef04a"  # verde neón
OLIVE = "#a6cc42"
MINT = "#c6ee7a"
CORAL = "#f66a58"
RED = "#ff4f64"
PINK = "#dd5c8c"
ORANGE = "#ff8a4c"
SKIN = "#dab79b"
SKIN_LIGHT = "#d6c394"
SKIN_ROSE = "#dc9a9c"
SKIN_SHADE = "#9c64b4"
CLEAR = "#00000000"


def clear(color):
    """El mismo color, transparente del todo (para que un degradado se apague sin ensuciarse)."""
    return "#00" + color[-6:]


def alpha(color, amount):
    return f"#{round(amount * 255):02x}{color[-6:]}"


def _points(text):
    """`"1,2 3,4! 5,6"` -> `[((1, 2), False), ((3, 4), True), ...]`; `!` marca una esquina."""
    out = []
    for item in text.split():
        corner = item.endswith("!")
        x, y = item.rstrip("!").split(",")
        out.append(((float(x), float(y)), corner))
    return out


def _spline(text, closed):
    """Un trazo suave que pasa por los puntos (Catmull-Rom escrito como curvas); en las esquinas no redondea."""
    points = _points(text)
    count = len(points)

    def at(index):
        return points[index % count] if closed else points[min(max(index, 0), count - 1)]

    parts = [f"M {points[0][0][0]:.1f} {points[0][0][1]:.1f}"]
    for i in range(count if closed else count - 1):
        (p0, _), (p1, c1), (p2, c2), (p3, _) = at(i - 1), at(i), at(i + 1), at(i + 2)
        a = p1 if c1 else (p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6)
        b = p2 if c2 else (p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6)
        parts.append(f"C {a[0]:.1f} {a[1]:.1f} {b[0]:.1f} {b[1]:.1f} {p2[0]:.1f} {p2[1]:.1f}")
    if closed:
        parts.append("Z")
    return " ".join(parts)


def blob(text):
    """Una forma cerrada que pasa por los puntos."""
    return _spline(text, True)


def curve(text):
    """Una línea abierta que pasa por los puntos."""
    return _spline(text, False)


def ellipse(cx, cy, rx, ry):
    kx, ky = rx * 0.5523, ry * 0.5523
    return (f"M {cx} {cy - ry} C {cx + kx} {cy - ry} {cx + rx} {cy - ky} {cx + rx} {cy} "
            f"C {cx + rx} {cy + ky} {cx + kx} {cy + ry} {cx} {cy + ry} "
            f"C {cx - kx} {cy + ry} {cx - rx} {cy + ky} {cx - rx} {cy} "
            f"C {cx - rx} {cy - ky} {cx - kx} {cy - ry} {cx} {cy - ry} Z")


@dataclass(frozen=True)
class Gradient:
    """Degradado lineal de `start` a `end`; con `radius`, circular centrado en `start`."""

    start: tuple
    end: tuple
    stops: tuple  # ((posición 0-1, color), ...)
    radius: float = 0.0


def linear(x1, y1, x2, y2, *stops):
    """`linear(0, 0, 0, 10, "#fff", "#000")` reparte los colores por igual; también admite pares (posición, color)."""
    if stops and isinstance(stops[0], str):
        last = max(len(stops) - 1, 1)
        stops = tuple((i / last, color) for i, color in enumerate(stops))
    return Gradient((x1, y1), (x2, y2), tuple(stops))


def radial(x, y, radius, *stops):
    if stops and isinstance(stops[0], str):
        last = max(len(stops) - 1, 1)
        stops = tuple((i / last, color) for i, color in enumerate(stops))
    return Gradient((x, y), (x, y), tuple(stops), radius)


@dataclass(frozen=True)
class Shape:
    d: str  # trazo (ver kyora/core/avatar_path.py)
    fill: str | Gradient | None = None
    ink: float = 0.0  # grosor del contorno (0: sin contorno)
    taper: tuple | None = None  # tinta de grosor variable (inicio, medio, fin); sustituye a `ink`
    clip: str = ""  # trazo que limita sombras y luces
    opacity: float = 1.0
    color: str = INK  # color de la tinta


def line(d, start=0.5, middle=3.0, end=0.5, color=INK, clip=""):
    """Un trazo de tinta que se afina en las puntas."""
    return Shape(d, taper=(start, middle, end), color=color, clip=clip)


@dataclass(frozen=True)
class Group:
    """Una capa que se pinta una vez y se mueve entera. `motion` dice qué parte de la pose la mueve."""

    name: str
    shapes: tuple = field(default=())
    motion: str = "still"  # still | torso | head | hair_left | hair_right | lock_left | lock_right | ear_left | ear_right
    pivot: tuple = (CANVAS / 2, CANVAS / 2)
    silhouette: bool = True  # cuenta para el resplandor y para la coincidencia de silueta
