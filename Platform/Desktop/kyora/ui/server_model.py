"""El modelo del Server (ver Docs/DISEÑO.md, «Server»): un servidor en holograma, **quieto**. Una torre abierta en piezas
sobre un proyector de anillos: **cuatro módulos, uno por categoría** (Imágenes, Audio, Videos, Documentos), separados
para que se vea lo que lleva cada uno dentro (sensores, altavoces, carretes, platos), unidos por sus cables y sus rieles,
y cada uno con un rótulo unido por una línea: su nombre, cuántos archivos guarda y cuánto ocupan.

No gira. Al abrir el Server sale del servidor pequeño del escritorio con los módulos juntos y se separan mientras llega
a su sitio (`spread`); ya quieto, al pasar por un módulo (o por su rótulo) se enciende y un clic lo elige. El color es
el del holograma (`theme.holo`). Se dibuja con QPainter, sin OpenGL: proyección en ortográfica, así cada cara es un
paralelogramo y sus detalles se pintan en plano y se inclinan con ella.

La geometría (proyección -> encaje -> contorno de cada módulo -> qué hay bajo el cursor) son funciones puras: se prueban
sin pantalla.
"""
import math
from dataclasses import dataclass

from PySide6.QtCore import QPointF, QRectF, Qt, Signal
from PySide6.QtGui import (
    QColor,
    QFontMetrics,
    QLinearGradient,
    QPainter,
    QPainterPath,
    QPen,
    QPolygonF,
    QRadialGradient,
)
from PySide6.QtWidgets import QWidget

from kyora.chat.categories import CATEGORIES
from kyora.search.folders import human_size
from kyora.ui import fonts, glyphs, hud, iso3d

YAW, PITCH = -34.0, 22.0  # desde dónde se mira (grados): fijo
WIDTH_U, DEPTH_U = 3.0, 1.9  # ancho y fondo de los módulos, en unidades del modelo
MODULE_H = 0.42
FIRST_Y, STEP = 0.72, 1.3  # centro del módulo de abajo y de uno al siguiente: el hueco deja ver la tapa de cada uno
TOP_Y = FIRST_Y + 3 * STEP + MODULE_H / 2
RAIL_X, RAIL_Z = 1.68, 1.12  # los cuatro rieles
CABLES = ((-0.75, -0.35), (-0.45, -0.35), (0.45, -0.35), (0.75, -0.35))  # (x, z) de los cables entre módulos
RING = 2.5  # el radio del anillo mayor del proyector
LABEL_H = 56
SEGMENTS = 12
BAYS = 10  # los compartimentos del frente de un módulo: se encienden según lo que ocupa
CODES = {"images": "IMG-01", "audio": "AUD-02", "video": "VID-03", "docs": "DOC-04"}
KEYS = tuple(key for key, _ in CATEGORIES)
FRONT_SIZE, SIDE_SIZE, TOP_SIZE = (300.0, 46.0), (220.0, 46.0), (300.0, 220.0)  # cada cara, en plano


# ---------------------------------------------------------------- geometría

def rotate(point):
    """El punto visto desde `YAW` y `PITCH`: x a la derecha, y arriba, z hacia ti."""
    return iso3d.rotate(point, YAW, PITCH)


def project(point, scale, origin):
    """Dónde cae en pantalla un punto del modelo (ortográfica; `origin` es el punto (0, 0, 0))."""
    return iso3d.project(point, scale, origin, YAW, PITCH)


def corners(cy, height=MODULE_H, width=WIDTH_U, depth=DEPTH_U):
    """Las 8 esquinas de un módulo centrado en (0, cy, 0): {(sx, sy, sz): punto}, con signos -1 y 1."""
    return {(sx, sy, sz): (sx * width / 2, cy + sy * height / 2, sz * depth / 2)
            for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)}


def module_y(key):
    """El centro de un módulo: el primero de CATEGORIES arriba del todo."""
    return FIRST_Y + (len(KEYS) - 1 - KEYS.index(key)) * STEP


def module_top(key):
    """El centro de la tapa de un módulo (para señalarlo)."""
    return 0.0, module_y(key) + MODULE_H / 2, 0.0


def ring_points(radius, y=0.0, count=96):
    return [(radius * math.cos(2 * math.pi * i / count), y, radius * math.sin(2 * math.pi * i / count))
            for i in range(count)]


def bounds():
    """(izquierda, derecha, abajo, arriba) de todo el modelo ya girado, en unidades."""
    points = ring_points(RING) + [(sx * RAIL_X, TOP_Y + 0.12, sz * RAIL_Z) for sx in (-1, 1) for sz in (-1, 1)]
    seen = [rotate(pt) for pt in points]
    xs, ys = [p[0] for p in seen], [p[1] for p in seen]
    return min(xs), max(xs), min(ys), max(ys)


def label_width(width):
    return min(max(width * 0.27, 150.0), 210.0)


def fit(width, height):
    """(escala, origen) para que el modelo quepa en `width` × `height` con sitio para los rótulos a los lados."""
    left, right, bottom, top = bounds()
    # los anillos del proyector pueden pasar por debajo de los rótulos; las piezas no
    scale = max(min((width - label_width(width) * 1.35) / (right - left), (height - 12) / (top - bottom)), 1.0)
    return scale, QPointF(width / 2 - (left + right) / 2 * scale, height / 2 + (top + bottom) / 2 * scale)


hull = iso3d.hull
face_transform = iso3d.face_transform


@dataclass
class Layout:
    scale: float
    origin: QPointF
    shapes: dict  # categoría -> contorno de su módulo (QPolygonF)
    anchors: dict  # categoría -> de dónde sale la línea de su rótulo
    labels: dict  # categoría -> QRectF de su rótulo
    right: dict  # categoría -> ¿su rótulo va a la derecha?


def layout(width, height):
    """Dónde cae cada cosa del modelo en un hueco de `width` × `height`: los rótulos alternan de lado."""
    scale, origin = fit(width, height)
    wide = label_width(width)
    shapes, anchors, labels, right = {}, {}, {}, {}
    for i, key in enumerate(KEYS):
        y = module_y(key)
        shapes[key] = hull([project(pt, scale, origin) for pt in corners(y, MODULE_H).values()])
        on_right = i % 2 == 0
        point = (WIDTH_U / 2, y, -DEPTH_U / 4) if on_right else (-WIDTH_U / 2, y, DEPTH_U / 2)
        anchor = project(point, scale, origin)
        top = min(max(anchor.y() - LABEL_H * 0.7, 0.0), max(height - LABEL_H, 0.0))
        labels[key] = QRectF(width - wide if on_right else 0.0, top, wide, LABEL_H)
        anchors[key], right[key] = anchor, on_right
    return Layout(scale, origin, shapes, anchors, labels, right)


def pick(plan, pos):
    """La categoría del módulo (o del rótulo) bajo `pos`, o ""."""
    pos = QPointF(pos)
    for key in KEYS:  # el de arriba tapa al de abajo
        if plan.labels[key].contains(pos) or plan.shapes[key].containsPoint(pos, Qt.OddEvenFill):
            return key
    return ""


def _sheet(p, box):
    """Una hoja de línea con la esquina doblada (el pincel ya puesto)."""
    left, top, w, h = box.left() + box.width() * 0.16, box.top(), box.width() * 0.68, box.height()
    fold = w * 0.34
    p.setBrush(Qt.NoBrush)
    p.drawPolygon(QPolygonF([QPointF(left, top), QPointF(left + w - fold, top), QPointF(left + w, top + fold),
                             QPointF(left + w, top + h), QPointF(left, top + h)]))
    p.drawPolyline(QPolygonF([QPointF(left + w - fold, top), QPointF(left + w - fold, top + fold),
                              QPointF(left + w, top + fold)]))
    for share in (0.55, 0.74):
        p.drawLine(QPointF(left + w * 0.22, top + h * share), QPointF(left + w * 0.78, top + h * share))


def paint_category_glyph(p, box, key):
    if key == "images":
        glyphs.picture(p, box)
    elif key == "audio":
        glyphs.music(p, box)
    elif key == "video":
        glyphs.play(p, box)
    else:
        _sheet(p, box)


_line = iso3d.line


# ---------------------------------------------------------------- las piezas por dentro (en el plano de cada cara)

def _inside_images(p, ink):
    p.setPen(_line(ink(120)))
    for col in range(6):
        for row in range(3):
            chip = QRectF(30 + col * 42, 34 + row * 56, 30, 38)
            p.drawRect(chip)
            p.fillRect(chip.adjusted(8, 10, -8, -10), ink(46))
    p.setPen(_line(ink(70)))
    for row in range(3):
        p.drawLine(QPointF(14, 53 + row * 56), QPointF(286, 53 + row * 56))


def _inside_audio(p, ink):
    for cx in (72.0, 228.0):
        center = QPointF(cx, 110)
        for radius, alpha in ((58, 190), (44, 90), (26, 150)):
            p.setPen(_line(ink(alpha)))
            p.drawEllipse(center, radius, radius)
        p.setBrush(ink(90))
        p.drawEllipse(center, 9, 9)
        p.setBrush(Qt.NoBrush)
    p.setPen(_line(ink(200), 1.2))
    wave = QPolygonF([QPointF(132 + i * 3, 110 + math.sin(i * 1.15) * (6 + 30 * math.sin(math.pi * i / 12) ** 2))
                      for i in range(13)])
    p.drawPolyline(wave)


def _inside_video(p, ink):
    for cx in (82.0, 218.0):
        center = QPointF(cx, 110)
        p.setPen(_line(ink(190)))
        p.drawEllipse(center, 64, 64)
        p.setPen(_line(ink(80)))
        p.drawEllipse(center, 52, 52)
        for i in range(6):
            a = math.pi * i / 3
            p.drawLine(QPointF(cx + 16 * math.cos(a), 110 + 16 * math.sin(a)),
                       QPointF(cx + 52 * math.cos(a), 110 + 52 * math.sin(a)))
        p.setPen(_line(ink(170)))
        p.drawEllipse(center, 16, 16)
    p.setPen(_line(ink(150)))
    p.drawLine(QPointF(82, 46), QPointF(218, 46))
    p.drawLine(QPointF(82, 174), QPointF(218, 174))


def _inside_docs(p, ink):
    for i in range(5):
        plate = QRectF(34 + i * 10, 22 + i * 37, 206, 28)
        p.fillRect(plate, ink(22 + i * 5))
        p.setPen(_line(ink(180)))
        p.drawRect(plate)
        p.setPen(_line(ink(90)))
        p.drawLine(QPointF(plate.left() + 14, plate.center().y()), QPointF(plate.right() - 60, plate.center().y()))
        p.drawRect(QRectF(plate.right() - 40, plate.top() + 8, 26, 12))


INSIDE = {"images": _inside_images, "audio": _inside_audio, "video": _inside_video, "docs": _inside_docs}


def _vents(p, ink, size):
    w, h = size
    p.setPen(_line(ink(90)))
    x = 18.0
    while x < w - 60:
        p.drawLine(QPointF(x, h - 11), QPointF(x + 9, 11))
        x += 11
    p.drawRect(QRectF(w - 46, 12, 14, h - 24))
    p.drawRect(QRectF(w - 26, 12, 14, h - 24))


class ServerModel(QWidget):
    picked = Signal(str)  # clic en un módulo o en su rótulo: su categoría
    hovered = Signal(str)  # el módulo bajo el cursor ("" ninguno)

    def __init__(self, theme, parent=None):
        super().__init__(parent)
        self.theme = theme
        self.setMouseTracking(True)
        self.stats = {}  # categoría -> {count, bytes, share}
        self.selected = ""
        self.hover = ""
        self.spread = 1.0  # 0: los módulos juntos, como en el servidor pequeño; 1: separados (al abrir el Server)
        self._pressed = ""
        self._plan = None  # (tamaño, Layout)

    # ---------- datos ----------

    def set_spread(self, value):
        self.spread = min(max(float(value), 0.0), 1.0)
        self.update()

    def set_stats(self, stats):
        self.stats = dict(stats or {})
        self.update()

    def set_selected(self, key):
        self.selected = key or ""
        self.update()

    def plan(self):
        size = (self.width(), self.height())
        if self._plan is None or self._plan[0] != size:
            self._plan = (size, layout(*size))
        return self._plan[1]

    # ---------- ratón: solo señalar y elegir ----------

    def _set_hover(self, key):
        if key == self.hover:
            return
        self.hover = key
        self.setCursor(Qt.PointingHandCursor if key else Qt.ArrowCursor)
        self.hovered.emit(key)
        self.update()

    def mouseMoveEvent(self, event):
        self._set_hover(pick(self.plan(), event.position()))
        event.ignore()

    def leaveEvent(self, _):
        self._set_hover("")

    def mousePressEvent(self, event):
        self._pressed = pick(self.plan(), event.position()) if event.button() == Qt.LeftButton else ""
        if not self._pressed:
            event.ignore()  # un clic en vacío es del escritorio

    def mouseReleaseEvent(self, event):
        pressed, self._pressed = self._pressed, ""
        if pressed and pick(self.plan(), event.position()) == pressed:
            self.picked.emit(pressed)
        elif not pressed:
            event.ignore()

    def mouseDoubleClickEvent(self, event):
        self._pressed = ""  # el segundo clic de un doble clic no deshace lo que eligió el primero
        if not pick(self.plan(), event.position()):
            event.ignore()

    # ---------- pintura ----------

    def _ink(self, strength=1.0):
        """`ink(alfa)`: el color del holograma con esa opacidad, atenuada o realzada por `strength`."""
        holo = QColor(self.theme.holo)
        return lambda alpha: hud.tint(holo, max(0, min(255, round(alpha * strength))))

    def _strength(self, key):
        if key == self.selected:
            return 1.2
        if key == self.hover:
            return 1.05
        return 0.55 if self.selected else 0.82

    def paintEvent(self, _):
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        p.setRenderHint(QPainter.TextAntialiasing)
        plan = self.plan()
        self._paint_projector(p, plan)
        whole = self.spread >= 0.999
        if whole:
            self._paint_rails(p, plan, front=False)
        below = 0.0
        for key in reversed(KEYS):  # de abajo arriba: sus cables y encima el módulo
            if whole:
                self._paint_cables(p, plan, below, module_y(key) - MODULE_H / 2)
                self._paint_module(p, plan, key)
            else:  # al abrirse: los módulos salen juntos y se separan hacia arriba
                p.save()
                p.translate(0, self.gather(plan, key))
                self._paint_module(p, plan, key)
                p.restore()
            below = module_y(key) + MODULE_H / 2
        if whole:
            self._paint_rails(p, plan, front=True)
            self._paint_scan(p, plan)
        if self.spread > 0.6:
            p.setOpacity((self.spread - 0.6) / 0.4)
            for key in KEYS:
                self._paint_label(p, plan, key)
        p.end()

    def gather(self, plan, key):
        """Cuánto baja en pantalla el módulo `key` mientras se despliega (0 ya desplegado): todos salen del de abajo,
        con un hueco pequeño entre uno y otro, y suben hasta su sitio."""
        lowest = module_y(KEYS[-1])
        packed = lowest + (module_y(key) - lowest) * 0.42
        here = project((0, module_y(key), 0), plan.scale, plan.origin).y()
        there = project((0, packed, 0), plan.scale, plan.origin).y()
        return (there - here) * (1.0 - self.spread)

    def _paint_projector(self, p, plan):
        """La base del holograma: un resplandor, tres anillos con marcas y la columna de luz que sube."""
        ink = self._ink()
        at = lambda points: QPolygonF([project(pt, plan.scale, plan.origin) for pt in points])
        outer = at(ring_points(RING))
        box = outer.boundingRect()
        glow = QRadialGradient(QPointF(0, 0), 1.0)
        glow.setColorAt(0.0, ink(80))
        glow.setColorAt(0.65, ink(24))
        glow.setColorAt(1.0, ink(0))
        p.save()
        p.translate(box.center())
        p.scale(box.width() / 2, box.height() / 2)
        p.setPen(Qt.NoPen)
        p.setBrush(glow)
        p.drawEllipse(QPointF(0, 0), 1.0, 1.0)
        p.restore()
        top = project((0, TOP_Y, 0), plan.scale, plan.origin).y()
        beam = QLinearGradient(0, box.center().y(), 0, top)
        beam.setColorAt(0.0, ink(34))
        beam.setColorAt(1.0, ink(0))
        inset = box.width() * 0.16
        p.setPen(Qt.NoPen)
        p.setBrush(beam)
        p.drawPolygon(QPolygonF([QPointF(box.left() + inset, box.center().y()),
                                 QPointF(box.right() - inset, box.center().y()),
                                 QPointF(box.right() - inset * 1.8, top), QPointF(box.left() + inset * 1.8, top)]))
        p.setBrush(Qt.NoBrush)
        p.setPen(QPen(ink(150), 1))
        p.drawPolygon(outer)
        ticks, inner = ring_points(RING - 0.07, count=120), ring_points(RING - 0.18, count=120)
        for i in range(120):
            p.setPen(QPen(ink(150 if i % 10 == 0 else 60), 1))
            a, b = (ticks[i], inner[i]) if i % 5 == 0 else (ticks[i], ring_points(RING - 0.12, count=120)[i])
            p.drawLine(project(a, plan.scale, plan.origin), project(b, plan.scale, plan.origin))
        dashed = at(ring_points(RING - 0.42))
        p.setPen(QPen(ink(100), 1))
        for i in range(0, dashed.count(), 4):
            p.drawLine(dashed[i], dashed[(i + 2) % dashed.count()])
        p.drawPolygon(at(ring_points(RING - 0.8)))
        p.setPen(QPen(ink(220), 2.4))
        arc = ring_points(RING + 0.09)
        for start in (6, 38, 70):
            p.drawPolyline(at(arc[start:start + 11]))

    def _paint_rails(self, p, plan, front):
        """Los cuatro rieles que sostienen las piezas: los de atrás antes que ellas y los de delante, encima."""
        ink = self._ink()
        for sx in (-1, 1):
            for sz in (-1, 1):
                if (rotate((sx * RAIL_X, 0, sz * RAIL_Z))[2] > 0) != front:
                    continue
                foot = project((sx * RAIL_X, 0.0, sz * RAIL_Z), plan.scale, plan.origin)
                head = project((sx * RAIL_X, TOP_Y + 0.12, sz * RAIL_Z), plan.scale, plan.origin)
                p.setPen(QPen(ink(80 if front else 54), 1, Qt.DashLine))
                p.drawLine(foot, head)
                p.setPen(Qt.NoPen)
                p.setBrush(ink(190 if front else 120))
                for key in KEYS:
                    node = project((sx * RAIL_X, module_y(key), sz * RAIL_Z), plan.scale, plan.origin)
                    p.drawRect(QRectF(node.x() - 1.5, node.y() - 1.5, 3, 3))

    def _paint_cables(self, p, plan, bottom, top):
        """Los cables que unen un módulo con el de debajo (o con el proyector)."""
        ink = self._ink()
        for x, z in CABLES:
            a, b = project((x, bottom, z), plan.scale, plan.origin), project((x, top, z), plan.scale, plan.origin)
            p.setPen(QPen(ink(74), 1))
            p.drawLine(a, b)
            p.setPen(Qt.NoPen)
            p.setBrush(ink(180))
            mid = (a + b) / 2
            p.drawRect(QRectF(mid.x() - 1.5, mid.y() - 2.5, 3, 5))

    def _paint_module(self, p, plan, key):
        """Un módulo: sus aristas ocultas apenas, las tres caras que se ven (rellenas y con sus detalles) y sus
        aristas con resplandor."""
        ink = self._ink(self._strength(key))
        pts = {sign: project(pt, plan.scale, plan.origin) for sign, pt in corners(module_y(key)).items()}
        faces = {  # nombre: (arriba izquierda, arriba derecha, abajo derecha, abajo izquierda), tamaño y relleno
            "front": (((-1, 1, 1), (1, 1, 1), (1, -1, 1), (-1, -1, 1)), FRONT_SIZE, 30),
            "side": (((1, 1, 1), (1, 1, -1), (1, -1, -1), (1, -1, 1)), SIDE_SIZE, 18),
            "top": (((-1, 1, -1), (1, 1, -1), (1, 1, 1), (-1, 1, 1)), TOP_SIZE, 24),
        }
        edges = {tuple(sorted((a, b))) for a in pts for b in pts if sum(i != j for i, j in zip(a, b)) == 1}
        seen = {tuple(sorted((quad[i], quad[(i + 1) % 4]))) for quad, _s, _f in faces.values() for i in range(4)}
        p.setPen(QPen(ink(50), 1))
        for a, b in sorted(edges - seen):
            p.drawLine(pts[a], pts[b])
        for name, (quad, size, fill) in faces.items():
            polygon = QPolygonF([pts[s] for s in quad])
            p.setPen(Qt.NoPen)
            p.setBrush(QColor(0, 0, 0, 112))  # el cuerpo tapa lo de detrás: así se distingue cada pieza
            p.drawPolygon(polygon)
            p.setBrush(ink(fill * (2.2 if key == self.selected else 1)))
            p.drawPolygon(polygon)
            p.save()
            p.setTransform(face_transform(pts[quad[0]], pts[quad[1]], pts[quad[3]], size), True)
            p.setBrush(Qt.NoBrush)
            self._paint_details(p, ink, key, name, size)
            p.restore()
        p.setBrush(Qt.NoBrush)
        iso3d.glow_lines(p, ink, [(pts[a], pts[b]) for a, b in sorted(seen)])  # el resplandor y la arista
        p.setPen(Qt.NoPen)
        p.setBrush(ink(255))
        for sign in sorted({s for edge in seen for s in edge}):
            p.drawEllipse(pts[sign], 1.6, 1.6)

    def _paint_details(self, p, ink, key, face, size):
        w, h = size
        p.setPen(_line(ink(60)))
        p.drawRect(QRectF(6, 5, w - 12, h - 10))
        if face == "side":
            _vents(p, ink, size)
        elif face == "top":
            INSIDE[key](p, ink)
        else:
            self._paint_front(p, ink, key)

    def _paint_front(self, p, ink, key):
        """El frente de un módulo: su icono, su código y los compartimentos, encendidos según lo que ocupa."""
        p.setPen(glyphs.pen(ink(255), 1.8))
        paint_category_glyph(p, QRectF(14, 11, 24, 24), key)
        p.setBrush(Qt.NoBrush)
        p.setFont(fonts.mono(self.theme, bold=True))
        p.setPen(ink(235))
        p.drawText(QRectF(46, 8, 66, 30), Qt.AlignLeft | Qt.AlignVCenter, CODES[key])
        share = (self.stats.get(key) or {}).get("share", 0.0)
        lit = hud.lit_segments(share * 100, BAYS)
        for i in range(BAYS):
            bay = QRectF(118 + i * 17, 10, 12, 26)
            if i < lit:
                p.fillRect(bay.adjusted(2, 8, -2, -2), ink(210))
            p.setPen(_line(ink(190 if i < lit else 90)))
            p.drawRect(bay)
            p.fillRect(QRectF(bay.left() + 4, bay.top() + 3, 4, 3), ink(255 if i < lit else 80))

    def _paint_scan(self, p, plan):
        """Las líneas de barrido del holograma, solo sobre las piezas."""
        shape = QPainterPath()
        for polygon in plan.shapes.values():
            piece = QPainterPath()
            piece.addPolygon(polygon)
            piece.closeSubpath()
            shape = shape.united(piece)
        box = shape.boundingRect()
        p.save()
        p.setClipPath(shape)
        p.setPen(QPen(self._ink()(30), 1))
        y = box.top()
        while y < box.bottom():
            p.drawLine(QPointF(box.left(), y), QPointF(box.right(), y))
            y += 4
        p.restore()

    def _paint_label(self, p, plan, key):
        """El rótulo de un módulo y la línea que lo une: nombre, cuántos archivos, cuánto ocupan y su parte."""
        t = self.theme
        lit = key in (self.selected, self.hover)
        ink = self._ink(1.2 if lit else (0.6 if self.selected else 0.9))
        rect, anchor, on_right = plan.labels[key], plan.anchors[key], plan.right[key]
        near = rect.left() if on_right else rect.right()
        line_y = rect.top() + LABEL_H * 0.7
        elbow = near - 14 if on_right else near + 14
        elbow = max(elbow, anchor.x()) if on_right else min(elbow, anchor.x())
        p.setBrush(Qt.NoBrush)
        p.setPen(QPen(ink(200), 1))
        p.drawPolyline(QPolygonF([anchor, QPointF(elbow, line_y), QPointF(near, line_y)]))
        p.drawEllipse(anchor, 3.2, 3.2)
        if lit:
            shape = hud.panel_path(rect, 8)
            p.fillPath(shape, ink(52 if key == self.selected else 26))
            p.setPen(QPen(ink(210), 1))
            p.drawPath(shape)
        stats = self.stats.get(key) or {}
        count = stats.get("count", 0)
        align = Qt.AlignLeft if on_right else Qt.AlignRight
        inner = rect.adjusted(10, 5, -10, -5)
        font = fonts.label(t, bold=True)
        p.setFont(font)
        p.setPen(QColor(t.ink) if lit else QColor(t.holo))
        name = QFontMetrics(font).elidedText(fonts.upper(dict(CATEGORIES)[key]), Qt.ElideRight, int(inner.width()))
        p.drawText(QRectF(inner.left(), inner.top(), inner.width(), 17), align | Qt.AlignVCenter, name)
        font = fonts.label(t)
        p.setFont(font)
        p.setPen(hud.tint(t.ink, 235 if lit else 200))
        size = human_size(stats.get("bytes", 0))
        word = "ARCHIVO" if count == 1 else "ARCHIVOS"
        metrics = QFontMetrics(font)
        options = (f"{count} {word} · {size}", f"{count} · {size}")  # en pantallas chicas, sin la palabra
        text = next((o for o in options if metrics.horizontalAdvance(o) <= inner.width()), options[-1])
        text = metrics.elidedText(text, Qt.ElideRight, int(inner.width()))
        p.drawText(QRectF(inner.left(), inner.top() + 19, inner.width(), 16), align | Qt.AlignVCenter, text)
        width = min(inner.width(), 132.0)
        left = inner.left() if on_right else inner.right() - width
        lit_bars = hud.lit_segments(stats.get("share", 0.0) * 100, SEGMENTS)
        step = width / SEGMENTS
        for i in range(SEGMENTS):
            p.fillRect(QRectF(left + i * step, inner.bottom() - 4, step - 2, 3), ink(235 if i < lit_bars else 60))
