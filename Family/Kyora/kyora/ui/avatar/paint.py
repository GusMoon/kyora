"""Convierte las formas del avatar en pintura de Qt: trazos, degradados, recortes, tinta y resplandor."""
from functools import cache

from PySide6.QtCore import QPointF, Qt
from PySide6.QtGui import (
    QBrush,
    QColor,
    QImage,
    QLinearGradient,
    QPainter,
    QPainterPath,
    QPen,
    QRadialGradient,
)

from kyora.core.avatar_path import parse
from kyora.ui.avatar.art.spec import Gradient

MIN_INK_PX = 0.8  # por debajo, las líneas finas desaparecen al reducir el dibujo


@cache
def to_qpath(d):
    path = QPainterPath()
    path.setFillRule(Qt.WindingFill)
    for letter, n in parse(d):
        if letter == "M":
            path.moveTo(n[0], n[1])
        elif letter == "L":
            path.lineTo(n[0], n[1])
        elif letter == "Q":
            path.quadTo(n[0], n[1], n[2], n[3])
        elif letter == "C":
            path.cubicTo(n[0], n[1], n[2], n[3], n[4], n[5])
        else:
            path.closeSubpath()
    return path


def brush(fill):
    if not isinstance(fill, Gradient):
        return QBrush(QColor(fill))
    if fill.radius:
        gradient = QRadialGradient(QPointF(*fill.start), fill.radius)
    else:
        gradient = QLinearGradient(QPointF(*fill.start), QPointF(*fill.end))
    for position, color in fill.stops:
        gradient.setColorAt(position, QColor(color))
    return QBrush(gradient)


def tapered(path, widths, scale=1.0):
    """El contorno relleno de un trazo que empieza fino, engorda hacia el medio y vuelve a afinarse."""
    length = path.length()
    if length <= 0:
        return QPainterPath()
    start, middle, end = (max(w, MIN_INK_PX / scale) for w in widths)
    steps = max(int(length * scale / 3), 8)
    left, right = [], []
    for i in range(steps + 1):
        t = i / steps
        percent = path.percentAtLength(length * t)
        point = path.pointAtPercent(percent)
        before = path.pointAtPercent(path.percentAtLength(max(length * t - 1.5, 0)))
        after = path.pointAtPercent(path.percentAtLength(min(length * t + 1.5, length)))
        dx, dy = after.x() - before.x(), after.y() - before.y()
        norm = (dx * dx + dy * dy) ** 0.5 or 1.0
        width = start + (middle - start) * (t * 2) if t < 0.5 else middle + (end - middle) * (t * 2 - 1)
        nx, ny = -dy / norm * width / 2, dx / norm * width / 2
        left.append(QPointF(point.x() + nx, point.y() + ny))
        right.append(QPointF(point.x() - nx, point.y() - ny))
    outline = QPainterPath()
    outline.setFillRule(Qt.WindingFill)
    outline.moveTo(left[0])
    for point in left[1:]:
        outline.lineTo(point)
    for point in reversed(right):
        outline.lineTo(point)
    outline.closeSubpath()
    return outline


def paint_shape(p, shape, scale=1.0, wire=False):
    """`scale`: píxeles reales por unidad del dibujo (para que la tinta fina no se pierda)."""
    path = to_qpath(shape.d)
    if wire:
        pen = QPen(QColor("#ffffff"), 1.0)
        pen.setCosmetic(True)
        p.strokePath(path, pen)
        return
    p.save()
    if shape.opacity < 1.0:
        p.setOpacity(p.opacity() * shape.opacity)
    if shape.clip:
        p.setClipPath(to_qpath(shape.clip), Qt.IntersectClip)
    if shape.fill is not None:
        p.fillPath(path, brush(shape.fill))
    if shape.taper:
        p.fillPath(tapered(path, shape.taper, scale), QColor(shape.color))
    elif shape.ink:
        width = max(shape.ink, MIN_INK_PX / scale)
        p.strokePath(path, QPen(QColor(shape.color), width, Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin))
    p.restore()


def paint_shapes(p, shapes, scale=1.0, wire=False):
    for shape in shapes:
        paint_shape(p, shape, scale, wire)


def soft_alpha(silhouette, reach):
    """La silueta difuminada (reducir y volver a ampliar dos veces): la base del resplandor, sin color."""
    size = silhouette.size()
    image = silhouette
    for factor in (reach, max(reach // 2, 2)):
        small = image.scaled(max(size.width() // factor, 1), max(size.height() // factor, 1),
                             Qt.IgnoreAspectRatio, Qt.SmoothTransformation)
        image = small.scaled(size, Qt.IgnoreAspectRatio, Qt.SmoothTransformation)
    return image.convertToFormat(QImage.Format_ARGB32_Premultiplied)


def tinted(alpha, color, other=None, share=0.0):
    """El resplandor con color; con `other`, hacia la derecha se va mezclando con él (`share`, 0-1)."""
    image = alpha.copy()
    painter = QPainter(image)
    painter.setCompositionMode(QPainter.CompositionMode_SourceIn)
    fill = QBrush(QColor(color))
    if other:
        a, b = QColor(color), QColor(other)
        mixed = QColor.fromRgbF(*(x + (y - x) * share for x, y in zip(a.getRgbF()[:3], b.getRgbF()[:3])))
        gradient = QLinearGradient(image.width() * 0.35, 0, image.width() * 0.75, 0)
        gradient.setColorAt(0.0, a)
        gradient.setColorAt(1.0, mixed)
        fill = QBrush(gradient)
    painter.fillRect(image.rect(), fill)
    painter.end()
    return image
