"""El fondo del escritorio (ver docs/design/designSystem.md, «El fondo»), calcado del ambiente de la imagen de referencia:

1. **El fondo de pantalla de Windows**, muy oscurecido y teñido de azul: se adivina sin quitarle lectura a nada. Uno claro se
   oscurece más que uno oscuro (`wall_tint`). Sin fondo, queda el casi negro.
2. La luz del reactor en el centro y una sombra hacia los bordes.
3. **La retícula**: puntos finísimos unidos por líneas, en toda la pantalla.
4. **Los círculos** que salen del centro del reactor y llegan hasta las esquinas: aros, arcos anchos, reglas y nodos.

Se pinta en 16 bits con un ruido finísimo (dither.py) y una sola vez por tamaño, tema y fondo (lo guarda HudScreen). Lo único
que se mueve es la **onda** (`wave_ring`): un aro suave que sale del centro cada `WAVE_S` segundos.
"""
import math
import random

from PySide6.QtCore import QPointF, QRect, QRectF, Qt
from PySide6.QtGui import (
    QBrush,
    QColor,
    QImage,
    QPainter,
    QPen,
    QRadialGradient,
    QRegion,
)

from kyora.ui import deskCore, dither
from kyora.ui.deskCorePaint import Ink, paint_far

DOT_STEP = 6.0  # la retícula: los px (lógicos) entre dos puntos
RINGS = (  # los aros enteros: (radio en unidades, grosor, opacidad)
    (206, 0.8, 54), (252, 0.8, 40), (318, 1.0, 54), (330, 0.7, 30), (404, 0.8, 44), (486, 1.0, 44), (498, 0.7, 26),
    (574, 0.8, 36), (668, 1.0, 34), (680, 0.7, 20), (760, 0.8, 26), (860, 0.8, 22),
)
WIDE = (  # los arcos anchos: (radio, grosor, opacidad, cuántos)
    (290, 16, 26, 3), (350, 10, 34, 4), (380, 22, 18, 3), (446, 14, 26, 4), (530, 26, 17, 4), (610, 12, 24, 5),
    (716, 30, 14, 4), (810, 16, 16, 5),
)
RULERS = ((336, 40, 64), (504, 150, 212), (504, -30, 22), (686, 100, 152), (686, 292, 340))  # (radio, desde, hasta)
WAVE_S, WAVE_WIDE = 12.0, 26.0  # la onda: cada cuánto sale y lo ancho de su luz, en unidades
WAVE_FROM = 84.0


def mean_light(image):
    """La luz media (0 a 1) de una imagen."""
    small = image.scaled(24, 24, Qt.IgnoreAspectRatio, Qt.SmoothTransformation).convertToFormat(QImage.Format_RGB32)
    return sum(small.pixelColor(x, y).lightnessF() for y in range(24) for x in range(24)) / 576


def wall_tint(light, share):
    """El color por el que se multiplica un fondo de pantalla de luz media `light` para que quede en `share`: azul, y más
    oscuro cuanto más claro sea el fondo."""
    level = max(min(share * 0.42 / max(light, 0.05), share * 1.9), share * 0.62)
    return QColor.fromRgbF(min(level * 0.62, 1.0), min(level * 0.95, 1.0), min(level * 1.45, 1.0))


def _dots(ink, dpr):
    """Un cuadro de la retícula: su punto y las dos líneas que lo unen con los de al lado."""
    side = max(round(DOT_STEP * dpr), 3)
    tile = QImage(side, side, QImage.Format_ARGB32_Premultiplied)
    tile.fill(Qt.transparent)
    p = QPainter(tile)
    p.fillRect(0, 0, side, 1, ink.color("blue_mid", 20))
    p.fillRect(0, 0, 1, side, ink.color("blue_mid", 20))
    dot = max(round(1.1 * dpr), 1)
    p.fillRect(0, 0, dot, dot, ink.color("gold", 74))
    p.end()
    return tile


def _paint_grid(p, w, h, ink, dpr):
    p.save()
    p.resetTransform()  # en píxeles de verdad: los puntos no se difuminan
    p.fillRect(QRectF(0, 0, w * dpr, h * dpr), QBrush(_dots(ink, dpr)))
    p.restore()


def _paint_rings(p, plan, theme, reach):
    """Los círculos que se abren desde el centro; `reach`: la distancia a la esquina, en unidades."""
    ink, dice = Ink(p, plan, theme), random.Random(12)
    p.save()
    p.translate(plan.center)
    p.scale(plan.unit, plan.unit)
    paint_far(ink)
    for radius, width, alpha in RINGS:
        if radius < reach:
            ink.pen("gold", width, alpha)
            p.drawEllipse(QPointF(0, 0), radius, radius)
    for radius, width, alpha, count in WIDE:
        if radius - width > reach:
            continue
        for i in range(count):
            start = 360.0 / count * i + dice.uniform(0, 40)
            span = dice.uniform(18, 58)
            ink.pen("blue_mid", width, alpha)
            ink.arc(radius, start, start + span)
            ink.pen("gold", 0.9, alpha * 1.9)  # su canto claro y el nodo donde acaba
            ink.arc(radius + width / 2, start, start + span)
            ink.fill("gold", alpha * 3)
            p.drawEllipse(polar_at(radius + width / 2, start), 1.7, 1.7)
    for radius, start, end in RULERS:
        if radius > reach:
            continue
        for i in range(int((end - start) * radius / 260)):
            ink.pen("gold", 0.8, 62 if i % 5 == 0 else 34)
            ink.ray(radius, radius + (9 if i % 5 == 0 else 5), start + i * 260 / radius)
    for degrees in (9.0, 63.0, 117.0, 171.0, 190.0, 238.0, 301.0, 349.0):  # los rayos que atraviesan los aros
        ink.pen("blue_mid", 0.8, 46)
        ink.ray(318, min(reach, 900), degrees)
        ink.fill("gold", 90)
        for radius in (318, 486, 668):
            if radius < reach:
                p.drawEllipse(polar_at(radius, degrees), 1.5, 1.5)
    p.restore()


def polar_at(radius, degrees):
    return deskCore.polar(radius, degrees)


def paint_hud_backdrop(p, w, h, theme, wall=None, dpr=1.0):
    """Pinta el fondo en `p` (un lienzo de `w` × `h`, con la escala `dpr`). `wall`: el fondo de pantalla (QImage) o None. Para
    tenerlo ya tramado, `hud_backdrop_image`."""
    t = theme
    full = QRectF(0, 0, w, h)
    plan = deskCore.core_plan(w, h, t)
    focus, reach = plan.center, math.hypot(w, h) / 2
    ink = Ink(p, plan, t)
    p.save()
    p.setRenderHints(QPainter.Antialiasing | QPainter.SmoothPixmapTransform)
    if wall is not None and not wall.isNull():
        p.drawImage(full, wall, QRectF(wall.rect()))
        p.setCompositionMode(QPainter.CompositionMode_Multiply)
        p.fillRect(full, wall_tint(mean_light(wall), t.wall_light))
        p.setCompositionMode(QPainter.CompositionMode_SourceOver)
    else:
        p.fillRect(full, QColor(t.hud_edge))
    glow = QRadialGradient(focus, reach)  # la luz azul del centro
    for stop, alpha in ((0.0, 150), (0.4, 96), (1.0, 0)):
        glow.setColorAt(stop, ink.color("hud_base", alpha))
    p.fillRect(full, glow)
    _paint_grid(p, w, h, ink, dpr)
    _paint_rings(p, plan, t, reach / plan.unit)
    shade = QRadialGradient(focus, reach)  # y la sombra de los bordes, por encima: los círculos se van apagando
    for stop, alpha in ((0.0, 0), (0.42, 0), (0.75, 92), (1.0, 176)):
        shade.setColorAt(stop, ink.color("hud_edge", alpha))
    p.fillRect(full, shade)
    p.restore()


def hud_backdrop_image(w, h, theme, dpr=1.0, wall=None):
    """El fondo ya pintado en 16 bits y tramado (dither.py), como QImage de 8 bits con la escala `dpr`."""
    return dither.render(w, h, dpr, lambda p: paint_hud_backdrop(p, w, h, theme, wall, dpr))


# ---------------------------------------------------------------- la onda

def wave_ring(now, reach):
    """(radio, luz) de la onda en el segundo `now`; `reach`: hasta dónde llega. Sale rápida y con luz, y se frena y se apaga
    camino de las esquinas."""
    share = (now % WAVE_S) / WAVE_S
    eased = 1.0 - (1.0 - share) ** 1.7
    light = min(share * 14, 1.0) * (1.0 - share) ** 1.2
    return WAVE_FROM + (reach + WAVE_WIDE - WAVE_FROM) * eased, light


def wave_region(plan, radius, pad=WAVE_WIDE, slices=28):
    """La franja de pantalla que ocupa la onda, en tiras horizontales: solo se repinta por donde pasa, no todo el círculo."""
    outer, inner = (radius + pad / 2) * plan.unit, max((radius - pad / 2) * plan.unit, 0.0)
    region, tall = QRegion(), 2 * outer / slices
    cx, cy = plan.center.x(), plan.center.y()
    for i in range(slices):
        top = -outer + i * tall
        near = 0.0 if top <= 0 <= top + tall else min(abs(top), abs(top + tall))
        far = max(abs(top), abs(top + tall))
        wide = math.sqrt(max(outer * outer - near * near, 0.0))
        hole = math.sqrt(max(inner * inner - far * far, 0.0))
        y, height = math.floor(cy + top) - 1, math.ceil(tall) + 2
        if hole <= 2:
            region += QRect(math.floor(cx - wide) - 1, y, math.ceil(2 * wide) + 2, height)
        else:
            region += QRect(math.floor(cx - wide) - 1, y, math.ceil(wide - hole) + 2, height)
            region += QRect(math.floor(cx + hole) - 1, y, math.ceil(wide - hole) + 2, height)
    return region


def paint_wave(p, plan, theme, now, reach):
    """La onda: tres aros finos con su resplandor, muy tenues."""
    radius, light = wave_ring(now, reach)
    if light <= 0.02:
        return
    p.save()
    p.setBrush(Qt.NoBrush)
    ink = Ink(p, plan, theme)
    for back, width, alpha in ((5.0, 9.0, 13), (2.0, 4.0, 22), (0.0, 1.1, 74), (9.0, 0.8, 26)):
        r = (radius - back) * plan.unit
        if r > 0:
            p.setPen(QPen(ink.color("gold", alpha * light), max(width * plan.unit, 1.0)))
            p.drawEllipse(plan.center, r, r)
    p.restore()


def corner(plan, w, h):
    """La distancia del centro del reactor a la esquina, en unidades."""
    return math.hypot(w, h) / 2 / plan.unit


