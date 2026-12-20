"""El modelo del escritorio (ver Docs/DISEÑO.md, «El modelo»): la torre de Kyora, una estación de trabajo abierta en cuatro
bandejas que flotan una sobre otra (cada una es un **nivel** con su función: ver desk_levels_data.py), **con el mismo estilo que el modelo del Server** (server_model.py): un solo color, `theme.holo`, líneas de 1 px
con su resplandor, caras casi vacías, puntos en las esquinas, rieles discontinuos, códigos y compartimentos en el frente,
líneas de barrido y el proyector de anillos con su columna de luz. De arriba abajo:

- **Tapa** de cristal.
- **GPU-01**: la tarjeta gráfica con su ventilador, disipador, condensadores, reguladores, bobinas y la cinta de cables.
- **MED-02**: tres archivadores de láminas (voz, vídeo e imágenes), condensadores, pines y el bloque de memoria.
- **DOC-03**: la pila de documentos, el procesador con la esfera, la cinta de cables, la bobina y los pines.
- **CPU-04**: tres procesadores en su zócalo con su ficha encima, las placas de pie y el bloque de láminas del fondo.
- **Peana** con su canal de luz.

Con el cursor encima, un nivel se enciende (`DeskModel.paint(lit=…)`, `level_at`) y un clic lo abre (lo decide desk_scene.py): el
nivel pasa solo a ser la pieza principal de una pantalla dividida (`level_plan`, `DeskModel.paint_level`). Se pinta con el
pincel isométrico (iso_ink.py) en **capas**: lo quieto se pinta una vez
por tamaño (`LAYERS`) y, entre una capa y otra, se dibuja en cada fotograma lo que se mueve (`MOVING`), así lo que está
detrás de una bandeja sigue detrás. Se mueven: el ventilador, los anillos del proyector, la esfera, las fichas y el cubo (que
flotan y dan un saltito), la tapa, la onda de voz, la barra del vídeo, los compartimentos, las luces, los pines, los pulsos
de las cintas de cables y el resplandor, que respira y barre el modelo de abajo arriba.
"""
import math
from dataclasses import dataclass
from itertools import pairwise

from PySide6.QtCore import QLineF, QPointF, QRectF, Qt
from PySide6.QtGui import (
    QFont,
    QImage,
    QLinearGradient,
    QPainter,
    QPainterPath,
    QPixmap,
    QPolygonF,
)

from kyora.ui import iso3d
from kyora.ui.iso_ink import Iso, Mat, box, flat, front_chains, ngon, rounded, swoop

SIDE, CORNER, WALL = 100.0, 15.0, 2.6  # la bandeja: su lado, sus esquinas y el grueso de sus paredes
BASE, STEP = 5.0, 33.0  # a qué altura va la primera y lo que separa una de otra
FLOOR = 2.6  # el suelo de una bandeja, sobre su canto de abajo
LIP, HIGH = 8.5, 18.5  # la pared baja (el recorte) y la alta
LID = BASE + 3 * STEP + 41  # la tapa de cristal
CARD = 11.5  # la ficha de un procesador, sobre el suelo de su bandeja
RING = 97.0  # el radio del anillo mayor del proyector
BREATH_S = 4.5  # una respiración del resplandor
SCAN_STEP = 4  # los píxeles entre dos líneas de barrido (como en el Server)
CODES = ("CPU-04", "DOC-03", "MED-02", "GPU-01")  # de la bandeja de abajo a la de arriba
LIT_BAYS = (6, 4, 7, 5)  # los compartimentos encendidos del frente de cada una (suben y bajan alrededor de esto)
FAN_TURN = 210.0  # los grados por segundo del ventilador
HOP_S, HOP = 5.0, 4.0  # cada cuánto da un salto cada ficha, y cuánto sube
SWEEP_S, SWEEP_SHARE, SWEEP_TALL = 8.0, 0.4, 0.2  # el barrido de luz: cada cuánto, qué parte dura y su alto
FAN_STEP = 2  # los grados entre dos posiciones guardadas del ventilador (con nueve aspas iguales se repite cada 40)
PHASES = 8  # en cuántas fracciones de píxel se guarda una pieza que sube y baja
PIN_GRID = (59, 58, 5, 5, 3.1)  # los pines de la bandeja de la gráfica
DIM = 0.5  # lo que se apaga la torre cuando un nivel está encendido

BODY = Mat(34, 16, 26, 224, 150)  # las piezas
DEEP = Mat(20, 9, 13, 224, 88)  # lo que queda al fondo
PALE = Mat(54, 28, 44, 224, 178)  # lo que más luz recibe
WIRE = Mat(40, 20, 34, 150, 205)  # lo translúcido con la arista encendida
LIVE = Mat(120, 70, 150, 224, 255)  # lo que está encendido
GLASS = Mat(40, 20, 30, 96, 235)  # las paredes de las bandejas: dejan ver lo de dentro


# ---------------------------------------------------------------- dónde va

@dataclass
class ModelPlan:
    area: QRectF  # lo que se pinta: el modelo con su proyector y el aire de su resplandor
    unit: float  # los píxeles de una unidad del modelo
    origin: QPointF  # dónde cae el punto (0, 0, 0)
    body: QRectF  # lo que ocupa el modelo en pantalla, con la peana y la tapa, sin el proyector


def _extent():
    """(izquierda, arriba, derecha, abajo) del modelo con su proyector, en unidades, desde (0, 0, 0)."""
    cx, cy = flat(SIDE / 2, SIDE / 2)
    top = min(flat(a, b, LID)[1] for a, b in box(2, 50, 98, 98, CORNER))
    return cx - RING, top, cx + RING, cy + RING / 2


def model_plan(area):
    """El modelo, tan grande como quepa en `area` y pegado a su esquina de abajo a la izquierda."""
    area = QRectF(area)
    left, top, right, bottom = _extent()
    unit = max(min(area.width() / (right - left), area.height() / (bottom - top)), 0.1)
    origin = QPointF(area.left() - left * unit, area.bottom() - bottom * unit)
    plate = [flat(a, b) for a, b in box(-13, -13, 113, 113, 24)]
    xs, ys = [x for x, _ in plate], [y for _, y in plate]
    body = QRectF(QPointF(origin.x() + min(xs) * unit, origin.y() + top * unit),
                  QPointF(origin.x() + max(xs) * unit, origin.y() + max(ys) * unit))
    whole = QRectF(QPointF(area.left(), origin.y() + top * unit), QPointF(origin.x() + right * unit, area.bottom()))
    seen = whole.adjusted(-24, -24, 24, 24).intersected(QRectF(0, 0, 1e5, 1e5))  # lo de fuera de la pantalla no se pinta
    return ModelPlan(QRectF(seen.toAlignedRect()), unit, origin, body)


def breath(now):
    """La respiración del resplandor, de 0 a 1."""
    return 0.5 + 0.5 * math.sin(2 * math.pi * now / BREATH_S)


# ---------------------------------------------------------------- el proyector

def _projector(iso, z=0.0, radius=RING, beam=True):
    """La luz de la base del holograma, como la del Server: un resplandor y la columna que sube (`beam`)."""
    p, u = iso.p, iso.u
    centre = iso.at(50, 50, z)
    iso.halo(centre, radius * 1.12, 74, 0.5)
    if not beam:
        return
    top = iso.at(50, 50, LID).y()
    beam = QLinearGradient(0, centre.y(), 0, top)
    beam.setColorAt(0.0, iso.ink(30))
    beam.setColorAt(1.0, iso.ink(0))
    low, high = 76 * u, 62 * u  # nace detrás de la peana: no se ve dónde empieza
    p.setPen(Qt.NoPen)
    p.setBrush(beam)
    p.drawPolygon(QPolygonF([centre + QPointF(-low, 0), centre + QPointF(low, 0), QPointF(centre.x() + high, top),
                             QPointF(centre.x() - high, top)]))


def _spokes(angles, inner, outer, turn=0.0):
    """Rayas de un anillo de radio 1: de (ángulo, `inner`) a (ángulo + `turn`, `outer`), en grados."""
    def on_ring(angle, radius):
        return QPointF(math.cos(math.radians(angle)) * radius, math.sin(math.radians(angle)) * radius)
    return [QLineF(on_ring(angle, inner), on_ring(angle + turn, outer)) for angle in angles]


MARKS = ((60, _spokes([k for k in range(0, 360, 2) if k % 10], 1 - 4.2 / RING, 1 - 6.4 / RING)),
         (60, _spokes(range(10, 360, 20), 1 - 4.2 / RING, 1 - 8.2 / RING)),
         (150, _spokes(range(0, 360, 20), 1 - 4.2 / RING, 1 - 8.2 / RING)))
DASHES = _spokes(range(0, 360, 8), 1 - 11 / RING, 1 - 11 / RING, 4)


def _rings(iso, now, z=0.0, radius=RING):
    """Los anillos del proyector, girando: las marcas en un sentido, las rayas y los arcos a otro ritmo."""
    p, radius = iso.p, radius * iso.u
    p.save()
    p.translate(iso.at(50, 50, z))
    p.scale(radius, radius / 2)  # un círculo de radio 1 tumbado en el suelo: dentro, girar es girar
    p.setBrush(Qt.NoBrush)
    p.setPen(iso.pen(150))
    p.drawEllipse(QPointF(0, 0), 1 - 3 / RING, 1 - 3 / RING)  # (los radios son fracciones del anillo mayor)
    for speed, groups in ((5, MARKS), (-8, ((100, DASHES),))):
        p.save()
        p.rotate(now * speed % 360)
        for alpha, lines in groups:
            p.setPen(iso.pen(alpha))
            p.drawLines(lines)
        p.restore()
    p.setPen(iso.pen(220, 2.4))
    for start in (22, 142, 262):  # los tres arcos fuertes
        p.drawArc(QRectF(-1, -1, 2, 2), round((now * 16 - start) % 360 * 16), -40 * 16)
    p.restore()


def _rails(iso, front):
    """Los rieles discontinuos de las esquinas, con un cuadrito a la altura de cada bandeja."""
    p = iso.p
    for a, b in ((-3, -3), (SIDE + 3, SIDE + 3)) if front else ((-3, SIDE + 3),):
        p.setPen(iso.pen(80 if front else 54, 1, Qt.DashLine))
        p.drawLine(iso.at(a, b, 3.6), iso.at(a, b, LID + 2))
        p.setPen(Qt.NoPen)
        p.setBrush(iso.ink(190 if front else 120))
        for k in range(4):
            at = iso.at(a, b, BASE + k * STEP + LIP / 2)
            p.drawRect(QRectF(at.x() - 1.5, at.y() - 1.5, 3, 3))


def _plate(iso):
    """La peana y el canal de luz que rodea la primera bandeja."""
    outline = box(-13, -13, 113, 113, 24, 12)
    iso.prism(outline, 0, 3.6, Mat(44, 22, 18, 200, 220), glow=0.8)
    iso.stroke(iso.poly(box(-10.6, -10.6, 110.6, 110.6, 21.8, 12), 3.6), 70, closed=True)
    channel = iso.poly(box(-5.5, -5.5, 105.5, 105.5, 19, 12), 3.6)
    iso.fill(channel, 46, 150)
    iso.stroke(channel, 235, 1.1, 0.9, closed=True)
    iso.stroke(iso.poly(box(-3, -3, 103, 103, 17, 12), 3.6), 110, closed=True)
    for k in range(9):  # las marcas de los dos lados de delante
        at = 14 + k * 9
        iso.stroke([iso.at(at, -9.6, 3.6), iso.at(at, -7.4, 3.6)], 130)
        iso.stroke([iso.at(107.4, at, 3.6), iso.at(109.6, at, 3.6)], 130)


# ---------------------------------------------------------------- las bandejas

def _tray_height(k):
    """La altura de la pared de la bandeja `k` en cada punto de su contorno (con la curva de su recorte)."""
    if k == 3:
        return lambda a, b: swoop(a, 25, 49, HIGH, LIP)  # el recorte deja ver las aletas de la gráfica
    return lambda a, b: swoop(b, 38, 62, LIP, HIGH)


def _tray_outline(k):
    """(contorno de fuera, el de dentro, altura de cada punto, dónde acaba el tramo de delante)."""
    corners = box(0, 0, SIDE, SIDE, CORNER, 10)
    outer = []
    for i, (a, b) in enumerate(corners):
        na, nb = corners[(i + 1) % len(corners)]
        parts = max(int(math.hypot(na - a, nb - b) / 2), 1)
        outer += [(a + (na - a) * s / parts, b + (nb - b) * s / parts) for s in range(parts)]
    # se empieza en la esquina de la izquierda: primero todo lo de delante y luego lo de detrás
    first = min(range(len(outer)), key=lambda i: outer[i][0] + outer[i][1])
    outer = outer[first:] + outer[:first]
    far = max(range(len(outer)), key=lambda i: outer[i][0] + outer[i][1])
    centre, inner = SIDE / 2, []
    straight = centre - CORNER
    for a, b in outer:
        x, y = a - centre, b - centre
        kx, ky = max(-straight, min(straight, x)), max(-straight, min(straight, y))
        dx, dy = x - kx, y - ky
        size = math.hypot(dx, dy) or 1.0
        inner.append((a - dx / size * WALL, b - dy / size * WALL))
    height = _tray_height(k)
    return outer, inner, [height(a, b) for a, b in outer], far


def _tray_back(iso, k):
    """El suelo de la bandeja y sus paredes del fondo (lo que queda detrás de las piezas)."""
    z = BASE + k * STEP
    outer, inner, highs, far = _tray_outline(k)
    iso.fill(iso.poly(outer, z), 0, 190)
    floor = iso.poly(inner, z + FLOOR)
    iso.fill(floor, 16, 120)
    iso.stroke(floor, 84, closed=True)
    n = len(outer)
    back = [i % n for i in range(far, n + 1)]
    low = [iso.at(*inner[i], z + FLOOR) for i in back]
    high = [iso.at(*inner[i], z + highs[i]) for i in back]
    rim = [iso.at(*outer[i], z + highs[i]) for i in back]
    iso.fill(high + low[::-1], 20)
    iso.fill(rim + high[::-1], 46)
    iso.stroke(rim, 215, 1.1, 0.6)
    iso.stroke(high, 110)


def _tray_front(iso, k):
    """Las paredes de cristal de delante, con su canto, sus puntos, sus ranuras, su código, sus compartimentos y puertos."""
    z = BASE + k * STEP
    outer, inner, highs, far = _tray_outline(k)
    pts, high = outer[:far + 1], [z + h for h in highs[:far + 1]]
    normals = []
    for (a, b), (na, nb) in pairwise(pts):
        size = math.hypot(na - a, nb - b) or 1.0
        normals.append(((nb - b) / size, (a - na) / size))
    top, bottom = iso.strip(pts, normals, z, high, GLASS)
    within = [iso.at(*q, z + h) for q, h in zip(inner[:far + 1], highs)]
    iso.fill(top + within[::-1], 46)
    iso.stroke(within, 120)
    iso.stroke([iso.at(a, b, z + 1.5) for a, b in pts], 60)
    iso.stroke(top, 240, 1.1, 1.0)
    iso.stroke(bottom, 240, 1.1, 1.0)
    for i in (0, -1):
        iso.stroke([top[i], bottom[i]], 200, 1.0, 0.5)
    height = _tray_height(k)
    for a, b in ((CORNER, 0), (SIDE - CORNER, 0), (SIDE, CORNER), (SIDE, SIDE - CORNER)):  # donde empieza cada esquina
        iso.node(iso.at(a, b, z + height(a, b)))
        iso.node(iso.at(a, b, z))
        iso.stroke([iso.at(a, b, z), iso.at(a, b, z + height(a, b))], 70)
    _vents(iso, z, HIGH if k == 3 else LIP)
    _front_panel(iso, k, z)
    if k < 3:
        _ports(iso, z)


def _led(iso, at, share):
    iso.halo(at, 2.2, 150 * share)
    iso.node(at, 1.8, 70 + 185 * share)


def _vents(iso, z, high):
    """Las ranuras de ventilación de la esquina izquierda."""
    p = iso.p
    p.save()
    p.setTransform(iso.on_left(0, 0, z + high), True)
    p.setPen(iso.pen(130))
    p.setBrush(iso.dark(150))
    for k in range(7):
        p.drawRoundedRect(QRectF(16.4 + k * 1.75, 2.2, 0.8, high - 4.4), 0.4, 0.4)
    p.restore()


def _front_panel(iso, k, z):
    """El frente de la bandeja, como el de un módulo del Server: su código y sus compartimentos, apagados."""
    p = iso.p
    p.save()
    p.setTransform(iso.on_left(0, 0, z + LIP), True)
    _text(iso, CODES[k], 37.4, 4.4, 2.7, 240, 0, mono=True)
    p.setPen(iso.pen(90))
    p.setBrush(Qt.NoBrush)
    for i in range(10):
        p.drawRect(_bay(i))
        p.fillRect(QRectF(_bay(i).left() + 0.8, 2.6, 0.9, 0.55), iso.ink(80))
    p.restore()


def _bay(i):
    return QRectF(48.5 + i * 3.6, 2.0, 2.5, 4.8)


def _activity(iso, now, levels=range(4)):
    """Lo que se enciende en el frente de las bandejas `levels`: los compartimentos, que suben y bajan, y las dos luces."""
    p = iso.p
    for k in levels:
        z = BASE + k * STEP
        level = LIT_BAYS[k] + 1.7 * math.sin(now * 1.1 + k * 1.9) + 0.9 * math.sin(now * 2.7 + k * 4.1)
        p.save()
        p.setTransform(iso.on_left(0, 0, z + LIP), True)
        p.setBrush(Qt.NoBrush)
        for i in range(10):
            share = max(0.0, min(1.0, level - i))
            if share > 0.02:
                p.fillRect(_bay(i).adjusted(0.5, 1.7, -0.5, -0.5), iso.ink(205 * share))
                p.fillRect(QRectF(_bay(i).left() + 0.8, 2.6, 0.9, 0.55), iso.ink(255 * share))
                p.setPen(iso.pen(190 * share))
                p.drawRect(_bay(i))
        p.restore()
        if k < 3:
            _led(iso, iso.at(SIDE, 46.5, z + 5.4), 0.65 + 0.35 * math.sin(now * 2 + k))
            busy = math.sin(now * 9 + k * 2) + math.sin(now * 5.3 + k * 5) > 0  # la de actividad: a destellos
            _led(iso, iso.at(SIDE, 49.4, z + 5.4), 1.0 if busy else 0.25)


def _ports(iso, z):
    """Los cuatro puertos de la pared derecha."""
    p = iso.p
    p.save()
    p.setTransform(iso.on_right(SIDE, 0, z + 8.6), True)
    for k in range(4):
        left = 53.5 + k * 8.2
        p.setPen(iso.pen(200))
        p.setBrush(iso.dark(215))
        p.drawPolygon(QPolygonF([QPointF(left, 0.6), QPointF(left + 6, 0.6), QPointF(left + 6, 2.2),
                                 QPointF(left + 5, 3.2), QPointF(left + 1, 3.2), QPointF(left, 2.2)]))
        p.setPen(iso.pen(120))
        p.drawLine(QPointF(left + 1.3, 1.75), QPointF(left + 4.7, 1.75))
    p.restore()


# ---------------------------------------------------------------- piezas que se repiten

def _tracks(iso, f, lines):
    """Pistas de circuito en el suelo de una bandeja, con un punto al final."""
    for points in lines:
        poly = iso.poly(points, f)
        iso.stroke(poly, 74)
        for end in (poly[0], poly[poly.count() - 1]):
            iso.node(end, 1.1, 170)


def _pins(iso, f, a0, b0, cols, rows, step=3.1, size=1.7, tall=3.6):
    """Una cuadrícula de pines, de lejos a cerca."""
    mat = Mat(40, 18, 96, 224, 135)
    for i in range(cols):
        for j in reversed(range(rows)):
            a, b = a0 + i * step, b0 + j * step
            iso.prism(box(a, b, a + size, b + size), f, f + tall, mat)


def _capsule(iso, f, a0, b0, a1, b1, tall=5.5, mat=BODY):
    """Una bobina: una base y su tapa en forma de cápsula, con una ranura entre las dos."""
    r = min(a1 - a0, b1 - b0) / 2
    iso.prism(box(a0, b0, a1, b1, r, 10), f, f + tall * 0.45, DEEP)
    iso.prism(box(a0, b0, a1, b1, r, 10), f + tall * 0.58, f + tall, mat)
    iso.stroke(iso.poly(box(a0 + 1.6, b0 + 1.6, a1 - 1.6, b1 - 1.6, r, 10), f + tall), 80, closed=True)


def _caps(iso, f, a, b, count=3, size=5.0):
    """Una bandejita con condensadores en fila (a lo largo de b), con sus cantos redondos."""
    long = count * (size + 0.7) + 1.4
    iso.prism(box(a, b, a + size + 2.6, b + long, 3.2, 8), f, f + 1.8, DEEP)
    for k in reversed(range(count)):
        at = b + 1.1 + k * (size + 0.7)
        iso.prism(box(a + 1.3, at, a + 1.3 + size, at + size, 1.7, 6), f + 1.8, f + 5.4, BODY)


def _laminas(iso, a0, a1, bs, low, high, round_top=2.0):
    """Láminas de pie, una detrás de otra (`bs`: dónde va cada una, de cerca a lejos): solo se enciende su canto y la de
    delante."""
    for k, b in reversed(list(enumerate(bs))):
        shape = [(a0, low), (a1, low), (a1, high), (a0, high)]
        poly = QPolygonF([iso.at(a, b, h) for a, h in rounded(shape, [0, 0, round_top, round_top])])
        iso.fill(poly, 24 if k == 0 else 8, 214 if k == 0 else 110)
        iso.stroke(poly, 215 if k == 0 else 62, 1.0, 0.5 if k == 0 else 0.0, closed=True)
        iso.stroke([iso.at(a1, b, low), iso.at(a1, b, high - round_top)], 235 if k == 0 else 165)


def _socket(iso, f, a, b, core=120):
    """Un procesador en su zócalo: la placa, los escalones octogonales y el núcleo encendido."""
    turn = math.pi / 8
    iso.prism(box(a - 13, b - 13, a + 13, b + 13, 1.2, 3), f, f + 0.9, DEEP)
    for da, db in ((-11, 9.6), (-11, -12), (9.6, 9.6), (9.6, -12)):
        iso.prism(box(a + da, b + db, a + da + 1.8, b + db + 1.8), f + 0.9, f + 2.2, BODY)
    iso.prism(ngon(a, b, 12.6, 8, turn), f + 0.9, f + 3.6, BODY)
    # las garras que lo sujetan, en las dos caras de delante
    for k in (-5.4, 2.6):
        iso.prism(box(a + k, b - 13.4, a + k + 3.0, b - 10.6), f + 0.9, f + 2.4, PALE)
        iso.prism(box(a + 10.6, b + k, a + 13.4, b + k + 3.0), f + 0.9, f + 2.4, PALE)
    iso.prism(ngon(a, b, 9.8, 8, turn), f + 3.6, f + 5.8, PALE, nodes=True)
    iso.halo(iso.at(a, b, f + 6), 11, 70, 0.55)
    iso.prism(ngon(a, b, 5.6, 28), f + 5.8, f + 7.4, LIVE, glow=0.8)
    iso.fill(iso.poly(ngon(a, b, 3.9, 28), f + 7.4), core)


def _sheet(a, b):
    return box(a - 9.6, b - 9.6, a + 9.6, b + 9.6)


def _card(iso, h, a, b, emblem):
    """La ficha de un procesador, a la altura `h`, con su emblema."""
    sheet = iso.poly(_sheet(a, b), h)
    iso.fill(sheet, 26, 170)
    iso.stroke(sheet, 240, 1.1, 0.9, closed=True)
    for corner in sheet:
        iso.node(corner, 1.5)
    p = iso.p
    p.save()
    p.setTransform(iso.on_top(a, b, h), True)
    emblem(iso, p)
    p.restore()


# ---------------------------------------------------------------- CPU-04: los procesadores

def _emblem_swirl(iso, p):
    """Dos gotas que giran una en torno a la otra."""
    p.setPen(iso.pen(250, 1.1))
    p.setBrush(iso.ink(96))
    for turn in (20, 200):
        p.save()
        p.rotate(turn)
        drop = QPainterPath(QPointF(-5.6, 0.4))
        drop.cubicTo(-5.4, -5.6, 3.6, -7.0, 5.6, -1.0)
        drop.cubicTo(3.0, -3.2, 0.2, -2.6, -0.4, -0.5)
        drop.cubicTo(-1.4, 1.6, -4.4, 2.4, -5.6, 0.4)
        p.drawPath(drop)
        p.restore()


def _emblem_burst(iso, p):
    """Un destello de doce rayos."""
    p.setPen(iso.pen(250, 1.8))
    for k in range(12):
        angle = math.radians(k * 30 + 8)
        reach = 6.8 if k % 2 == 0 else 5.4
        way = QPointF(math.cos(angle), math.sin(angle))
        p.drawLine(way * 1.5, way * reach)


def _emblem_knot(iso, p):
    """Un nudo de seis lazos."""
    p.setBrush(Qt.NoBrush)
    p.setPen(iso.pen(250, 1.2))
    for k in range(6):
        p.save()
        p.rotate(k * 60)
        loop = QPainterPath(QPointF(-1.5, -2.5))
        loop.lineTo(1.9, -4.4)
        loop.cubicTo(4.4, -5.8, 7.2, -2.8, 5.4, -0.6)
        loop.lineTo(3.0, 0.8)
        p.drawPath(loop)
        p.restore()


def _processors(iso, f):
    _tracks(iso, f, (((34, 34), (34, 44), (40, 50), (56, 50)), ((8, 36), (8, 60), (20, 72), (44, 72)),
                     ((66, 34), (66, 40), (70, 44)), ((46, 34), (46, 42), (52, 48), (60, 48)),
                     ((12, 40), (12, 58), (22, 68), (44, 68)), ((98, 30), (90, 38), (86, 38))))
    for a in (33.5, 66.5):  # las juntas entre los tres zócalos
        iso.stroke([iso.at(a, 3.2, f), iso.at(a, 36, f)], 90)
    # el bloque de láminas del fondo, en su cajón con recorte
    iso.prism(box(38, 60, 92, 95, 2.5), f, f + 3.6, DEEP)
    _laminas(iso, 41, 89, [63 + k * 2.05 for k in range(15)], f + 3.6, f + 27, round_top=1.0)
    drawer = [(60, f), (95, f), (95, f + 15.5)] + [(b, swoop(b, 74, 90, f + 7.5, f + 15.5)) for b in range(92, 58, -2)]
    iso.along_a(drawer, 89.6, 91.6, Mat(34, 16, 40, 170, 165))
    # las placas, de pie
    for k, (a, tall) in enumerate(((56, 15), (62, 16.5), (68, 18), (74, 18), (80, 17))):
        card = [(a, f), (a + 4.6, f), (a + 4.6, f + tall - 2.6), (a + 2.6, f + tall), (a, f + tall)]
        b = 45.5 - k * 0.8
        iso.along_b(card, b, b + 4, WIRE)
        for j in range(3):  # sus chips
            chip = f + 3 + j * 4
            iso.stroke([iso.at(a + 1.1, b, chip), iso.at(a + 3.5, b, chip), iso.at(a + 3.5, b, chip + 2.6),
                        iso.at(a + 1.1, b, chip + 2.6)], 110, closed=True)
    iso.prism(box(84, 42, 91.5, 49.5), f, f + 4.4, PALE, glow=0.4, nodes=True)
    iso.halo(iso.at(87.7, 45.7, f + 6), 6, 110)
    for a, _emblem in CHIPS:
        _socket(iso, f, a, 19, 90)


CHIPS = ((17, _emblem_swirl), (50, _emblem_burst), (83, _emblem_knot))


def hop(now, turn=0.0):
    """Lo que sube una pieza que flota: un vaivén suave y, cada `HOP_S` segundos, un salto con un rebote pequeño. `turn` (0 a
    1) la adelanta, para que salten una detrás de otra."""
    t = (now / HOP_S + 1.0 - turn) % 1.0 * HOP_S
    drift = 0.55 * math.sin(2 * math.pi * t / HOP_S)
    for start, wide, tall in ((0.0, 0.62, 1.0), (0.62, 0.34, 0.26)):
        if start <= t < start + wide:
            s = (t - start) / wide
            return drift + HOP * tall * 4 * s * (1 - s)
    return drift


def _floating_chips(iso, now, stamps):
    """Las fichas, que flotan y saltan una detrás de otra, sus núcleos, que laten, y el cubo, que salta el último."""
    f = BASE + FLOOR
    high = f + CARD + 0.6
    cube = box(86, 44, 89.5, 47.5)
    stamps.lifted(iso, "cubo", iso.around(cube, f + 4.4, f + 7.4), max(hop(now, 0.36), 0.0),
                  lambda iso: iso.prism(cube, f + 4.4, f + 7.4, LIVE))
    for k, (a, emblem) in enumerate(CHIPS):
        lift = hop(now, k * 0.12)
        iso.fill(iso.poly(ngon(a, 19, 3.9, 28), f + 7.4), 60 + 130 * min(max(lift / HOP, 0.0) + 0.3 * breath(now + k), 1.0))
        stamps.lifted(iso, f"ficha {k}", iso.around(_sheet(a, 19), high, high), lift,
                      lambda iso, a=a, emblem=emblem: _card(iso, high, a, 19, emblem))


# ---------------------------------------------------------------- DOC-03: los documentos y la esfera

def _documents(iso, f):
    p = iso.p
    _tracks(iso, f, (((66, 40), (70, 44), (70, 56), (64, 62), (50, 62)), ((96, 34), (90, 40), (90, 48)),
                     ((60, 70), (48, 70), (44, 74), (30, 74)), ((62, 66), (46, 66), (40, 72), (30, 72))))
    # los bloques del fondo, escalonados
    for a0, a1, tall in ((34, 44, 15), (46, 56, 19), (58, 68, 24)):
        iso.prism(box(a0, 84, a1, 96), f, f + tall, DEEP)
        iso.prism(box(a0 + 2, 81.5, a1 - 2, 84), f, f + tall * 0.7, BODY)
    iso.along_a([(80, f), (96, f), (96, f + 27), (90, f + 27), (90, f + 21), (86, f + 21), (86, f + 12), (80, f + 12)],
                72, 84, BODY)
    iso.prism(box(86, 84, 93, 95), f, f + 13, DEEP)
    _pins(iso, f, 62, 64, 6, 4)
    # la pila de documentos: láminas con su canto encendido
    a0, b0, a1, b1 = 4, 5, 62, 47
    sheets, thick = 8, 1.8
    outline = box(a0, b0, a1, b1, 3.4, 6)
    for k in range(sheets):
        h = f + 0.6 + k * thick
        for pts, normals in front_chains(outline):
            top, bottom = iso.strip(pts, normals, h, h + 0.9, Mat(70, 36, 0, 224))
            iso.stroke(bottom, 70)
            iso.stroke(top, 210)
        iso.fill(iso.poly(outline, h + 0.9), 22 if k == sheets - 1 else 6, 224)
    top = f + 0.6 + (sheets - 1) * thick + 0.9
    iso.stroke(iso.poly(outline, top), 235, 1.1, 0.8, closed=True)
    p.save()
    p.setTransform(iso.on_top(a0, b1, top), True)  # x de 0 a 58, y de 0 (lejos) a 42 (cerca)

    def block(x, y, w, h, lines, fill=20):
        p.setPen(iso.pen(150))
        p.setBrush(iso.ink(fill))
        p.drawRect(QRectF(x, y, w, h))
        p.setPen(iso.pen(190))
        for k in range(lines):
            at = y + 2 + k * (h - 4) / max(lines - 1, 1)
            p.drawLine(QPointF(x + 1.8, at), QPointF(x + w - (1.8 if k % 3 else 4.4), at))

    block(3, 3.5, 17, 15, 5)
    block(3, 22, 17, 16, 5)
    block(23, 3.5, 11, 14, 4, 44)
    block(23, 21, 15, 17, 6, 44)
    block(37, 3.5, 17.5, 8, 3)
    block(41, 15, 13.5, 10, 3)
    p.setPen(iso.pen(170))
    p.setBrush(Qt.NoBrush)
    p.drawPolyline(QPolygonF([QPointF(41, 35), QPointF(45, 35), QPointF(47, 30), QPointF(54.5, 30)]))
    p.setBrush(iso.ink(255))
    p.setPen(Qt.NoPen)
    p.drawEllipse(QPointF(41, 35), 0.9, 0.9)
    p.restore()
    # la bobina con su cinta de cables
    iso.prism(box(72, 45, 95, 61, 5, 8), f, f + 5.4, DEEP)
    _capsule(iso, f + 5.4, 73.5, 46.5, 93.5, 59.5, 6.2, PALE)
    for wire in _wires_docs(f):
        iso.cable(wire, 190, 0.6)
    # el procesador con la esfera
    _socket(iso, f, 82, 18)


def _wires_docs(f):
    return [[(a, 47.2, f + 9.4), (a, 44.4, f + 9.6), (a, 42.6, f + 7.8), (a, 41.8, f + 3.4), (a, 39.4, f + 0.8),
             (a, 34.4, f + 0.5)] for a in (74.5 + k * 1.7 for k in range(8))]


def _pulses(iso, wires, now):
    """Un punto de luz que recorre cada cable, cada uno a su tiempo."""
    for k, wire in enumerate(wires):
        share = (now * 0.55 + k * 0.37) % 1.4
        if share < 1.0:
            iso.node(iso.path(wire).pointAtPercent(share), 1.9, 255 * math.sin(math.pi * share) ** 0.5)


def _thinking(iso, now, _stamps):
    """La esfera, que gira, sube y baja, y los pulsos de la cinta de al lado."""
    f = BASE + STEP + FLOOR
    _pulses(iso, _wires_docs(f), now)
    _orb(iso, iso.at(82, 18, f + 17 + 0.7 * math.sin(now * 1.3)), 8.2, now * 0.7)


def _orb(iso, centre, radius, turn):
    """Una esfera de cristal con una malla de triángulos dentro, girada `turn` radianes."""
    p, r = iso.p, radius * iso.u
    iso.halo(centre, radius * 1.8, 46)
    p.setPen(iso.pen(220, 1.1))
    p.setBrush(iso.ink(26))
    p.drawEllipse(centre, r, r)
    golden = (1 + math.sqrt(5)) / 2
    raw = [q for s in (-1, 1) for t in (-golden, golden) for q in ((0, s, t), (s, t, 0), (t, 0, s))]
    size = math.sqrt(1 + golden * golden)
    spun = []
    for x, y, z in raw:
        x, y, z = x / size, y / size, z / size
        x, z = x * math.cos(turn) + z * math.sin(turn), -x * math.sin(turn) + z * math.cos(turn)
        y, z = y * math.cos(0.42) - z * math.sin(0.42), y * math.sin(0.42) + z * math.cos(0.42)
        spun.append((x, y, z))
    spots = [centre + QPointF(x, y) * (r * 0.84) for x, y, _z in spun]
    for i, one in enumerate(spun):
        for j in range(i + 1, len(spun)):
            if math.dist(one, spun[j]) < 1.1:
                iso.stroke([spots[i], spots[j]], 130 + 110 * (one[2] + spun[j][2]) / 2)
    for spot, (_x, _y, z) in zip(spots, spun):
        if z > -0.2:
            iso.node(spot, 1.5)


# ---------------------------------------------------------------- MED-02: voz, vídeo e imágenes

def _badge(iso, p, x, y, r):
    """El botón redondo de cada archivador."""
    p.setPen(iso.pen(245, 1.2))
    p.setBrush(iso.dark(215))
    p.drawEllipse(QPointF(x, y), r, r)


def _voice(iso, p, now):
    heights = (1.2, 2.6, 1.6, 4.4, 2.4, 6.4, 8.6, 4.6, 7.4, 3.0, 5.4, 9.2, 5.8, 3.2, 6.6, 4.0, 2.2, 4.8, 2.8, 1.6, 3.4, 1.8, 1.0)
    p.setPen(iso.pen(215, 1.3))
    for k, h in enumerate(heights):
        h *= 0.62 + 0.38 * math.sin(now * 5 + k * 0.9) * math.sin(now * 2.1 + k * 0.35)  # como si alguien hablara
        p.drawLine(QPointF(1.4 + k * 1.02, 8.6 - h / 2), QPointF(1.4 + k * 1.02, 8.6 + h / 2))
    _badge(iso, p, 6.6, 12.6, 3.5)
    p.setPen(iso.pen(250))
    p.setBrush(iso.ink(230))
    p.drawRoundedRect(QRectF(5.7, 10.3, 1.8, 3.1), 0.9, 0.9)
    p.setBrush(Qt.NoBrush)
    p.drawArc(QRectF(4.9, 10.9, 3.4, 3.4), 180 * 16, 180 * 16)
    p.drawLine(QPointF(6.6, 14.3), QPointF(6.6, 15.2))


def _video(iso, p, now):
    p.setPen(iso.pen(220))
    p.setBrush(Qt.NoBrush)
    p.drawRect(QRectF(2.2, 5.6, 21.4, 4.6))
    played = now * 0.9 % 10.5  # la barra, por segmentos como las del Server: se llena y vuelve a empezar
    for k in range(9):
        p.fillRect(QRectF(3.0 + k * 2.28, 6.4, 1.6, 3.0), iso.ink(50 + 170 * max(0.0, min(1.0, played - k))))
    _badge(iso, p, 6.6, 12.6, 3.5)
    p.setPen(Qt.NoPen)
    p.setBrush(iso.ink(250))
    p.drawPolygon(QPolygonF([QPointF(5.5, 10.6), QPointF(8.9, 12.6), QPointF(5.5, 14.6)]))


def _photo(iso, p):
    p.setPen(iso.pen(190))
    p.setBrush(Qt.NoBrush)
    p.drawRect(QRectF(2.2, 1.6, 21.6, 14.6))
    p.setPen(iso.pen(240, 1.1))
    p.setBrush(iso.ink(70))
    p.drawEllipse(QPointF(19.6, 4.8), 1.8, 1.8)
    p.drawPolygon(QPolygonF([QPointF(5.0, 14.6), QPointF(11.4, 6.2), QPointF(14.9, 10.9), QPointF(17.6, 8.2),
                             QPointF(22.6, 14.6)]))
    _badge(iso, p, 6.6, 12.8, 3.5)
    star = QPainterPath(QPointF(6.6, 10.4))
    for x, y in ((9.0, 12.8), (6.6, 15.2), (4.2, 12.8), (6.6, 10.4)):
        star.quadTo(QPointF(6.6, 12.8), QPointF(x, y))
    p.setPen(Qt.NoPen)
    p.setBrush(iso.ink(250))
    p.drawPath(star)


def _media(iso, f):
    p = iso.p
    _tracks(iso, f, (((40, 46), (40, 56), (48, 64), (62, 64)), ((10, 46), (10, 70), (20, 80), (44, 80)),
                     ((14, 46), (14, 66), (24, 76), (44, 76)), ((98, 40), (90, 48), (90, 60))))
    # el bloque de memoria del fondo
    iso.prism(box(54, 70, 92, 95, 2.4, 6), f, f + 3.2, DEEP)
    iso.prism(box(56, 72, 90, 93, 2.6, 6), f + 3.2, f + 12.5, BODY, glow=0.3)
    p.save()
    p.setTransform(iso.on_top(56, 93, f + 12.5), True)
    p.setPen(iso.pen(90))
    p.setBrush(Qt.NoBrush)
    p.drawRect(QRectF(2, 2, 30, 17))
    _text(iso, "RAM", 19, 13.4, 5.6, 60, 235)
    p.restore()
    for k in range(6):
        iso.prism(box(90.5, 73 + k * 3.3, 92.2, 74.6 + k * 3.3), f + 3.2, f + 4.6, PALE)
    _caps(iso, f, 38, 66, 3, 4.4)
    _caps(iso, f, 44.5, 46, 3, 4.2)
    _capsule(iso, f, 60, 48, 70, 66, 7.5)
    _pins(iso, f, 76, 47, 5, 5, 3.0)
    # los tres archivadores de láminas
    for a in (5, 36.5, 68):
        iso.prism(box(a - 1.6, 3.6, a + 26.6, 41, 2.2, 5), f, f + 2.6, DEEP)
        _laminas(iso, a, a + 25, [5.6 + k * 2.85 for k in range(12)], f + 2.6, f + 29)
        if a == 68:
            _on_front(iso, a, lambda: _photo(iso, p))
        # el costado del cajón, con su recorte
        lip = [(4.2, f + 4.6), (4.2, f), (41, f), (41, f + 14)]
        lip += [(b, swoop(b, 14, 36, f + 4.6, f + 14)) for b in range(40, 4, -2)]
        iso.along_a(lip, a + 25.8, a + 27.0, Mat(34, 16, 40, 130, 165))


def _on_front(iso, a, picture):
    """Pinta en el plano de la lámina de delante del archivador que empieza en `a`."""
    iso.p.save()
    iso.p.setTransform(iso.on_left(a, 5.5, BASE + 2 * STEP + FLOOR + 26.6), True)
    picture()
    iso.p.restore()


def _text(iso, text, x, y, size, fill, line, mono=False):
    """Un texto centrado en (x, y) del plano en que se está pintando, con mayúsculas de `size` unidades de alto."""
    font = QFont("IBM Plex Mono" if mono else "Space Grotesk")
    font.setPixelSize(100)
    font.setWeight(QFont.Bold if mono else QFont.DemiBold)
    path = QPainterPath()
    path.addText(0, 0, font, text)
    bounds = path.boundingRect()
    p = iso.p
    p.save()
    p.translate(x, y)
    scale = size / 70  # las mayúsculas miden unos 70 de cada 100
    p.scale(scale, scale)
    p.translate(-bounds.center())
    p.setPen(iso.pen(line) if line else Qt.NoPen)
    p.setBrush(iso.ink(fill))
    p.drawPath(path)
    p.restore()


# ---------------------------------------------------------------- GPU-01: la gráfica

def _board(iso, f):
    """Lo que hay detrás de la gráfica: disipador, condensadores, pines, reguladores, bobinas y la cinta."""
    p = iso.p
    _tracks(iso, f, (((10, 46), (10, 48), (30, 48)), ((34, 78), (60, 78), (64, 74)), ((34, 80), (62, 80), (68, 74)),
                     ((88, 48), (80, 48), (76, 52))))
    # los cuatro reguladores del fondo, con sus muescas y su pestaña
    for k in range(4):
        a = 9 + k * 18.5
        iso.prism(box(a + 1, 82, a + 17, 97), f, f + 5, DEEP)
        shape = [(a, f + 5), (a + 2.4, f + 5), (a + 2.4, f + 7.4), (a + 4.8, f + 7.4), (a + 4.8, f + 5), (a + 8, f + 5),
                 (a + 8, f + 7.4), (a + 10.4, f + 7.4), (a + 10.4, f + 5), (a + 16.6, f + 5), (a + 16.6, f + 13),
                 (a, f + 13)]
        iso.along_b(shape, 81, 96, BODY)
        iso.stroke(iso.poly(box(a + 2.4, 83.4, a + 14.2, 93.6), f + 13), 74, closed=True)
        iso.prism(box(a + 16.6, 81, a + 18, 97), f + 3, f + 14.4, PALE)
        for da in (6, 8):
            iso.cable([(a + da, 80.8, f + 5), (a + da, 76, f + 2), (a + da, 71, f + 0.4)], 90)
    # el disipador de aletas curvas
    iso.prism(box(6, 45, 32, 77, 1.2, 4), f, f + 2.2, DEEP)
    for k in range(9):
        a = 7 + k * 2.75
        fin = [(46, f + 2), (76, f + 2), (76, f + 14.5)]
        fin += [(b, swoop(b, 54, 66, f + 7.5, f + 14.5)) for b in range(74, 44, -2)]
        iso.along_a(fin, a, a + 1.2, Mat(34, 16, 60, 224, 140))
    _caps(iso, f, 36, 50, 3, 5)
    _caps(iso, f, 46, 60, 3, 5)
    _capsule(iso, f, 35.5, 69, 43, 79, 3.6, DEEP)
    # la placa de los pines, con su curva, y el cubo encendido
    iso.prism(rounded([(54, 44), (84, 44), (84, 50), (76, 58), (76, 74), (56, 74)], [1, 1, 5, 5, 5, 2], 8), f, f + 3.4, DEEP)
    _pins(iso, f + 3.4, *PIN_GRID)
    iso.halo(iso.at(64, 49, f + 6), 9, 90)
    for a, b in ((60.2, 50.2), (60.2, 45.6), (65.2, 50.2), (65.2, 45.6)):
        iso.prism(box(a, b, a + 3.2, b + 3.2), f + 3.4, f + 8.4, LIVE)
    # la cinta de cables
    iso.prism(box(80, 76, 84, 92), f, f + 10, BODY)
    for wire in _wires_gpu(f):
        iso.cable(wire, 190, 0.6)
    # las bobinas y la caja junto a la gráfica
    for a in (79, 88.5):
        _capsule(iso, f, a, 60, a + 8, 74.5, 6)
    iso.prism(box(86, 43.5, 96.5, 55), f, f + 10.5, BODY, nodes=True)
    p.save()
    p.setTransform(iso.on_top(86, 55, f + 10.5), True)
    for i in range(4):
        for j in range(4):
            p.fillRect(QRectF(2.0 + i * 1.8, 2.0 + j * 2.1, 1.0, 1.0), iso.ink(200 if (i * 3 + j) % 4 else 70))
    p.restore()


def _wires_gpu(f):
    return [[(84, b, f + 8.6), (87, b, f + 8.8), (89, b, f + 6.8), (90, b, f + 3), (92.5, b, f + 0.7), (96, b, f + 0.4)]
            for b in (77.3 + k * 1.75 for k in range(8))]


def _pin_lights(iso, f, now):
    """Una ola de luz que cruza los pines."""
    a0, b0, cols, rows, step = PIN_GRID
    for i in range(cols):
        for j in range(rows):
            share = max(math.sin(now * 2.2 - (i + j) * 0.75), 0.0) ** 3
            if share > 0.03:
                a, b = a0 + i * step, b0 + j * step
                iso.fill(iso.poly(box(a, b, a + 1.7, b + 1.7), f + 7.0), 220 * share)


def _media_motion(iso, now):
    """La onda de voz y la barra del vídeo de los archivadores de MED-02."""
    _on_front(iso, 5, lambda: _voice(iso, iso.p, now))
    _on_front(iso, 36.5, lambda: _video(iso, iso.p, now))


def _gpu_motion(iso, now, stamps):
    """Lo que se mueve en GPU-01: el ventilador, la ola de los pines, los pulsos de la cinta y la tapa que flota."""
    f = BASE + 3 * STEP + FLOOR
    spin = int(now * FAN_TURN % (360 / BLADES) // FAN_STEP) * FAN_STEP
    a, b, h, radius, _hub = FAN
    stamps.put(iso, f"ventilador {spin}", iso.around(box(a - radius, b - radius, a + radius, b + radius), h, h),
               lambda iso: _fan(iso, spin))
    _pin_lights(iso, f, now)
    _pulses(iso, _wires_gpu(f), now + 0.5)


def _lid_motion(iso, now, stamps):
    stamps.lifted(iso, "tapa", iso.around(LID_BOX, LID - 1.4, LID), 1.1 * math.sin(now * 0.9), _lid)


def _running(iso, now, stamps):
    """Lo que se mueve de las dos bandejas de arriba y de los frentes (en la torre entera): nada lo tapa."""
    _media_motion(iso, now)
    _gpu_motion(iso, now, stamps)
    _activity(iso, now)
    _lid_motion(iso, now, stamps)


def _gpu(iso, f):
    """La tarjeta gráfica: el cuerpo con sus aletas a la vista, las placas en aspa y el ventilador."""
    p = iso.p
    a0, b0, a1, b1, low, high = 3.4, 3.4, 96.6, 41.5, f + 0.6, f + 24.5
    mid_a, mid_b = 50.0, (b0 + b1) / 2
    # el soporte metálico de atrás
    iso.prism(box(1.6, 30, 2.8, 42.5), f + 6, f + 28, BODY)
    iso.prism(box(1.6, 38, 12, 42.8), f + 22, f + 27.4, BODY)
    iso.prism(box(a0, b0, a1, b1, 7.5, 10), low, high, Mat(26, 12, 14, 235, 240), glow=0.8)
    # las aletas de la cara izquierda
    p.save()
    p.setTransform(iso.on_left(0, b0, high), True)
    p.setPen(iso.pen(150))
    p.setBrush(iso.dark(200))
    p.drawRect(QRectF(25, 1.4, 38, high - low - 2.2))
    p.setPen(iso.pen(140))
    for k in range(22):
        x = 26.6 + k * 1.66
        p.drawLine(QPointF(x, 1.4), QPointF(x, high - low - 0.8))
    p.setPen(iso.pen(60))  # las juntas del resto del cuerpo
    p.drawLine(QPointF(66, 3.2), QPointF(88, 3.2))
    p.drawLine(QPointF(66, high - low - 8), QPointF(88, high - low - 8))
    p.restore()
    # el hueco del ventilador, con sus aletas finas
    bay = rounded([(69, b0 + 1.2), (a1 - 1.2, b0 + 1.2), (a1 - 1.2, b1 - 1.2), (69, b1 - 1.2), (mid_a + 2, mid_b)],
                  [1, 6.4, 6.4, 1, 1.5], 8)
    face = iso.poly(bay, high)
    iso.fill(face, 0, 200)
    p.save()
    clip = QPainterPath()
    clip.addPolygon(face)
    p.setClipPath(clip, Qt.IntersectClip)
    for k in range(26):
        x = 52 + k * 1.75
        iso.stroke([iso.at(x, b0, high), iso.at(x, b1, high)], 64)
    p.restore()
    iso.stroke(face, 130, closed=True)
    # las placas en aspa: el canal que las separa queda entre ellas
    left = rounded([(a0 + 1, b0 + 1), (28.2, b0 + 1), (mid_a - 1.6, mid_b), (32.4, b1 - 1), (a0 + 1, b1 - 1)],
                   [6.4, 1, 1.5, 1, 6.4], 8)
    far = [(34.8, b1 - 1), (mid_a, mid_b + 1.8), (66.2, b1 - 1)]
    near = [(30.4, b0 + 1), (66.2, b0 + 1), (mid_a, mid_b - 1.8)]
    for plate in (far, left, near):
        iso.prism(plate, high, high + 1.5, Mat(60, 30, 30, 200, 235), glow=0.6)
        x, y = sum(a for a, _ in plate) / len(plate), sum(b for _, b in plate) / len(plate)
        iso.stroke(iso.poly([(x + (a - x) * 0.9, y + (b - y) * 0.9) for a, b in plate], high + 1.5), 64, closed=True)
    for a, b in (*far, *near, (28.2, b0 + 1), (mid_a - 1.6, mid_b), (32.4, b1 - 1)):
        iso.node(iso.at(a, b, high + 1.5), 1.4)


FAN = (77.4, 22.45, BASE + 3 * STEP + FLOOR + 24.5, 17.2, 5.6)  # su centro (a, b), su altura, su radio y el del buje
BLADES = 9


def _fan(iso, spin):
    """El ventilador, girado `spin` grados: el aro, nueve aspas curvas y el buje. La luz no gira: cada aspa se enciende al
    pasar por arriba a la izquierda."""
    p = iso.p
    a, b, h, radius, hub = FAN
    p.save()
    p.setTransform(iso.on_top(a, b, h), True)
    p.setBrush(iso.dark(215))
    for alpha, width in ((22, 6.0), (52, 3.0), (245, 1.2)):  # el aro, con el resplandor de una arista
        p.setPen(iso.pen(alpha, width))
        p.drawEllipse(QPointF(0, 0), radius + 0.9, radius + 0.9)
    for k in range(BLADES):
        turn = (k * 360 / BLADES + spin) % 360
        p.save()
        p.rotate(turn)
        blade = QPainterPath(QPointF(hub * 0.92, -1.6))
        blade.cubicTo(hub + 3.2, -5.2, radius - 5.2, -8.4, radius * 0.86, -7.8)
        blade.cubicTo(radius * 0.97, -5.0, radius * 1.0, -2.0, radius * 0.985, 1.0)
        blade.cubicTo(radius - 4.6, -1.2, hub + 3.4, 0.2, hub * 0.95, 2.4)
        blade.closeSubpath()
        bright = 0.5 + 0.5 * math.cos(math.radians(turn - 205))  # la luz viene de arriba a la izquierda
        p.setBrush(iso.ink(16 + 46 * bright))
        p.setPen(iso.pen(195))
        p.drawPath(blade)
        rib = QPainterPath(QPointF(hub + 1.4, -1.2))  # el nervio de cada aspa
        rib.cubicTo(hub + 4.4, -3.4, radius - 5.0, -5.0, radius * 0.93, -3.8)
        p.setBrush(Qt.NoBrush)
        p.setPen(iso.pen(70))
        p.drawPath(rib)
        p.restore()
    p.restore()
    iso.prism(ngon(a, b, hub, 40), h - 0.4, h + 1.5, PALE, glow=0.5)
    for share, alpha in ((0.66, 120), (0.3, 220)):
        iso.stroke(iso.poly(ngon(a, b, hub * share, 32), h + 1.5), alpha, closed=True)


LID_BOX = box(2, 50, 98, 98, 9, 10)


def _lid(iso):
    """La tapa de cristal que flota encima, con sus guías, sus puntos y un reflejo en diagonal."""
    p = iso.p
    for pts, normals in front_chains(LID_BOX):
        _edge, bottom = iso.strip(pts, normals, LID - 1.4, LID, Mat(110, 60, 0, 120))
        iso.stroke(bottom, 235, 1.1, 1.0)
    face = iso.poly(LID_BOX, LID)
    iso.fill(face, 18, 60)
    p.save()
    clip = QPainterPath()
    clip.addPolygon(face)
    p.setClipPath(clip, Qt.IntersectClip)
    for start, wide, alpha in ((36, 17, 24), (56, 4, 16)):
        iso.fill(iso.poly([(start, 98), (start + wide, 98), (start + wide + 20, 50), (start + 20, 50)], LID), alpha)
    p.restore()
    iso.stroke(iso.poly(box(5.4, 53.4, 94.6, 94.6, 6.4, 10), LID), 70, closed=True)
    iso.stroke(face, 240, 1.1, 1.0, closed=True)
    for a, b in ((11, 50), (89, 50), (98, 59), (98, 89), (89, 98), (11, 98), (2, 89), (2, 59)):
        iso.node(iso.at(a, b, LID))


def _tray_solids(iso, k, low=0.0):
    """Lo que ocupa la bandeja `k` en pantalla: su boca y la pared de delante (que baja `low` más de su canto)."""
    z = BASE + k * STEP
    outer, _inner, highs, far = _tray_outline(k)
    rim = [iso.at(a, b, z + h) for (a, b), h in zip(outer, highs)]
    return [QPolygonF(rim), QPolygonF(rim[:far + 1] + [iso.at(a, b, z - low) for a, b in outer[far::-1]])]


def _gpu_solid(iso):
    """El cuerpo de la gráfica, en pantalla."""
    gpu, z = box(3.4, 3.4, 96.6, 41.5, 7.5), BASE + 3 * STEP
    return iso3d.hull([iso.at(a, b, h) for a, b in gpu for h in (z, z + FLOOR + 26)])


def _union(polygons):
    shape = QPainterPath()
    for polygon in polygons:
        piece = QPainterPath()
        piece.addPolygon(polygon)
        piece.closeSubpath()
        shape = shape.united(piece)
    return shape


def _scan(iso, levels=(0, 1, 2, 3)):
    """Las líneas de barrido del holograma, solo sobre las piezas (como en el Server)."""
    p = iso.p
    solids = [_gpu_solid(iso)] if 3 in levels else []
    for k in levels:  # cada bandeja: su boca y la pared de delante, con su recorte
        solids += _tray_solids(iso, k)
    shape = _union(solids)
    bounds = shape.boundingRect()
    p.save()
    p.setClipPath(shape, Qt.IntersectClip)
    p.setPen(iso.pen(20))
    y = bounds.top()
    while y < bounds.bottom():
        p.drawLine(QPointF(bounds.left(), y), QPointF(bounds.right(), y))
        y += SCAN_STEP
    p.restore()


# ---------------------------------------------------------------- todo junto

def _layer_base(iso):
    """Hasta los zócalos de los procesadores, sin sus fichas."""
    _projector(iso)
    _rails(iso, front=False)
    _plate(iso)
    _tray_back(iso, 0)
    _processors(iso, BASE + FLOOR)


def _layer_base_mini(iso):
    """Como `_layer_base`, sin la luz del proyector (la miniatura de la cabecera no tiene sitio para ella)."""
    _rails(iso, front=False)
    _plate(iso)
    _tray_back(iso, 0)
    _processors(iso, BASE + FLOOR)


def _layer_docs(iso):
    """Desde la pared de delante de la bandeja de abajo hasta los documentos, sin la esfera."""
    _tray_front(iso, 0)
    _tray_back(iso, 1)
    _documents(iso, BASE + STEP + FLOOR)


def _layer_top(iso):
    """El resto: los archivadores y la gráfica, sin el ventilador ni la tapa."""
    _tray_front(iso, 1)
    _tray_back(iso, 2)
    _media(iso, BASE + 2 * STEP + FLOOR)
    _tray_front(iso, 2)
    _tray_back(iso, 3)
    f = BASE + 3 * STEP + FLOOR
    _board(iso, f)
    _gpu(iso, f)
    _tray_front(iso, 3)
    _scan(iso)
    _rails(iso, front=True)


LAYERS = (_layer_base, _layer_docs, _layer_top)  # lo quieto, de atrás adelante
MINI_LAYERS = (_layer_base_mini, _layer_docs, _layer_top)
MOVING = (_floating_chips, _thinking, _running)  # lo que se mueve encima de cada capa (los anillos van debajo de todo)


# ---------------------------------------------------------------- un nivel solo

LEVELS = 4
LEVEL_RING = 84.0  # el radio del anillo bajo un nivel que va solo
LEVEL_TALL = (HIGH + HOP + 4.0, 31.0, 35.0, LID - (BASE + 3 * STEP) + 3.0)  # lo que sube cada uno sobre su canto de abajo


def _level_0(iso):
    _tray_back(iso, 0)
    _processors(iso, BASE + FLOOR)
    _tray_front(iso, 0)
    _scan(iso, (0,))


def _level_1(iso):
    _tray_back(iso, 1)
    _documents(iso, BASE + STEP + FLOOR)
    _tray_front(iso, 1)
    _scan(iso, (1,))


def _level_2(iso):
    _tray_back(iso, 2)
    _media(iso, BASE + 2 * STEP + FLOOR)
    _tray_front(iso, 2)
    _scan(iso, (2,))


def _level_3(iso):
    f = BASE + 3 * STEP + FLOOR
    _tray_back(iso, 3)
    _board(iso, f)
    _gpu(iso, f)
    _tray_front(iso, 3)
    _scan(iso, (3,))


def _motion_0(iso, now, stamps):
    _floating_chips(iso, now, stamps)
    _activity(iso, now, (0,))


def _motion_1(iso, now, stamps):
    _thinking(iso, now, stamps)
    _activity(iso, now, (1,))


def _motion_2(iso, now, _stamps):
    _media_motion(iso, now)
    _activity(iso, now, (2,))


def _motion_3(iso, now, stamps):
    _gpu_motion(iso, now, stamps)
    _activity(iso, now, (3,))
    _lid_motion(iso, now, stamps)


LEVEL_LAYERS = (_level_0, _level_1, _level_2, _level_3)  # lo quieto de cada nivel, pintado solo
LEVEL_MOTION = (_motion_0, _motion_1, _motion_2, _motion_3)  # y lo que se mueve en él


def _level_z(k):
    return BASE + k * STEP


# La pieza que se marca en naranja según la tarjeta elegida (ver desk_levels_data.CARDS): (nivel, a0, b0, a1, b1, bajo, alto), con
# la altura contada desde el suelo de la bandeja. Cada tarjeta es una parte del modelo: las de la CPU son sus tres procesadores,
# las de MED-02 sus tres archivadores, la memoria y los pines, etc.
PARTS = {
    "music": (0, 7.4, 9.4, 26.6, 28.6, 0.0, 15.0), "notes": (0, 40.4, 9.4, 59.6, 28.6, 0.0, 15.0),
    "quick": (0, 73.4, 9.4, 92.6, 28.6, 0.0, 15.0),
    "claude": (1, 72.0, 8.0, 92.0, 28.0, 0.0, 27.0), "phone": (1, 4.0, 5.0, 62.0, 47.0, 0.0, 17.0),
    "audio": (2, 3.4, 3.6, 31.6, 41.0, 0.0, 29.0), "video": (2, 34.9, 3.6, 63.1, 41.0, 0.0, 29.0),
    "images": (2, 66.4, 3.6, 94.6, 41.0, 0.0, 29.0), "docs": (2, 54.0, 70.0, 92.0, 95.0, 0.0, 12.5),
    "folders": (2, 58.0, 44.0, 92.0, 66.0, 0.0, 8.0),
    "sections": (3, 3.4, 3.4, 96.6, 41.5, 0.6, 24.5), "clock": (3, 9.0, 82.0, 92.0, 97.0, 0.0, 14.0),
    "system": (3, 60.2, 5.2, 94.6, 39.6, 18.0, 27.0), "settings": (3, 58.0, 57.0, 76.0, 75.0, 0.0, 8.0),
}
MARK_IN_S = 0.35  # lo que tarda la marca en encenderse al elegir otra tarjeta


def part_of(level, key):
    """La pieza que se marca para la tarjeta `key` si es del nivel `level`, o None."""
    part = PARTS.get(key)
    return part if part is not None and part[0] == level else None


def _mark(iso, level, part, now, fade):
    """La pieza marcada: sus tres caras a la vista con un velo, el contorno con resplandor y los puntos de arriba, todo en el
    color de `iso` (el naranja), y un pulso suave."""
    _k, a0, b0, a1, b1, low, high = part
    z = _level_z(level) + FLOOR
    low, high = z + low, z + high
    top = iso.poly(box(a0, b0, a1, b1), high)
    left = QPolygonF([iso.at(a0, b0, low), iso.at(a1, b0, low), iso.at(a1, b0, high), iso.at(a0, b0, high)])
    right = QPolygonF([iso.at(a1, b0, low), iso.at(a1, b1, low), iso.at(a1, b1, high), iso.at(a1, b0, high)])
    pulse = 0.82 + 0.18 * math.sin(now * 3.2)
    for shape, alpha in ((left, 46), (right, 30), (top, 70)):
        iso.fill(shape, alpha * pulse * fade)
    for shape in (left, right, top):
        iso.stroke(shape, 240 * fade, 1.3, glow=pulse * fade, closed=True)
    for corner in top:
        iso.node(corner, 1.7, 255 * fade)
    iso.halo(iso.at((a0 + a1) / 2, (b0 + b1) / 2, high), 15, 70 * pulse * fade, 0.55)


def mark_anchor(plan, level, key):
    """Dónde cae en pantalla el centro de arriba de la pieza marcada para `key` (un QPointF), o None si no tiene."""
    part = part_of(level, key)
    if part is None:
        return None
    _k, a0, b0, a1, b1, _low, high = part
    return Iso(None, plan.unit, plan.origin, "#ffffff").at((a0 + a1) / 2, (b0 + b1) / 2, _level_z(level) + FLOOR + high)


def level_extent(k):
    """(izquierda, arriba, derecha, abajo) del nivel `k` solo, con su anillo, en unidades, desde (0, 0, 0)."""
    z = _level_z(k)
    points = [flat(a, b, h) for a, b in box(0, 0, SIDE, SIDE) for h in (z, z + LEVEL_TALL[k])]
    cx, cy = flat(SIDE / 2, SIDE / 2, z)
    points += [(cx - LEVEL_RING, cy), (cx + LEVEL_RING, cy), (cx, cy + LEVEL_RING / 2)]
    xs, ys = [x for x, _ in points], [y for _, y in points]
    return min(xs), min(ys), max(xs), max(ys)


def level_plan(area, k, share=0.92):
    """El nivel `k` solo, tan grande como quepa en `area` (con un poco de aire), centrado."""
    area = QRectF(area)
    left, top, right, bottom = level_extent(k)
    unit = max(min(area.width() / (right - left), area.height() / (bottom - top)) * share, 0.1)
    origin = QPointF(area.center().x() - (left + right) / 2 * unit, area.center().y() - (top + bottom) / 2 * unit)
    plate = [flat(a, b, _level_z(k)) for a, b in box(0, 0, SIDE, SIDE)]
    xs, ys = [x for x, _ in plate], [y for _, y in plate]
    top_y = flat(SIDE, 0, _level_z(k) + HIGH)[1]
    body = QRectF(QPointF(origin.x() + min(xs) * unit, origin.y() + min(top_y, min(ys)) * unit),
                  QPointF(origin.x() + max(xs) * unit, origin.y() + max(ys) * unit))
    return ModelPlan(area, unit, origin, body)


def level_paths(plan):
    """Lo que ocupa en pantalla cada nivel de la torre `plan` (QPainterPath), de abajo arriba: su boca y su pared de delante,
    sin lo que le tapan los de arriba; el de arriba, además, la gráfica y la tapa. Sirve para elegir con el cursor y para
    encender el nivel."""
    iso = Iso(None, plan.unit, plan.origin, "#ffffff")
    paths, above = [None] * LEVELS, QPainterPath()
    for k in range(LEVELS - 1, -1, -1):  # de arriba abajo: cada uno sin lo que le tapan los de arriba
        solids = _tray_solids(iso, k, low=0.0 if k else BASE)
        if k == LEVELS - 1:
            solids += [_gpu_solid(iso), iso.poly(LID_BOX, LID)]
        whole = _union(solids)
        paths[k] = whole.subtracted(above)
        above = above.united(whole)
    return paths


_paths = {}


def _cached_paths(plan):
    key = (round(plan.unit, 4), round(plan.origin.x(), 1), round(plan.origin.y(), 1))
    if key not in _paths:
        if len(_paths) > 8:
            _paths.clear()
        _paths[key] = level_paths(plan)
    return _paths[key]


def level_path(plan, k):
    """Lo que ocupa en pantalla el nivel `k` de la torre `plan` (con caché)."""
    return _cached_paths(plan)[k]


def level_at(plan, pos):
    """El nivel (0 el de abajo) bajo `pos` en la torre `plan`, o -1. Gana el de más arriba: se pinta delante."""
    paths, point = _cached_paths(plan), QPointF(pos)
    return next((k for k in range(LEVELS - 1, -1, -1) if paths[k].contains(point)), -1)


def bloom(image):
    """El resplandor de una imagen: solo lo más claro, muy difuminado, sobre negro (para sumarlo)."""
    width, height = image.width(), image.height()
    small = image.scaled(max(width // 3, 1), max(height // 3, 1), Qt.IgnoreAspectRatio, Qt.SmoothTransformation)
    small.setDevicePixelRatio(1.0)  # el resplandor se guarda en píxeles de verdad, sin escala
    light = QImage(small.size(), QImage.Format_RGB32)
    light.fill(Qt.black)
    p = QPainter(light)
    p.drawImage(0, 0, small)
    p.end()
    base = light.copy()
    p = QPainter(light)
    p.setCompositionMode(QPainter.CompositionMode_Multiply)  # lo oscuro desaparece y lo claro se queda
    p.drawImage(0, 0, base)
    p.drawImage(0, 0, base)
    p.end()
    out = QImage(light.size(), QImage.Format_RGB32)
    out.fill(Qt.black)
    p = QPainter(out)
    p.setCompositionMode(QPainter.CompositionMode_Plus)
    for steps, share in ((2, 0.55), (3, 0.5), (4, 0.45)):
        soft = light
        for _ in range(steps):
            soft = soft.scaled(max(soft.width() // 2, 1), max(soft.height() // 2, 1), Qt.IgnoreAspectRatio,
                               Qt.SmoothTransformation)
        for k in range(steps - 1, -1, -1):
            soft = soft.scaled(max(light.width() >> k, 1), max(light.height() >> k, 1), Qt.IgnoreAspectRatio,
                               Qt.SmoothTransformation)
        p.setOpacity(share)
        p.drawImage(0, 0, soft)
    p.end()
    return out


class Stamps:
    """Las piezas que se mueven enteras, ya pintadas (QPixmap): dibujarlas de nuevo en cada fotograma costaría el triple."""

    def __init__(self, dpr):
        self.dpr, self._made = dpr, {}

    def put(self, iso, key, bounds, paint, slip=0.0, down=0):
        """Pone la pieza `key`, que cabe en `bounds` (en pantalla); la primera vez la pinta con `paint(iso)`. `slip` y `down`:
        lo que baja, en fracciones de píxel (va dentro del dibujo) y en píxeles enteros, para que nunca salga borrosa."""
        dpr = self.dpr
        left, top = math.floor(bounds.left() * dpr), math.floor(bounds.top() * dpr)
        if key not in self._made:
            size = math.ceil(bounds.right() * dpr) - left, math.ceil(bounds.bottom() * dpr) - top + 1
            pixmap = QPixmap(*size)
            pixmap.setDevicePixelRatio(dpr)
            pixmap.fill(Qt.transparent)
            p = QPainter(pixmap)
            p.setRenderHint(QPainter.Antialiasing)
            p.translate(-left / dpr, (slip - top) / dpr)
            paint(Iso(p, iso.u, iso.o, iso.holo))
            p.end()
            self._made[key] = pixmap
        iso.p.drawPixmap(QPointF(left / dpr, (top + down) / dpr), self._made[key])

    def lifted(self, iso, key, bounds, lift, paint):
        """Como `put`, con la pieza `lift` unidades más arriba."""
        steps = round((iso.at(0, 0, lift).y() - iso.at(0, 0).y()) * self.dpr * PHASES)
        down, phase = divmod(steps, PHASES)
        self.put(iso, f"{key} {phase}", bounds, paint, phase / PHASES, down)

    def __len__(self):
        return len(self._made)


def mini_plan(area):
    """La torre sin su proyector, tan grande como quepa en `area` y centrada (la miniatura de la cabecera)."""
    area = QRectF(area)
    points = [flat(a, b, h) for a, b in box(-13, -13, 113, 113, 24) for h in (0.0, LID + 2.0)]
    xs, ys = [x for x, _ in points], [y for _, y in points]
    left, top, right, bottom = min(xs), min(ys), max(xs), max(ys)
    unit = max(min(area.width() / (right - left), area.height() / (bottom - top)), 0.05)
    origin = QPointF(area.center().x() - (left + right) / 2 * unit, area.center().y() - (top + bottom) / 2 * unit)
    return ModelPlan(area, unit, origin, QRectF(area))


class DeskModel:
    """El modelo de una escena: guarda ya pintadas las capas quietas y su resplandor (por tamaño, escala y color) y, en cada
    fotograma, las junta con lo que se mueve. `mini`: la miniatura de la cabecera (solo lo quieto, sin proyector)."""

    def __init__(self, mini=False):
        self.mini, self._layer_fns = mini, MINI_LAYERS if mini else LAYERS
        self._key = None
        self._layers, self._glow, self.stamps = (), None, Stamps(1.0)
        self._levels = {}  # los niveles sueltos ya pintados: (nivel, sitio, escala, color) -> (quieto, resplandor, piezas)

    def images(self, plan, holo, dpr=1.0):
        """(las capas quietas, su resplandor), como QPixmap, en el color `holo`."""
        area = plan.area
        key = (round(area.left()), round(area.top()), round(area.width()), round(area.height()), dpr, holo)
        if key != self._key:
            size = max(round(area.width() * dpr), 1), max(round(area.height() * dpr), 1)
            images = [QImage(*size, QImage.Format_ARGB32_Premultiplied) for _ in (*self._layer_fns, "todo")]
            for image in images:
                image.setDevicePixelRatio(dpr)
                image.fill(Qt.transparent)
            *layers, whole = images
            for image, paint in zip(layers, self._layer_fns):
                p = QPainter(image)
                p.setRenderHint(QPainter.Antialiasing)
                p.translate(-area.left(), -area.top())
                paint(Iso(p, plan.unit, plan.origin, holo))
                p.end()
            p = QPainter(whole)
            for image in layers:
                p.drawImage(0, 0, image)
            p.end()
            self._key, self.stamps = key, Stamps(dpr)
            self._layers, self._glow = tuple(QPixmap.fromImage(image) for image in layers), QPixmap.fromImage(bloom(whole))
        return self._layers, self._glow

    def paint(self, p, plan, holo, now, dpr=1.0, opacity=1.0, lit=-1):
        """Pinta la torre en el segundo `now`. Con `lit` (0 a 3) ese nivel se enciende, con su contorno, y el resto se apaga
        un poco: es el que está bajo el cursor."""
        if opacity <= 0.01:
            return
        layers, glow = self.images(plan, holo, dpr)
        p.save()
        p.setRenderHint(QPainter.Antialiasing)
        p.setOpacity(p.opacity() * opacity)
        strength = p.opacity()
        iso = Iso(p, plan.unit, plan.origin, holo)
        if lit >= 0:
            p.setOpacity(strength * DIM)
        if not self.mini:
            _rings(iso, now)
        for layer, moving in zip(layers, MOVING):
            p.drawPixmap(plan.area.topLeft(), layer)
            if not self.mini:
                moving(iso, now, self.stamps)
        p.setOpacity(strength)
        if lit >= 0:
            self._paint_lit(p, plan, layers, lit, iso)
        if not self.mini:
            self._paint_glow(p, plan, glow, now)
        p.restore()

    @staticmethod
    def _paint_lit(p, plan, layers, k, iso):
        """El nivel `k` encendido: lo suyo otra vez, sumado, y su contorno con resplandor."""
        path = level_path(plan, k)
        strength = p.opacity()
        p.save()
        p.setClipPath(path, Qt.IntersectClip)
        p.setCompositionMode(QPainter.CompositionMode_Plus)
        p.setOpacity(strength * 0.6)
        for layer in layers:
            p.drawPixmap(plan.area.topLeft(), layer)
        p.restore()
        p.setBrush(Qt.NoBrush)
        for alpha, width in ((26, 7.0), (60, 3.5), (230, 1.3)):
            p.setPen(iso.pen(alpha, width))
            p.drawPath(path)

    def _level(self, plan, k, holo, dpr):
        """El nivel `k` solo, pintado en el sitio de `plan` (con su caché): (lo quieto, su resplandor, sus piezas)."""
        area = plan.area
        key = (k, round(area.left()), round(area.top()), round(area.width()), round(area.height()),
               round(plan.unit, 4), dpr, holo)
        if key not in self._levels:
            while len(self._levels) >= 8:
                self._levels.pop(next(iter(self._levels)))
            size = max(round(area.width() * dpr), 1), max(round(area.height() * dpr), 1)
            image = QImage(*size, QImage.Format_ARGB32_Premultiplied)
            image.setDevicePixelRatio(dpr)
            image.fill(Qt.transparent)
            p = QPainter(image)
            p.setRenderHint(QPainter.Antialiasing)
            p.translate(-area.left(), -area.top())
            iso = Iso(p, plan.unit, plan.origin, holo)
            _projector(iso, _level_z(k), LEVEL_RING, beam=False)
            LEVEL_LAYERS[k](iso)
            p.end()
            self._levels[key] = (QPixmap.fromImage(image), QPixmap.fromImage(bloom(image)), Stamps(dpr))
        return self._levels[key]

    def paint_level_flying(self, p, plan, k, holo, dpr, opacity, start, share):
        """El nivel `k` de camino de su sitio en la torre `start` (un ModelPlan) a su sitio final `plan` (level_plan): `share`
        de 0 (en la torre) a 1 (en el panel). Usa lo ya pintado para `plan`, ampliado o reducido: no gasta nada de más."""
        if opacity <= 0.01:
            return
        image, _glow, _stamps = self._level(plan, k, holo, dpr)
        unit = start.unit + (plan.unit - start.unit) * share
        origin = start.origin + (plan.origin - start.origin) * share
        p.save()
        p.setRenderHint(QPainter.SmoothPixmapTransform)
        p.setOpacity(p.opacity() * opacity)
        p.translate(origin)
        p.scale(unit / plan.unit, unit / plan.unit)
        p.translate(-plan.origin)
        p.drawPixmap(plan.area.topLeft(), image)
        p.restore()

    def paint_level(self, p, plan, k, holo, now, dpr=1.0, opacity=1.0, moving=True, mark="", warm="#ff8a3d", since=None):
        """Pinta el nivel `k` solo en `plan` (level_plan). `moving` False: solo lo quieto (mientras vuela de la torre al
        panel o en una miniatura). `mark`: la tarjeta elegida; su pieza se marca en el color `warm`, que se enciende en
        `MARK_IN_S` desde el segundo `since` (None: ya encendida)."""
        if opacity <= 0.01:
            return
        image, glow, stamps = self._level(plan, k, holo, dpr)
        p.save()
        p.setRenderHint(QPainter.Antialiasing)
        p.setOpacity(p.opacity() * opacity)
        iso = Iso(p, plan.unit, plan.origin, holo)
        if moving:
            _rings(iso, now, _level_z(k), LEVEL_RING)
        p.drawPixmap(plan.area.topLeft(), image)
        if moving:
            LEVEL_MOTION[k](iso, now, stamps)
        part = part_of(k, mark)
        if part is not None:
            fade = 1.0 if since is None else min(max((now - since) / MARK_IN_S, 0.0), 1.0)
            _mark(Iso(p, plan.unit, plan.origin, warm), k, part, now, fade * fade * (3 - 2 * fade))
        self._paint_glow(p, plan, glow, now if moving else BREATH_S / 4, sweep=moving)
        p.restore()

    def _paint_glow(self, p, plan, glow, now, sweep=True):
        """El resplandor, que respira, y el barrido: una franja más encendida que sube por el modelo de vez en cuando."""
        area, strength = plan.area, p.opacity()
        p.setCompositionMode(QPainter.CompositionMode_Plus)
        p.setRenderHint(QPainter.SmoothPixmapTransform)
        p.setOpacity(strength * (0.26 + 0.24 * breath(now)))
        p.drawPixmap(area, glow, QRectF(glow.rect()))
        share = now % SWEEP_S / (SWEEP_S * SWEEP_SHARE)
        if share >= 1.0 or not sweep:
            return
        middle = 1.0 + SWEEP_TALL - share * (1.0 + 2 * SWEEP_TALL)  # de abajo (1) arriba (0), entrando y saliendo
        strips = 24
        for k in range(strips):
            top = middle + SWEEP_TALL * ((k - strips / 2) / strips)
            tall = SWEEP_TALL / strips
            if top < 0 or top + tall > 1:
                continue
            p.setOpacity(strength * 0.95 * math.sin(math.pi * (k + 0.5) / strips) ** 2)
            p.drawPixmap(QRectF(area.left(), area.top() + top * area.height(), area.width(), tall * area.height()), glow,
                         QRectF(0, top * glow.height(), glow.width(), tall * glow.height()))
