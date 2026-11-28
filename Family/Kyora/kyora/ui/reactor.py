"""El reactor del centro del escritorio (ver Docs/DISEÑO.md): su geometría, su pintura y qué hay bajo el cursor. Solo
números y QPainter: no sabe nada del núcleo.

De dentro a fuera: el núcleo con la hora, la fecha y el clima; un aro de marcas con el arco de los segundos; el aro de
las apps abiertas, cada una dentro del arco de su escritorio; el aro de los escritorios, que se divide en tantas partes
como escritorios haya; y alrededor, los porcentajes del equipo.

Los ángulos van en grados desde arriba, en el sentido de las agujas del reloj. Los radios, como fracción de `radius`.
"""
import math
from dataclasses import dataclass

from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import (
    QColor,
    QFontMetrics,
    QPainter,
    QPainterPath,
    QPen,
    QRadialGradient,
)

from kyora.ui import fonts, glyphs
from kyora.ui.bar import MONTHS, WEEKDAYS

CORE = 0.34
TICKS_IN, TICKS_OUT = 0.37, 0.41
SECONDS = 0.432
APPS = 0.54
DESK_IN, DESK_OUT = 0.665, 0.765
EDGE = 0.80
METRIC = 0.875
METRIC_W = 0.03
LABEL = 0.95
GAP = 2.5  # grados libres entre un escritorio y otro
METRIC_SPAN = 28
SEGMENTS = 14
# el centro de cada porcentaje: tres a la derecha (de arriba abajo) y tres a la izquierda
METRIC_SLOTS = {"cpu": 55, "ram": 90, "disk": 125, "battery": 305, "volume": 270, "brightness": 235}
MARGIN = 24  # el aire arriba y abajo
SIDE_ROOM = 190  # sitio a cada lado para los rótulos de los porcentajes
MIN_RADIUS = 160.0
SPACE = 6  # entre dos apps del mismo escritorio


@dataclass
class Spot:
    """Un nodo del aro de las apps: una ventana ("win") o «las que no caben» de un escritorio ("more")."""

    kind: str
    desktop: int
    center: QPointF
    size: float
    app: dict | None = None
    count: int = 0

    @property
    def name(self):
        return f"win:{self.app['hwnd']}" if self.kind == "win" else f"desk:{self.desktop}"


class Geometry:
    def __init__(self, width, height):
        self.center = QPointF(width / 2, height / 2)
        self.radius = max(min(height / 2 - MARGIN, width / 2 - SIDE_ROOM), MIN_RADIUS)

    def at(self, fraction, degrees):
        a, r = math.radians(degrees), fraction * self.radius
        return QPointF(self.center.x() + math.sin(a) * r, self.center.y() - math.cos(a) * r)

    def circle(self, fraction):
        r = fraction * self.radius
        return QRectF(self.center.x() - r, self.center.y() - r, 2 * r, 2 * r)

    def polar(self, point):
        """(fracción del radio, grados) de un punto."""
        dx, dy = point.x() - self.center.x(), point.y() - self.center.y()
        return math.hypot(dx, dy) / self.radius, math.degrees(math.atan2(dx, -dy)) % 360

    def desktop_arc(self, index, count):
        """(inicio, abertura) del arco del escritorio `index` de `count`: el primero, centrado arriba."""
        sector = 360 / max(count, 1)
        return index * sector - sector / 2 + GAP / 2, sector - GAP

    def desktop_under(self, point, count):
        fraction, degrees = self.polar(point)
        if not DESK_IN <= fraction <= DESK_OUT:
            return None
        sector = 360 / max(count, 1)
        return int(((degrees + sector / 2) % 360) // sector)

    def app_size(self):
        return min(max(self.radius * 0.13, 30.0), 54.0)

    def spots(self, apps, count):
        """Los nodos del aro de las apps: las de cada escritorio, repartidas dentro de su arco. Si no caben, la última
        plaza dice cuántas faltan."""
        size, result = self.app_size(), []
        for index in range(max(count, 1)):
            mine = [a for a in apps if a.get("index") == index]
            if not mine:
                continue
            start, span = self.desktop_arc(index, count)
            fit = max(int(math.radians(span) * APPS * self.radius // (size + SPACE)), 1)
            shown = mine if len(mine) <= fit else mine[:fit - 1]
            slots = len(shown) + (len(shown) < len(mine))
            for k, app in enumerate(shown):
                result.append(Spot("win", index, self.at(APPS, start + span * (k + 0.5) / slots), size, app))
            if len(shown) < len(mine):
                result.append(Spot("more", index, self.at(APPS, start + span * (slots - 0.5) / slots), size,
                                   count=len(mine) - len(shown)))
        return result

    def under(self, point, spots, count):
        """Qué hay bajo `point`: "win:<ventana>", "desk:<n>", "clock" (el núcleo) o None."""
        for spot in spots:
            if math.hypot(point.x() - spot.center.x(), point.y() - spot.center.y()) <= spot.size / 2 + 2:
                return spot.name
        if self.polar(point)[0] <= CORE:
            return "clock"
        desktop = self.desktop_under(point, count)
        return None if desktop is None else f"desk:{desktop}"

    def bounds(self):
        return self.circle(1.0)


# ---------------------------------------------------------------- pintura

def _tint(color, alpha):
    c = QColor(color)
    c.setAlpha(alpha)
    return c


def _white(alpha):
    return QColor(255, 255, 255, alpha)


def _arc(p, g, fraction, start, span, color, width):
    """Un arco de `span` grados desde `start` (en el sentido de las agujas)."""
    p.setPen(QPen(QColor(color), width, Qt.SolidLine, Qt.FlatCap))
    p.setBrush(Qt.NoBrush)
    p.drawArc(g.circle(fraction), round((90 - start) * 16), round(-span * 16))


def _glow_arc(p, g, fraction, start, span, color, width):
    _arc(p, g, fraction, start, span, _tint(color, 45), width * 3.5)
    _arc(p, g, fraction, start, span, color, width)


def sector_path(g, inner, outer, start, span):
    """El trozo de aro entre los radios `inner` y `outer`, desde `start` y `span` grados."""
    path = QPainterPath()
    path.arcMoveTo(g.circle(outer), 90 - start)
    path.arcTo(g.circle(outer), 90 - start, -span)
    path.arcTo(g.circle(inner), 90 - start - span, span)
    path.closeSubpath()
    return path


def paint_frame(p, g, theme, seconds):
    """La estructura del reactor: el disco, las marcas, el arco de los segundos, las guías y los arcos decorativos."""
    r, accent = g.radius, QColor(theme.gold)
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    shade = QRadialGradient(g.center, r * 0.98)
    shade.setColorAt(0.0, QColor(0, 0, 0, 150))
    shade.setColorAt(0.8, QColor(0, 0, 0, 90))
    shade.setColorAt(1.0, QColor(0, 0, 0, 0))
    p.setPen(Qt.NoPen)
    p.setBrush(shade)
    p.drawEllipse(g.circle(0.98))
    # el núcleo
    p.setBrush(QColor(0, 0, 0, 120))
    p.setPen(QPen(_white(70), 1))
    p.drawEllipse(g.circle(CORE))
    for start, span in ((-34, 68), (100, 44), (216, 44)):
        _glow_arc(p, g, CORE + 0.016, start, span, accent, max(r * 0.008, 2))
    # las marcas: cada cinco, una larga
    for i in range(120):
        major = i % 5 == 0
        p.setPen(QPen(_white(140 if major else 55), 1.4 if major else 1))
        p.drawLine(g.at(TICKS_IN if major else TICKS_IN + 0.018, i * 3), g.at(TICKS_OUT, i * 3))
    # los segundos
    _arc(p, g, SECONDS, 0, 360, _white(22), 1)
    if seconds:
        _glow_arc(p, g, SECONDS, 0, seconds * 6, accent, 2)
    p.setPen(Qt.NoPen)
    p.setBrush(accent)
    p.drawEllipse(g.at(SECONDS, seconds * 6), 3.5, 3.5)
    # la guía de las apps: puntitos entre dos líneas finas
    for fraction in (APPS - 0.082, APPS + 0.082):
        _arc(p, g, fraction, 0, 360, _white(24), 1)
    p.setPen(Qt.NoPen)
    p.setBrush(_white(60))
    for i in range(90):
        p.drawEllipse(g.at(APPS, i * 4), 1, 1)
    # el borde y sus cuatro anillos pequeños
    _arc(p, g, EDGE, 0, 360, _white(45), 1)
    for degrees in (45, 135, 225, 315):
        at = g.at(EDGE, degrees)
        p.setBrush(QColor(0, 0, 0, 220))
        p.setPen(QPen(_white(120), 1))
        p.drawEllipse(at, r * 0.018, r * 0.018)
        p.setPen(Qt.NoPen)
        p.setBrush(accent)
        p.drawEllipse(at, r * 0.006, r * 0.006)
    # arcos gruesos arriba y abajo, partidos, con un tramo del acento
    for middle in (0, 180):
        _arc(p, g, METRIC + 0.02, middle - 34, 20, _white(150), max(r * 0.012, 3))
        _glow_arc(p, g, METRIC + 0.02, middle - 12, 32, accent, max(r * 0.012, 3))
        _arc(p, g, METRIC + 0.02, middle + 22, 12, _white(150), max(r * 0.012, 3))
        _arc(p, g, METRIC - 0.025, middle - 30, 60, _white(50), 1)
        for step in range(-15, 16):
            p.setPen(QPen(_white(70), 1))
            p.drawLine(g.at(0.965, middle + step * 2), g.at(0.985 if step % 5 else 1.0, middle + step * 2))
    p.restore()


def paint_core(p, g, theme, now, weather):
    """La hora, la fecha y el clima en el centro."""
    r, c = g.radius, g.center
    p.save()
    p.setRenderHint(QPainter.Antialiasing)

    def row(offset, height, text, font, color):
        half = math.sqrt(max((CORE * r) ** 2 - (abs(offset) * r + height / 4) ** 2, 400))
        width = 2 * half - 12
        p.setFont(font)
        p.setPen(QColor(color))
        shown = QFontMetrics(font).elidedText(text, Qt.ElideRight, int(width))
        p.drawText(QRectF(c.x() - width / 2, c.y() + offset * r - height / 2, width, height), Qt.AlignCenter, shown)

    small = fonts.label(theme)
    small.setPixelSize(round(min(max(r * 0.036, 12), 17)))
    date = f"{WEEKDAYS[now.weekday()]} {now.day} {MONTHS[now.month - 1]} {now.year}"
    row(-0.18, 22, fonts.upper(date), small, theme.accent_text)
    row(-0.045, r * 0.2, f"{now:%H:%M}", fonts.display(theme, round(r * 0.17)), theme.ink)
    data = weather if isinstance(weather, dict) else {}
    if data and "error" not in data and data.get("temp") is not None:
        font = fonts.display(theme, round(max(r * 0.075, 18)))
        temp = f"{data['temp']} °C"
        side = max(r * 0.07, 18)
        total = side + 10 + QFontMetrics(font).horizontalAdvance(temp)
        left, middle = c.x() - total / 2, c.y() + 0.11 * r
        glyph = glyphs.WEATHER.get(data.get("icon"))
        if glyph is not None:
            p.setPen(glyphs.pen(QColor(theme.accent_text), 1.5))
            p.setBrush(Qt.NoBrush)
            glyph(p, QRectF(left, middle - side / 2, side, side))
        p.setFont(font)
        p.setPen(QColor(theme.ink))
        p.drawText(QRectF(left + side + 10, middle - r * 0.06, total, r * 0.12), Qt.AlignVCenter | Qt.AlignLeft, temp)
        detail = " · ".join(str(v) for v in (data.get("text"), data.get("place")) if v)
        row(0.205, 20, fonts.upper(detail), small, theme.dim)
    else:
        row(0.13, 20, "SIN DATOS DEL CLIMA", small, theme.dim)
    p.restore()


def paint_desktops(p, g, theme, count, active, hover):
    """Las pestañas de los escritorios: el aro dividido en tantas partes como haya, con su número."""
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    font = fonts.mono(theme, round(min(max(g.radius * 0.048, 13), 22)), bold=True)
    if count > 1:  # una raya fina entre las apps de un escritorio y las del siguiente
        p.setPen(QPen(_white(45), 1))
        for index in range(count):
            edge = g.desktop_arc(index, count)[0] - GAP / 2
            p.drawLine(g.at(APPS - 0.082, edge), g.at(DESK_IN, edge))
    for index in range(max(count, 1)):
        start, span = g.desktop_arc(index, count)
        path = sector_path(g, DESK_IN, DESK_OUT, start, span)
        on, over = index == active, hover == f"desk:{index}"
        p.setPen(QPen(QColor(theme.gold) if on or over else _white(65), 1.2))
        p.setBrush(_tint(theme.gold, 215) if on else _tint(theme.gold, 60) if over else _white(14))
        p.drawPath(path)
        _arc(p, g, DESK_OUT + 0.012, start + 1.5, max(span - 3, 1), theme.gold if on else _white(50), 3 if on else 1)
        at = g.at((DESK_IN + DESK_OUT) / 2, start + span / 2)
        p.setFont(font)
        p.setPen(QColor(theme.on_accent if on else theme.ink))
        p.drawText(QRectF(at.x() - 30, at.y() - 15, 60, 30), Qt.AlignCenter, str(index + 1))
    p.restore()


def paint_apps(p, g, theme, spots, active, visible, hover, icon):
    """Las apps en su aro. `visible`: las que se ven en pantalla; `icon(app, px)` da el icono de una."""
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    p.setRenderHint(QPainter.SmoothPixmapTransform)
    for spot in spots:
        here, over = spot.desktop == active, hover == spot.name and spot.kind == "win"
        radius = spot.size / 2
        if over:
            p.setPen(QPen(_tint(theme.gold, 60), 7))
            p.setBrush(Qt.NoBrush)
            p.drawEllipse(spot.center, radius + 2, radius + 2)
        shown = spot.kind == "win" and spot.app["hwnd"] in visible
        edge = QColor(theme.gold) if over or shown else _white(150 if here else 60)
        p.setBrush(QColor(9, 11, 14, 235))
        p.setPen(QPen(edge, 1.8 if over or shown else 1.2))
        p.drawEllipse(spot.center, radius, radius)
        p.setOpacity(1.0 if here or over else 0.55)
        if spot.kind == "win":
            side = round(spot.size * 0.56)
            p.drawPixmap(QRectF(spot.center.x() - side / 2, spot.center.y() - side / 2, side, side).toRect(),
                         icon(spot.app, side))
        else:
            p.setFont(fonts.mono(theme, 12, bold=True))
            p.setPen(QColor(theme.ink))
            p.drawText(QRectF(spot.center.x() - radius, spot.center.y() - radius, spot.size, spot.size),
                       Qt.AlignCenter, f"+{spot.count}")
        p.setOpacity(1.0)
    p.restore()


def paint_tooltip(p, g, theme, spot):
    """El nombre de la app bajo el cursor, encima de su nodo (debajo si no cabe)."""
    font = fonts.text(theme, 14)
    metrics = QFontMetrics(font)
    text = " · ".join(v for v in (spot.app.get("app"), spot.app.get("title")) if v)
    text = metrics.elidedText(text, Qt.ElideRight, 360)
    width = metrics.horizontalAdvance(text) + 24
    top = spot.center.y() - spot.size / 2 - 38
    if top < 4:
        top = spot.center.y() + spot.size / 2 + 8
    box = QRectF(spot.center.x() - width / 2, top, width, 30)
    p.save()
    p.fillRect(box, QColor(9, 11, 14, 240))
    p.setPen(QPen(QColor(theme.gold_line), 1))
    p.setBrush(Qt.NoBrush)
    p.drawRect(box)
    p.setFont(font)
    p.setPen(QColor(theme.ink))
    p.drawText(box, Qt.AlignCenter, text)
    p.restore()


def paint_metrics(p, g, theme, metrics):
    """Los porcentajes del equipo alrededor: cada uno, un arco segmentado que se llena hacia arriba y su rótulo fuera.
    `metrics`: [(clave de METRIC_SLOTS, rótulo, valor 0-100, aviso)]."""
    r = g.radius
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    width = max(r * METRIC_W, 7)
    value_font = fonts.display(theme, round(min(max(r * 0.075, 20), 34)))
    label_font = fonts.label(theme)
    for key, label, value, warn in metrics:
        middle = METRIC_SLOTS[key]
        right = middle < 180
        color = QColor(theme.warn if warn else theme.gold)
        step = METRIC_SPAN / SEGMENTS
        lit = 0 if value <= 0 else max(1, min(SEGMENTS, round(value * SEGMENTS / 100)))
        for i in range(SEGMENTS):  # el primero es el de abajo
            start = (middle + METRIC_SPAN / 2 - (i + 1) * step) if right else (middle - METRIC_SPAN / 2 + i * step)
            _arc(p, g, METRIC, start + 0.25, step - 0.5, color if i < lit else _white(30), width)
        _arc(p, g, METRIC + 0.028, middle - METRIC_SPAN / 2, METRIC_SPAN, _white(60), 1)
        anchor = g.at(LABEL, middle)
        p.setPen(QPen(_white(90), 1))
        p.drawLine(g.at(METRIC + 0.032, middle), anchor)
        reach = 12 if right else -12
        p.drawLine(anchor, QPointF(anchor.x() + reach, anchor.y()))
        box = QRectF(anchor.x() + reach + 6 if right else anchor.x() + reach - 146, anchor.y() - 26, 140, 52)
        side = Qt.AlignLeft if right else Qt.AlignRight
        p.setFont(label_font)
        p.setPen(QColor(theme.dim))
        p.drawText(QRectF(box.left(), box.top(), box.width(), 18), side | Qt.AlignVCenter, fonts.upper(label))
        p.setFont(value_font)
        p.setPen(QColor(theme.warn if warn else theme.ink))
        p.drawText(QRectF(box.left(), box.top() + 18, box.width(), 34), side | Qt.AlignVCenter, f"{value}%")
    p.restore()
