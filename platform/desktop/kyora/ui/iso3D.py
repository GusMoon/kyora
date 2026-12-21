"""Geometría 3D en línea para los hologramas del escritorio (el Server, el árbol, la PC y el servidor): una vista desde
`yaw` y `pitch`, proyección ortográfica (cada cara es un paralelogramo), contornos para saber qué hay bajo el cursor y
el trazo de las aristas con su resplandor. Todo con QPainter, sin OpenGL; las funciones son puras y se prueban sin
pantalla."""
import math

from PySide6.QtCore import QPointF, Qt
from PySide6.QtGui import QPen, QPolygonF, QTransform


def rotate(point, yaw, pitch):
    """El punto visto desde `yaw` y `pitch` (grados): x a la derecha, y arriba, z hacia ti."""
    x, y, z = point
    a, b = math.radians(yaw), math.radians(pitch)
    x, z = x * math.cos(a) + z * math.sin(a), -x * math.sin(a) + z * math.cos(a)
    y, z = y * math.cos(b) - z * math.sin(b), y * math.sin(b) + z * math.cos(b)
    return x, y, z


def project(point, scale, origin, yaw, pitch):
    """Dónde cae en pantalla un punto del modelo (`origin` es el punto (0, 0, 0))."""
    x, y, _z = rotate(point, yaw, pitch)
    return QPointF(origin.x() + x * scale, origin.y() - y * scale)


def extent(points, yaw, pitch):
    """(izquierda, derecha, abajo, arriba) de unos puntos ya girados, en unidades del modelo."""
    seen = [rotate(pt, yaw, pitch) for pt in points]
    xs, ys = [p[0] for p in seen], [p[1] for p in seen]
    return min(xs), max(xs), min(ys), max(ys)


def fit(points, width, height, yaw, pitch, pad=12.0):
    """(escala, origen) para que los puntos quepan centrados en `width` × `height`, con `pad` de aire."""
    left, right, bottom, top = extent(points, yaw, pitch)
    scale = max(min((width - 2 * pad) / max(right - left, 1e-6), (height - 2 * pad) / max(top - bottom, 1e-6)), 1.0)
    return scale, QPointF(width / 2 - (left + right) / 2 * scale, height / 2 + (top + bottom) / 2 * scale)


def box_corners(x, y, z, w, h, d):
    """Las 8 esquinas de una caja con su esquina menor en (x, y, z): {(sx, sy, sz): punto}, con signos -1 y 1."""
    return {(sx, sy, sz): (x + (w if sx > 0 else 0), y + (h if sy > 0 else 0), z + (d if sz > 0 else 0))
            for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)}


BOX_FACES = {  # cara: sus 4 esquinas en orden (arriba izquierda, arriba derecha, abajo derecha, abajo izquierda)
    "front": ((-1, 1, 1), (1, 1, 1), (1, -1, 1), (-1, -1, 1)),
    "back": ((1, 1, -1), (-1, 1, -1), (-1, -1, -1), (1, -1, -1)),
    "right": ((1, 1, 1), (1, 1, -1), (1, -1, -1), (1, -1, 1)),
    "left": ((-1, 1, -1), (-1, 1, 1), (-1, -1, 1), (-1, -1, -1)),
    "top": ((-1, 1, -1), (1, 1, -1), (1, 1, 1), (-1, 1, 1)),
    "bottom": ((-1, -1, 1), (1, -1, 1), (1, -1, -1), (-1, -1, -1)),
}
FACE_NORMALS = {"front": (0, 0, 1), "back": (0, 0, -1), "right": (1, 0, 0), "left": (-1, 0, 0), "top": (0, 1, 0),
                "bottom": (0, -1, 0)}


def visible_faces(yaw, pitch):
    """Las caras de una caja que miran hacia ti desde esta vista."""
    return [name for name, normal in FACE_NORMALS.items() if rotate(normal, yaw, pitch)[2] > 1e-6]


def box_edges():
    """Las 12 aristas de una caja, como pares de signos."""
    signs = [(sx, sy, sz) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
    return sorted({tuple(sorted((a, b))) for a in signs for b in signs if sum(i != j for i, j in zip(a, b)) == 1})


def hull(points):
    """El contorno convexo de unos puntos de pantalla (cadena monótona)."""
    pts = sorted({(p.x(), p.y()) for p in points})
    if len(pts) < 3:
        return QPolygonF([QPointF(*p) for p in pts])

    def half(seq):
        out = []
        for p in seq:
            while len(out) > 1 and ((out[-1][0] - out[-2][0]) * (p[1] - out[-2][1])
                                    - (out[-1][1] - out[-2][1]) * (p[0] - out[-2][0])) <= 0:
                out.pop()
            out.append(p)
        return out[:-1]

    return QPolygonF([QPointF(*p) for p in half(pts) + half(reversed(pts))])


def face_transform(top_left, top_right, bottom_left, size):
    """Lleva el plano de una cara (0, 0)-(ancho, alto) a su paralelogramo en pantalla."""
    w, h = size
    return QTransform((top_right.x() - top_left.x()) / w, (top_right.y() - top_left.y()) / w,
                      (bottom_left.x() - top_left.x()) / h, (bottom_left.y() - top_left.y()) / h,
                      top_left.x(), top_left.y())


def line(color, width=1.0):
    """Un pincel de grosor fijo aunque la cara esté inclinada."""
    pen = QPen(color, width)
    pen.setCosmetic(True)
    return pen


GLOW_PASSES = ((6.0, 22), (3.0, 52), (1.1, 235))  # (grosor, alfa): el resplandor y la arista


def glow_lines(p, ink, segments, passes=GLOW_PASSES):
    """Traza segmentos (pares de QPointF) con su resplandor; `ink(alfa)` da el color."""
    for width, alpha in passes:
        p.setPen(QPen(ink(alpha), width, Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin))
        for a, b in segments:
            p.drawLine(a, b)


def glow_polyline(p, ink, polygon, closed=False, passes=GLOW_PASSES):
    for width, alpha in passes:
        p.setPen(QPen(ink(alpha), width, Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin))
        p.drawPolygon(polygon) if closed else p.drawPolyline(polygon)
