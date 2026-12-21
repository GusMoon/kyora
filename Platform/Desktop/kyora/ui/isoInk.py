"""El pincel isométrico de los hologramas del reactor (holoModels.py): piezas con volumen pintadas con QPainter, sin OpenGL, con
el mismo lenguaje que el modelo del Server (server_model.py): **un solo color** (`theme.holo`) que solo cambia de opacidad,
caras casi vacías sobre un cuerpo oscuro que tapa lo de detrás, y aristas de 1 px con su resplandor (`iso3D.GLOW_PASSES`).

Los puntos son `(a, b, h)`: `a` baja hacia la derecha, `b` sube hacia la derecha y `h` es la altura. Se mira desde delante
(a grande, b pequeña), así que de cada pieza se ven la cara izquierda (b constante), la derecha (a constante) y la de
arriba. Todo se pinta **de lejos a cerca**: quien dibuja elige el orden.

Las paredes de una pieza (aunque tenga esquinas redondas o entrantes) son tiras que avanzan siempre hacia la derecha en
pantalla: por eso un solo degradado horizontal da su luz exacta, sin costuras entre tramos. Las medidas van en unidades del
modelo; los grosores de línea, en píxeles, como en el Server.
"""
import math
from dataclasses import dataclass

from PySide6.QtCore import QPointF, Qt
from PySide6.QtGui import (
    QColor,
    QLinearGradient,
    QPainterPath,
    QPen,
    QPolygonF,
    QRadialGradient,
    QTransform,
)

from kyora.ui import iso3D

ACROSS = math.sqrt(0.5)  # lo que avanza en horizontal una unidad de `a` o de `b`
DOWN = ACROSS * 0.5  # ...y lo que baja (a) o sube (b): una vista 2:1
RISE = math.sqrt(0.75)  # lo que sube una unidad de altura
VIEW = (RISE * ACROSS, -RISE * ACROSS, 0.5)  # hacia quien mira
SHARP = math.radians(25)  # un giro mayor que este en un contorno es una arista
DARK = "#01060e"  # el cuerpo de las piezas: casi el fondo del escritorio


def flat(a, b, h=0.0):
    """Dónde cae (a, b, h), en unidades, con el origen en (0, 0)."""
    return (a + b) * ACROSS, (a - b) * DOWN - h * RISE


# ---------------------------------------------------------------- contornos, en el plano (a, b)

def rounded(points, radius, steps=7):
    """El polígono `points` con las esquinas redondeadas (`radius`: uno para todas o uno por esquina)."""
    n = len(points)
    radii = list(radius) if isinstance(radius, (list, tuple)) else [radius] * n
    out = []
    for i, (x, y) in enumerate(points):
        (px, py), (nx, ny), r = points[i - 1], points[(i + 1) % n], radii[i]
        before, after = math.hypot(px - x, py - y), math.hypot(nx - x, ny - y)
        u, v = ((px - x) / before, (py - y) / before), ((nx - x) / after, (ny - y) / after)
        half = math.acos(max(-1.0, min(1.0, u[0] * v[0] + u[1] * v[1]))) / 2
        if r <= 0 or half > math.pi / 2 - 1e-3:
            out.append((x, y))
            continue
        cut = min(r / math.tan(half), before / 2, after / 2)
        r = cut * math.tan(half)
        mid = (u[0] + v[0], u[1] + v[1])
        size = math.hypot(*mid)
        centre = (x + mid[0] / size * r / math.sin(half), y + mid[1] / size * r / math.sin(half))
        start = math.atan2(y + u[1] * cut - centre[1], x + u[0] * cut - centre[0])
        end = math.atan2(y + v[1] * cut - centre[1], x + v[0] * cut - centre[0])
        sweep = (end - start + math.pi) % (2 * math.pi) - math.pi
        for k in range(steps + 1):
            angle = start + sweep * k / steps
            out.append((centre[0] + r * math.cos(angle), centre[1] + r * math.sin(angle)))
    return out


def box(a0, b0, a1, b1, radius=0.0, steps=7):
    return rounded([(a0, b0), (a1, b0), (a1, b1), (a0, b1)], radius, steps)


def ngon(a, b, radius, sides, turn=0.0):
    return [(a + radius * math.cos(turn + 2 * math.pi * k / sides), b + radius * math.sin(turn + 2 * math.pi * k / sides))
            for k in range(sides)]


def swoop(x, start, end, low, high):
    """Una rampa suave de `low` a `high` entre `start` y `end` (la curva de los recortes)."""
    t = max(0.0, min(1.0, (x - start) / (end - start)))
    return low + (high - low) * t * t * t * (t * (6 * t - 15) + 10)


def _normals(points):
    """La normal hacia fuera de cada lado i → i+1 (el contorno va en sentido antihorario)."""
    out = []
    for i, (x, y) in enumerate(points):
        nx, ny = points[(i + 1) % len(points)]
        size = math.hypot(nx - x, ny - y) or 1e-9
        out.append(((ny - y) / size, (x - nx) / size))
    return out


def _turn(one, two):
    """El ángulo entre dos normales."""
    return math.acos(max(-1.0, min(1.0, one[0] * two[0] + one[1] * two[1])))


def _wise(points):
    area = sum(x * points[(i + 1) % len(points)][1] - points[(i + 1) % len(points)][0] * y
               for i, (x, y) in enumerate(points))
    return points if area > 0 else points[::-1]


def front_chains(points):
    """Los tramos del contorno que miran hacia ti: [(puntos, normales de cada lado)], de lejos a cerca."""
    points = _wise(points)
    n, normals = len(points), _normals(points)
    faces = [na - nb > 1e-6 for na, nb in normals]
    chains = []
    for start in range(n):
        if faces[start] and not faces[start - 1]:
            pts, norms, i = [points[start]], [], start
            while faces[i % n] and len(norms) < n:
                norms.append(normals[i % n])
                pts.append(points[(i + 1) % n])
                i += 1
            chains.append((pts, norms))
    return sorted(chains, key=lambda chain: sum(a - b for a, b in chain[0]) / len(chain[0]))


def light(na, nb):
    """La luz (0 a 1) de una pared según hacia dónde mira: más a la izquierda, con un brillo en la esquina de delante."""
    t = math.atan2(na, -nb) / (math.pi / 2)  # 0: mira a la izquierda; 1: a la derecha
    return max(0.0, min(1.0, 0.56 - 0.30 * t + 0.42 * math.exp(-((t - 0.45) / 0.2) ** 2)))


# ---------------------------------------------------------------- materiales y pincel

@dataclass(frozen=True)
class Mat:
    """Un material: cuánta luz (0 a 255) llevan su cara izquierda, la derecha y la de arriba, lo que tapa su cuerpo oscuro
    (`body`) y lo fuerte de sus aristas (`line`)."""
    left: int = 34
    right: int = 16
    top: int = 26
    body: int = 222
    line: int = 150


class Iso:
    def __init__(self, p, unit, origin, holo):
        """`p`: el QPainter; `unit`: los píxeles de una unidad; `origin`: dónde cae (0, 0, 0); `holo`: el color de todo."""
        self.p, self.u, self.o, self.holo = p, unit, QPointF(origin), QColor(holo)

    # ---------- sitio ----------

    def at(self, a, b, h=0.0):
        x, y = flat(a, b, h)
        return QPointF(self.o.x() + x * self.u, self.o.y() + y * self.u)

    def poly(self, points, h=0.0):
        return QPolygonF([self.at(a, b, h) for a, b in points])

    def around(self, points, low, high, room=9):
        """El rectángulo de pantalla que ocupa una pieza con la planta `points`, con sitio para su resplandor."""
        both = self.poly(points, low).boundingRect().united(self.poly(points, high).boundingRect())
        return both.adjusted(-room, -room, room, room)

    def _plane(self, zero, right, down):
        return QTransform(right.x() - zero.x(), right.y() - zero.y(), down.x() - zero.x(), down.y() - zero.y(),
                          zero.x(), zero.y())

    def on_left(self, a, b, h):
        """El plano de una cara izquierda con su esquina de arriba a la izquierda en (a, b, h): x → a, y hacia abajo."""
        return self._plane(self.at(a, b, h), self.at(a + 1, b, h), self.at(a, b, h - 1))

    def on_right(self, a, b, h):
        return self._plane(self.at(a, b, h), self.at(a, b + 1, h), self.at(a, b, h - 1))

    def on_top(self, a, b, h):
        """El plano de arriba: x → a (hacia abajo a la derecha), y → hacia ti (b decrece)."""
        return self._plane(self.at(a, b, h), self.at(a + 1, b, h), self.at(a, b - 1, h))

    # ---------- líneas y luz ----------

    def ink(self, alpha):
        """El color del holograma con esa opacidad (0 a 255)."""
        color = QColor(self.holo)
        color.setAlpha(max(0, min(255, round(alpha))))
        return color

    def dark(self, alpha):
        color = QColor(DARK)
        color.setAlpha(max(0, min(255, round(alpha))))
        return color

    def pen(self, alpha, width=1.0, style=Qt.SolidLine):
        pen = QPen(self.ink(alpha), width, style, Qt.FlatCap if style != Qt.SolidLine else Qt.RoundCap, Qt.RoundJoin)
        pen.setCosmetic(True)  # el mismo grosor dentro de un plano inclinado
        return pen

    def stroke(self, shape, alpha=150, width=1.0, glow=0.0, closed=False):
        """Una línea (un QPolygonF o una lista de puntos de pantalla); con `glow` (0 a 1), el resplandor del Server."""
        shape = QPolygonF(shape)
        draw = self.p.drawPolygon if closed else self.p.drawPolyline
        self.p.setBrush(Qt.NoBrush)
        if glow:
            for wide, share in iso3D.GLOW_PASSES[:-1]:
                self.p.setPen(self.pen(share * glow, wide))
                draw(shape)
        self.p.setPen(self.pen(alpha, width))
        draw(shape)

    def fill(self, shape, alpha, body=0):
        """Rellena una forma: primero el cuerpo oscuro (`body`: cuánto tapa) y encima la luz."""
        self.p.setPen(Qt.NoPen)
        for brush, strength in ((self.dark(body), body), (self.ink(alpha), alpha)):
            if strength:
                self.p.setBrush(brush)
                self.p.drawPolygon(QPolygonF(shape))

    def node(self, at, radius=1.6, alpha=255):
        """El punto encendido de un vértice."""
        self.p.setPen(Qt.NoPen)
        self.p.setBrush(self.ink(alpha))
        self.p.drawEllipse(at, radius, radius)

    def halo(self, centre, radius, alpha, squash=1.0):
        """Una mancha de luz; `squash` la aplasta (0,5: tumbada en el suelo)."""
        p, r = self.p, radius * self.u
        p.save()
        p.translate(centre)
        p.scale(1.0, squash)
        glow = QRadialGradient(QPointF(0, 0), r)
        for stop, share in ((0.0, 1.0), (0.3, 0.55), (0.65, 0.16), (1.0, 0.0)):
            glow.setColorAt(stop, self.ink(alpha * share))
        p.setPen(Qt.NoPen)
        p.setBrush(glow)
        p.drawEllipse(QPointF(0, 0), r, r)
        p.restore()

    # ---------- piezas ----------

    def strip(self, points, normals, low, high, mat):
        """La pared que sube de `low` a `high` (números, o uno por punto) sobre un tramo de contorno. Devuelve (la línea de
        arriba, la de abajo)."""
        n = len(points)
        lows = low if isinstance(low, list) else [low] * n
        highs = high if isinstance(high, list) else [high] * n
        top = [self.at(a, b, h) for (a, b), h in zip(points, highs)]
        bottom = [self.at(a, b, h) for (a, b), h in zip(points, lows)]
        x0, x1 = top[0].x(), top[-1].x()
        gradient = QLinearGradient(x0, 0, x1, 0)
        span = max(x1 - x0, 1e-6)
        for i, normal in enumerate(normals):
            for end, beside, nudge in ((i, i - 1, 1e-4), (i + 1, i + 1, -1e-4)):
                share = light(*normal)
                if 0 <= beside < len(normals) and _turn(normals[beside], normal) <= SHARP:
                    share = (share + light(*normals[beside])) / 2  # una curva: la luz pasa de un tramo a otro sin saltos
                at = (top[end].x() - x0) / span + nudge
                gradient.setColorAt(max(0.0, min(1.0, at)), self.ink(mat.right + (mat.left - mat.right) * share))
        shape = QPolygonF(top + bottom[::-1])
        self.fill(shape, 0, mat.body)
        self.p.setPen(Qt.NoPen)
        self.p.setBrush(gradient)
        self.p.drawPolygon(shape)
        return top, bottom

    def prism(self, points, low, high, mat, glow=0.0, nodes=False):
        """Una pieza maciza con la planta `points`, de `low` a `high`; `nodes`: con puntos en los vértices de arriba.
        Devuelve su cara de arriba en pantalla."""
        for pts, normals in front_chains(points):
            top, bottom = self.strip(pts, normals, low, high, mat)
            self.stroke(bottom, mat.line * 0.5, 1.0, glow * 0.5)
            for i in [0, len(pts) - 1] + [i for i in range(1, len(pts) - 1) if _turn(normals[i - 1], normals[i]) > SHARP]:
                self.stroke([top[i], bottom[i]], mat.line * 0.6)
        face = self.poly(points, high)
        self.fill(face, mat.top, mat.body)
        self.stroke(face, mat.line, 1.1 if glow else 1.0, glow, closed=True)
        if nodes:
            for q in face:
                self.node(q)
        return face

    def _extrude(self, profile, near, far, mat, point, facing):
        profile = _wise(profile)
        normals = _normals(profile)
        sides = [i for i, normal in enumerate(normals) if facing(normal) > 1e-6]
        shapes = {}
        for i in sides:
            one, two = profile[i], profile[(i + 1) % len(profile)]
            shapes[i] = [point(one, far), point(two, far), point(two, near), point(one, near)]
            up = max(normals[i][1], 0.0)
            self.fill(shapes[i], mat.left + (mat.top - mat.left) * up, mat.body)
        for i in sides:
            shape = shapes[i]
            if normals[i][1] > 0.3:  # el borde de atrás de lo que mira hacia arriba
                self.stroke(shape[:2], mat.line * 0.6)
            if _turn(normals[i - 1], normals[i]) > SHARP and normals[i][1] > 0.3:
                self.stroke([shape[0], shape[3]], mat.line * 0.6)
        face = QPolygonF([point(q, near) for q in profile])
        self.fill(face, (mat.left + mat.right) / 2, mat.body)
        self.stroke(face, mat.line, closed=True)
        return face

    def along_a(self, profile, a0, a1, mat):
        """Un perfil en (b, h) estirado de `a0` a `a1`: se ve su cara derecha."""
        return self._extrude(profile, a1, a0, mat, lambda q, a: self.at(a, q[0], q[1]),
                             lambda n: n[0] * VIEW[1] + n[1] * VIEW[2])

    def along_b(self, profile, b0, b1, mat):
        """Un perfil en (a, h) estirado de `b0` a `b1`: se ve su cara izquierda."""
        return self._extrude(profile, b0, b1, mat, lambda q, b: self.at(q[0], b, q[1]),
                             lambda n: n[0] * VIEW[0] + n[1] * VIEW[2])

    def path(self, points):
        """La curva redondeada que pasa por unos puntos (a, b, h)."""
        pts = [self.at(*q) for q in points]
        path = QPainterPath(pts[0])
        for i in range(1, len(pts) - 1):
            path.quadTo(pts[i], (pts[i] + pts[i + 1]) / 2 if i < len(pts) - 2 else pts[-1])
        return path

    def cable(self, points, alpha=190, glow=0.0):
        """Un cable por puntos (a, b, h)."""
        path = self.path(points)
        self.p.setBrush(Qt.NoBrush)
        if glow:
            self.p.setPen(self.pen(iso3D.GLOW_PASSES[1][1] * glow, iso3D.GLOW_PASSES[1][0]))
            self.p.drawPath(path)
        self.p.setPen(self.pen(alpha, 1.1))
        self.p.drawPath(path)
