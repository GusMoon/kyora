"""Compone el avatar: cada capa se pinta una vez al tamaño pedido y en cada cuadro solo se mueve y se superpone.

Los ojos y la boca cambian de forma, así que se pintan según la pose (redondeada a pocos pasos) y se recuerdan.
"""
from collections import OrderedDict
from math import ceil, floor

from PySide6.QtCore import QPointF, QRect, QRectF, Qt
from PySide6.QtGui import QImage, QPainter, QTransform

from kyora.core.avatar_motion import STILL
from kyora.core.avatar_path import bounds
from kyora.ui.avatar import art
from kyora.ui.avatar.art.spec import CANVAS, LIME
from kyora.ui.avatar.paint import paint_shapes, soft_alpha, tinted

LID_STEPS, MOUTH_STEPS = 6, 5
GAZE_STEP, BROW_STEP = 1.0, 1.0
MEMO = 32  # cuántas variantes de ojos y boca se recuerdan
GLOWS = 6  # colores de resplandor ya teñidos
MOVE_STEP, TURN_STEP = 0.25, 0.05  # lo que no llega a esto no se nota: no se repinta
GLOW_REACH = 12  # unidades del dibujo que sobresale el resplandor
PAD = 4


def _step(value, steps):
    return round(value * steps) / steps


def quantize(pose):
    """La pose redondeada: dos poses iguales aquí se ven iguales."""
    def near(value, step):
        return round(value / step) * step

    return (near(pose.torso, MOVE_STEP), near(pose.head, MOVE_STEP), near(pose.sway, TURN_STEP),
            near(pose.lock, TURN_STEP), near(pose.earring, TURN_STEP), _step(pose.lid, LID_STEPS),
            near(pose.gaze_x, GAZE_STEP), near(pose.gaze_y, GAZE_STEP), near(pose.brow_l, BROW_STEP),
            near(pose.brow_r, BROW_STEP), _step(pose.mouth, MOUTH_STEPS), pose.glow_color, _step(pose.glow, 40))


def motion_of(group, pose):
    """(desplazamiento vertical, giro en grados) de una capa en esta pose."""
    return {
        "still": (0.0, 0.0), "torso": (pose.torso, 0.0), "head": (pose.head, 0.0),
        "hair_left": (pose.head, pose.sway), "hair_right": (pose.head, -pose.sway * 0.85),
        "lock_left": (pose.head, pose.lock), "lock_right": (pose.head, -pose.lock),
        "ear_left": (pose.head, pose.earring), "ear_right": (pose.head, pose.earring * 0.8),
    }[group.motion]


def shapes_bounds(shapes):
    """El rectángulo (en unidades del dibujo) que ocupan unas formas, con margen para la tinta."""
    boxes = []
    for shape in shapes:
        left, top, right, bottom = bounds(shape.d)
        if shape.clip:
            cl, ct, cr, cb = bounds(shape.clip)
            left, top, right, bottom = max(left, cl), max(top, ct), min(right, cr), min(bottom, cb)
        if right >= left and bottom >= top:
            boxes.append((left, top, right, bottom))
    if not boxes:
        return QRectF()
    left, top = min(b[0] for b in boxes) - PAD, min(b[1] for b in boxes) - PAD
    right, bottom = max(b[2] for b in boxes) + PAD, max(b[3] for b in boxes) + PAD
    return QRectF(left, top, right - left, bottom - top)


class AvatarRenderer:
    def __init__(self, groups=None):
        self.groups = groups  # None: los del dibujo actual (la vista previa los recarga en caliente)
        self.glow = True
        self.hidden = set()  # capas que la vista previa apaga
        self.wire = False
        self.reset()

    def reset(self):
        self._key = None
        self._layers = {}
        self._dynamic = OrderedDict()
        self._glows = OrderedDict()
        self._alpha = None
        self.builds = 0

    def _all(self):
        return art.GROUPS if self.groups is None else self.groups

    def prepare(self, side_px, dpr=1.0):
        """Pinta las capas quietas para una figura de `side_px` píxeles reales de lado (una vez por tamaño)."""
        key = (side_px, dpr, self.wire)
        if key == self._key:
            return
        builds = self.builds
        self.reset()
        self._key, self.builds = key, builds + 1
        scale = side_px / CANVAS
        for group in self._all():
            if not callable(group.shapes):
                self._layers[group.name] = self._raster(group.shapes, scale)
        self._alpha = self._silhouette(scale)

    def _raster(self, shapes, scale):
        """(imagen, rectángulo en unidades) de unas formas, ajustado a píxeles enteros."""
        box = shapes_bounds(shapes)
        if box.isEmpty():
            return None
        left, top = floor(box.left() * scale), floor(box.top() * scale)
        width, height = ceil(box.right() * scale) - left, ceil(box.bottom() * scale) - top
        image = QImage(max(width, 1), max(height, 1), QImage.Format_ARGB32_Premultiplied)
        image.fill(Qt.transparent)
        p = QPainter(image)
        p.setRenderHint(QPainter.Antialiasing)
        p.translate(-left, -top)
        p.scale(scale, scale)
        paint_shapes(p, shapes, scale, self.wire)
        p.end()
        return image, QRectF(left / scale, top / scale, width / scale, height / scale)

    def _silhouette(self, scale):
        side = max(round(CANVAS * scale), 1)
        image = QImage(side, side, QImage.Format_ARGB32_Premultiplied)
        image.fill(Qt.transparent)
        p = QPainter(image)
        p.setRenderHint(QPainter.SmoothPixmapTransform)
        p.scale(scale, scale)
        for group in self._all():
            layer = self._layers.get(group.name)
            if layer and group.silhouette:
                p.drawImage(layer[1], layer[0])
        p.end()
        return soft_alpha(image, max(round(GLOW_REACH * scale), 3))

    def _glow_image(self, color):
        if color not in self._glows:
            self._glows[color] = tinted(self._alpha, color, LIME, 0.7)
            while len(self._glows) > GLOWS:
                self._glows.popitem(last=False)
        return self._glows[color]

    def _variant(self, group, pose):
        values = quantize(pose)
        lid, gx, gy, bl, br, mouth = values[5], values[6], values[7], values[8], values[9], values[10]
        key = (group.name, mouth) if group.name == "mouth" else (group.name, lid, gx, gy, bl, br)
        if key in self._dynamic:
            self._dynamic.move_to_end(key)
            return self._dynamic[key]
        rounded = STILL.__class__(lid=lid, gaze_x=gx, gaze_y=gy, brow_l=bl, brow_r=br, mouth=mouth)
        layer = self._raster(group.shapes(rounded), self._key[0] / CANVAS)
        self._dynamic[key] = layer
        while len(self._dynamic) > MEMO:
            self._dynamic.popitem(last=False)
        return layer

    def paint(self, p, target, pose=STILL):
        """Pinta el avatar dentro de `target` (un cuadrado, en coordenadas lógicas del pintor)."""
        dpr = p.device().devicePixelRatioF()
        if self._key is None:
            self.prepare(max(round(target.width() * dpr), 1), dpr)
        p.save()
        p.setRenderHint(QPainter.Antialiasing)
        p.setRenderHint(QPainter.SmoothPixmapTransform)
        p.translate(target.topLeft())
        p.scale(target.width() / CANVAS, target.height() / CANVAS)
        if self.glow and not self.wire and pose.glow > 0.01:
            p.save()
            p.setOpacity(p.opacity() * pose.glow)
            p.drawImage(QRectF(0, 0, CANVAS, CANVAS), self._glow_image(pose.glow_color))
            p.restore()
        for group in self._all():
            if group.name in self.hidden:
                continue
            layer = self._variant(group, pose) if callable(group.shapes) else self._layers.get(group.name)
            if not layer:
                continue
            dy, angle = motion_of(group, pose)
            p.save()
            if angle:
                px, py = group.pivot
                p.translate(px, py + dy)
                p.rotate(angle)
                p.translate(-px, -py)
            else:
                p.translate(0, dy)
            p.drawImage(layer[1], layer[0])
            p.restore()
        p.restore()

    def dirty_rect(self, old, new, target):
        """Qué trozo hay que repintar para pasar de la pose `old` a `new` (None: nada)."""
        a, b = quantize(old), quantize(new)
        if a == b:
            return None
        changed = {i for i, (x, y) in enumerate(zip(a, b)) if x != y}
        if not changed <= {5, 6, 7, 8, 9, 10}:  # algo más que ojos, cejas y boca: todo
            return target.toAlignedRect()
        union = QRectF()
        for group in self._all():
            if not callable(group.shapes):
                continue
            for pose in (old, new):
                layer = self._variant(group, pose) if self._key else None
                if layer:
                    union = union.united(layer[1].translated(QPointF(0, motion_of(group, pose)[0])))
        if union.isEmpty():
            return target.toAlignedRect()
        k = target.width() / CANVAS
        mapped = QTransform.fromScale(k, k).mapRect(union).translated(target.topLeft())
        return mapped.toAlignedRect().adjusted(-2, -2, 2, 2).intersected(QRect(target.toAlignedRect()))
