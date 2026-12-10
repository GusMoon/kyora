"""Los modelos del escritorio (ver Docs/DISEÑO.md, «El escritorio»): tres hologramas sueltos sobre el fondo HUD, sin
habitación.

- **El árbol de Navidad**, grande, debajo de la hora: conos de alambre verdes apilados, una guirnalda roja y otra
  dorada en espiral, esferas rojas y doradas y la estrella. Gira despacio sobre su eje (desk_scene.py le da el giro).
- **La PC** (monitor y gabinete), arriba a la derecha: abre tus carpetas.
- **El servidor**, abajo a la derecha: sus bandejas encienden los LED según la conexión con Supabase; abre el Server.

Cada modelo está hecho de piezas sencillas (cajas, líneas y puntos) y se pinta con QPainter en ortográfica (iso3d.py).
La geometría (dónde va cada cosa, el contorno que se puede tocar) son funciones puras: se prueban sin pantalla.
"""
import math
from dataclasses import dataclass
from itertools import pairwise

from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import QColor, QPen, QPolygonF, QRadialGradient

from kyora.ui import desk_info, hud, iso3d

TREE_PITCH = 14.0  # el árbol se mira casi de frente, un poco desde arriba
TREE_TIERS = ((0.55, 1.62, 2.55), (1.72, 1.32, 3.55), (2.82, 1.02, 4.5), (3.82, 0.7, 5.35))  # (base, radio, punta)
TREE_RIM = 20  # los picos de cada piso
TREE_TOP = 5.62  # la estrella
TREE_COLORS = {"green": "#3fdc8e", "red": "#ff4d5e", "gold": "#ffd36b"}
MODEL_YAW, MODEL_PITCH = -32.0, 20.0  # la PC y el servidor: vista fija
TRAYS = 4  # las bandejas del servidor (una por categoría del Server)
SPIN_STEP = 0.9  # grados por fotograma (a 20 por segundo: una vuelta cada 20 s)


# ---------------------------------------------------------------- piezas

@dataclass
class Box:
    x: float
    y: float
    z: float
    w: float
    h: float
    d: float
    fill: int = 22  # el relleno de sus caras (alfa)
    edge: float = 1.0  # la fuerza de sus aristas


@dataclass
class Line:
    points: list
    closed: bool = False
    alpha: int = 170
    glow: bool = False


@dataclass
class Dots:
    points: list
    radius: float = 1.8
    alpha: int = 230
    color: str = ""  # vacío: el del holograma


def part_points(parts):
    out = []
    for part in parts:
        if isinstance(part, Box):
            out += list(iso3d.box_corners(part.x, part.y, part.z, part.w, part.h, part.d).values())
        else:
            out += list(part.points)
    return out


def paint_parts(p, parts, at, ink, yaw, pitch):
    """Pinta las piezas en orden: las cajas tapan lo de detrás con su cuerpo oscuro y llevan aristas con resplandor."""
    for part in parts:
        if isinstance(part, Box):
            pts = {s: at(pt) for s, pt in iso3d.box_corners(part.x, part.y, part.z, part.w, part.h, part.d).items()}
            seen = set()
            for name in iso3d.visible_faces(yaw, pitch):
                quad = iso3d.BOX_FACES[name]
                polygon = QPolygonF([pts[s] for s in quad])
                p.setPen(Qt.NoPen)
                p.setBrush(QColor(0, 0, 0, 130))
                p.drawPolygon(polygon)
                p.setBrush(ink(part.fill * (1.3 if name == "top" else 1.0)))
                p.drawPolygon(polygon)
                seen |= {tuple(sorted((quad[i], quad[(i + 1) % 4]))) for i in range(4)}
            p.setBrush(Qt.NoBrush)
            strong = lambda alpha, edge=part.edge: ink(alpha * edge)
            iso3d.glow_lines(p, strong, [(pts[a], pts[b]) for a, b in sorted(seen)], ((4.0, 16), (2.2, 44), (1.0, 225)))
        elif isinstance(part, Line):
            polygon = QPolygonF([at(pt) for pt in part.points])
            p.setBrush(Qt.NoBrush)
            if part.glow:
                iso3d.glow_polyline(p, ink, polygon, part.closed,
                                    ((5.0, part.alpha * 0.1), (2.4, part.alpha * 0.25), (1.1, part.alpha)))
            else:
                p.setPen(QPen(ink(part.alpha), 1))
                p.drawPolygon(polygon) if part.closed else p.drawPolyline(polygon)
        else:
            p.setPen(Qt.NoPen)
            for pt in part.points:
                c = at(pt)
                color = QColor(part.color) if part.color else ink(255)
                p.setBrush(hud.tint(color, round(part.alpha * 0.28)))
                p.drawEllipse(c, part.radius * 2.3, part.radius * 2.3)
                p.setBrush(hud.tint(color, part.alpha))
                p.drawEllipse(c, part.radius, part.radius)


# ---------------------------------------------------------------- el árbol

def _rim(base, radius):
    """El borde dentado de un piso: picos (en el radio) y huecos (más adentro y algo más altos)."""
    out = []
    for i in range(TREE_RIM + 1):
        a = 2 * math.pi * i / TREE_RIM
        r = radius if i % 2 == 0 else radius * 0.78
        out.append((r * math.cos(a), base + (0.0 if i % 2 == 0 else 0.18), r * math.sin(a)))
    return out


def _silhouette(y):
    """El radio del árbol a la altura `y`, por fuera: de la base del piso de abajo a la punta del de arriba."""
    base, top = TREE_TIERS[0][0], TREE_TIERS[-1][2]
    return TREE_TIERS[0][1] * min(max((top - y) / (top - base), 0.0), 1.0)


def _spiral(turns, start, end, phase=0.0, steps=120):
    """Una guirnalda que sube dando vueltas, pegada a los conos (nunca por fuera de su silueta)."""
    out = []
    for k in range(steps + 1):
        t = k / steps
        y = start + (end - start) * t
        r = _silhouette(y) * 0.96 + 0.04
        a = 2 * math.pi * turns * t + phase
        out.append((r * math.cos(a), y, r * math.sin(a)))
    return out


def tree_strokes():
    """Las líneas del árbol, en coordenadas del modelo (el eje del árbol es x = z = 0): [(puntos, color, alfa, brillo)].
    Ramas en verde, una guirnalda roja y otra dorada más fina."""
    strokes = []
    for base, radius, tip in TREE_TIERS:
        rim = _rim(base, radius)
        strokes.append((rim, "green", 220, True))
        for i in range(0, TREE_RIM, 2):
            a = 2 * math.pi * i / TREE_RIM + 0.35
            strokes.append(([rim[i], (radius * 0.22 * math.cos(a), tip - 0.18, radius * 0.22 * math.sin(a))],
                            "green", 95, False))
    strokes.append(([(0.0, 0.55, 0.0), (0.0, TREE_TOP - 0.3, 0.0)], "green", 60, False))
    strokes.append((_spiral(4.5, 0.85, 4.75), "red", 235, True))
    strokes.append((_spiral(4.5, 1.05, 4.95, phase=math.pi), "gold", 170, False))
    return strokes


def tree_baubles():
    """Las esferas: en los huecos de cada piso, alternando rojo y dorado. [(punto, color)]."""
    out = []
    for n, (base, radius, _tip) in enumerate(TREE_TIERS):
        rim = _rim(base, radius)
        for k, i in enumerate(range(1 + n % 2, TREE_RIM, 4)):
            x, y, z = rim[i]
            out.append(((x * 1.12, y - 0.12, z * 1.12), "red" if (k + n) % 2 == 0 else "gold"))
    return out


def tree_base():
    """El tronco y la maceta (dorados)."""
    return [Box(-0.2, 0.0, -0.2, 0.4, 0.58, 0.4, fill=30), Box(-0.6, -0.42, -0.6, 1.2, 0.42, 1.2, fill=18, edge=0.8)]


def tree_fit(rect):
    """(escala, origen) para que el árbol quepa en `rect` gire como gire: se encaja un cilindro que lo envuelve."""
    ring = [(1.75 * math.cos(a), y, 1.75 * math.sin(a)) for a in (2 * math.pi * i / 16 for i in range(16))
            for y in (-0.6, TREE_TOP + 0.5)]
    scale, origin = iso3d.fit(ring, rect.width(), rect.height(), 0.0, TREE_PITCH, pad=10)
    return scale, QPointF(rect.left() + origin.x(), rect.top() + origin.y())


def tree_segments(yaw):
    """Los tramos del árbol ya girados `yaw` grados: [(a, b, color, delante)], con a y b en 3D (sin proyectar)."""
    out = []
    for points, color, _alpha, _glow in tree_strokes():
        for a, b in pairwise(points):
            mid = tuple((i + j) / 2 for i, j in zip(a, b))
            out.append((a, b, color, iso3d.rotate(mid, yaw, TREE_PITCH)[2] >= 0))
    return out


def front(point, yaw):
    """¿Está `point` del lado que mira hacia ti con el árbol girado `yaw`?"""
    return iso3d.rotate(point, yaw, TREE_PITCH)[2] >= 0


def paint_tree(p, rect, yaw, theme, opacity=1.0):
    """Pinta el árbol en `rect` girado `yaw` grados: lo de atrás tenue y sin brillo, lo de delante encendido."""
    if opacity <= 0.01:
        return
    scale, origin = tree_fit(rect)
    at = lambda pt: iso3d.project(pt, scale, origin, yaw, TREE_PITCH)
    colors = {key: QColor(value) for key, value in TREE_COLORS.items()}
    p.save()
    p.setOpacity(p.opacity() * opacity)
    _paint_tree_base(p, rect, scale, origin, theme)
    strokes = tree_strokes()
    for front_pass in (False, True):
        for points, color, alpha, glow in strokes:
            pairs = [(a, b) for a, b in pairwise(points)
                     if front(tuple((i + j) / 2 for i, j in zip(a, b)), yaw) == front_pass]
            if not pairs:
                continue
            segments = [(at(a), at(b)) for a, b in pairs]
            ink = lambda value, c=colors[color]: hud.tint(c, max(0, min(255, round(value))))
            if front_pass and glow:
                iso3d.glow_lines(p, ink, segments, ((5.0, alpha * 0.1), (2.4, alpha * 0.24), (1.15, alpha)))
            else:
                p.setPen(QPen(ink(alpha * (1.0 if front_pass else 0.35)), 1))
                for a, b in segments:
                    p.drawLine(a, b)
        p.setPen(Qt.NoPen)
        for point, color in tree_baubles():
            if front(point, yaw) != front_pass:
                continue
            c = at(point)
            radius = max(scale * 0.075, 2.2)
            alpha = 255 if front_pass else 90
            p.setBrush(hud.tint(colors[color], round(alpha * 0.25)))
            p.drawEllipse(c, radius * 2.4, radius * 2.4)
            p.setBrush(hud.tint(colors[color], alpha))
            p.drawEllipse(c, radius, radius)
    _paint_star(p, at((0.0, TREE_TOP, 0.0)), max(scale * 0.36, 8.0), colors["gold"])
    p.restore()


def _paint_tree_base(p, rect, scale, origin, theme):
    """El proyector bajo el árbol (anillos del holograma) y el tronco con su maceta, en dorado."""
    holo = QColor(theme.holo)
    ink = lambda alpha: hud.tint(holo, max(0, min(255, round(alpha))))
    at = lambda pt: iso3d.project(pt, scale, origin, 0.0, TREE_PITCH)
    ring = lambda radius, y=-0.42: QPolygonF([at((radius * math.cos(a), y, radius * math.sin(a)))
                                              for a in (2 * math.pi * i / 72 for i in range(72))])
    outer = ring(2.0)
    box = outer.boundingRect()
    glow = QRadialGradient(QPointF(0, 0), 1.0)
    glow.setColorAt(0.0, ink(70))
    glow.setColorAt(0.7, ink(18))
    glow.setColorAt(1.0, ink(0))
    p.save()
    p.translate(box.center())
    p.scale(box.width() / 2, box.height() / 2)
    p.setPen(Qt.NoPen)
    p.setBrush(glow)
    p.drawEllipse(QPointF(0, 0), 1.0, 1.0)
    p.restore()
    p.setBrush(Qt.NoBrush)
    for radius, alpha in ((2.0, 150), (1.6, 70), (1.15, 110)):
        p.setPen(QPen(ink(alpha), 1))
        p.drawPolygon(ring(radius))
    gold = QColor(TREE_COLORS["gold"])
    tone = lambda alpha: hud.tint(gold, max(0, min(255, round(alpha))))
    paint_parts(p, tree_base(), at, tone, 0.0, TREE_PITCH)


def _paint_star(p, c, r, color):
    star = QPolygonF([QPointF(c.x() + (r if i % 2 == 0 else r * 0.42) * math.sin(math.pi * i / 5),
                              c.y() - (r if i % 2 == 0 else r * 0.42) * math.cos(math.pi * i / 5)) for i in range(10)])
    ink = lambda alpha: hud.tint(color, max(0, min(255, round(alpha))))
    p.setBrush(ink(90))
    iso3d.glow_polyline(p, ink, star, closed=True, passes=((7.0, 30), (3.0, 80), (1.3, 255)))
    p.setBrush(Qt.NoBrush)


# ---------------------------------------------------------------- la PC y el servidor

def pc_parts():
    """El monitor (pantalla, cuello y pie) y, a su derecha, el gabinete con su rejilla, la bahía y dos LED."""
    parts = [Box(-1.0, 0.0, -0.55, 2.0, 0.08, 1.1, fill=18),  # el pie
             Box(-0.16, 0.08, -0.16, 0.32, 0.95, 0.32, fill=22),  # el cuello
             Box(-2.3, 0.95, -0.12, 4.6, 2.6, 0.18, fill=26)]  # la pantalla
    face = 0.07
    for k in range(1, 5):  # lo que hay en pantalla: unas líneas de texto y una gráfica
        y = 0.95 + 2.6 - 0.42 * k
        parts.append(Line([(-2.0, y, face), (-2.0 + (1.1 if k % 2 else 1.6), y, face)], alpha=130))
    parts.append(Line([(0.1, 1.3, face), (0.6, 1.95, face), (1.05, 1.7, face), (1.5, 2.6, face), (2.0, 2.3, face)],
                      alpha=200, glow=True))
    parts.append(Line([(-2.1, 3.35, face), (2.1, 3.35, face)], alpha=90))
    cx = 2.85  # el gabinete
    parts.append(Box(cx, 0.0, -1.1, 1.5, 3.6, 2.2, fill=20))
    front_z = 1.11
    for k in range(6):  # la rejilla del frente
        y = 0.45 + 0.22 * k
        parts.append(Line([(cx + 0.22, y, front_z), (cx + 1.28, y, front_z)], alpha=110))
    parts.append(Line([(cx + 0.22, 2.55, front_z), (cx + 1.28, 2.55, front_z), (cx + 1.28, 3.05, front_z),
                       (cx + 0.22, 3.05, front_z)], closed=True, alpha=150))  # la bahía
    parts.append(Dots([(cx + 0.4, 3.32, front_z), (cx + 0.7, 3.32, front_z)], radius=1.9))
    return parts


def server_parts(online=None):
    """El servidor: una base con pies y cuatro bandejas apiladas, cada una con sus LED (del color de la conexión:
    encendidos en línea, en rojo sin ella, apagados si aún no se sabe)."""
    led = {True: "", False: "#ff6b6b", None: "#4a6074"}[online if online in (True, False) else None]
    w, d = 2.0, 1.7
    parts = [Box(-w / 2 - 0.35, 0.0, -d / 2 - 0.35, w + 0.7, 0.2, d + 0.7, fill=16)]
    for sx in (-1, 1):
        for sz in (-1, 1):
            parts.append(Box(sx * (w / 2 + 0.2) - 0.14, -0.22, sz * (d / 2 + 0.2) - 0.14, 0.28, 0.22, 0.28, fill=24))
    y = 0.28
    for _ in range(TRAYS):
        parts.append(Box(-w / 2, y, -d / 2, w, 0.5, d, fill=22, edge=0.9))
        z = d / 2 + 0.01
        parts.append(Dots([(-w / 2 + 0.25, y + 0.25, z), (-w / 2 + 0.5, y + 0.25, z)], radius=1.8, color=led))
        parts.append(Line([(-w / 2 + 0.8, y + 0.25, z), (w / 2 - 0.2, y + 0.25, z)], alpha=110))
        y += 0.6
    parts.append(Line([(-w / 2, y, d / 2), (-w / 2 - 0.25, y + 0.35, d / 2), (w / 2 + 0.25, y + 0.35, d / 2)],
                      alpha=120))  # una antena de luz: la señal
    return parts


def model_fit(parts, rect, pad=8.0):
    """(escala, origen) para que unas piezas quepan centradas en `rect` (vista fija de la PC y el servidor)."""
    scale, origin = iso3d.fit(part_points(parts), rect.width(), rect.height(), MODEL_YAW, MODEL_PITCH, pad=pad)
    return scale, QPointF(rect.left() + origin.x(), rect.top() + origin.y())


def model_hull(parts, rect):
    """El contorno en pantalla de unas piezas encajadas en `rect`: donde se pueden tocar."""
    scale, origin = model_fit(parts, rect)
    return iso3d.hull([iso3d.project(pt, scale, origin, MODEL_YAW, MODEL_PITCH) for pt in part_points(parts)])


def paint_model(p, parts, rect, color, strength=1.0):
    """Pinta la PC o el servidor encajados en `rect`, en `color` con la fuerza `strength`."""
    scale, origin = model_fit(parts, rect)
    base = QColor(color)
    ink = lambda alpha: hud.tint(base, max(0, min(255, round(alpha * strength))))
    at = lambda pt: iso3d.project(pt, scale, origin, MODEL_YAW, MODEL_PITCH)
    paint_parts(p, parts, at, ink, MODEL_YAW, MODEL_PITCH)


# ---------------------------------------------------------------- dónde va cada cosa

@dataclass
class DeskLayout:
    left: QRectF  # la columna de la izquierda, bajo la hora: el árbol, o el panel que se abra
    pc: QRectF  # la PC, arriba a la derecha
    pc_caption: QRectF
    server: QRectF  # el servidor, abajo a la derecha
    server_caption: QRectF
    status: QRectF  # el estado (Supabase y el cel), a la izquierda del servidor
    info: QRectF  # la columna del centro: la información del Server


def desk_layout(width, height, theme):
    """Dónde va cada cosa en una capa de `width` × `height` (la capa ya acaba encima de la banda de abajo)."""
    t = theme
    m = t.desk_margin
    clock = desk_info.clock_rect(width, height + t.band_height, t)
    top = clock.bottom() + 6
    left_w = min(max(width * 0.3 if width >= 1600 else width * 0.27, 340.0), 600.0)
    left = QRectF(m, top, left_w, max(height - top - 12, 120.0))
    strip_w = min(max(width * 0.15, 200.0), 290.0)
    strip_x = width - m - strip_w
    pc = QRectF(strip_x, m - 6, strip_w, strip_w * 0.74)
    pc_caption = QRectF(strip_x, pc.bottom() + 4, strip_w, 30)
    server_h = min(max(height * 0.22, 140.0), 210.0)
    server_w = strip_w * 0.72
    server = QRectF(width - m - server_w, height - 34 - server_h, server_w, server_h)
    server_caption = QRectF(width - m - strip_w, height - 32, strip_w, 30)
    status = QRectF(server.left() - 262, height - 32 - 52, 250, 52)
    info_left = left.right() + 32
    info_top = m + 14  # por debajo de la muesca del marco («KYORA · SYS»)
    info = QRectF(info_left, info_top, max(strip_x - 32 - info_left, 200.0), max(status.top() - 14 - info_top, 200.0))
    return DeskLayout(left, pc, pc_caption, server, server_caption, status, info)
