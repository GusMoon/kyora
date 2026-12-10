"""El fondo HUD del escritorio (ver Docs/DISEÑO.md, «Fondo HUD»): en lugar del fondo de pantalla, un azul marino casi
negro con la luz del holograma, como las pantallas de información de las películas pero **tranquilo**: una cuadrícula
apenas visible, un marco fino con las esquinas cortadas, reglas de marcas en los lados, unos arcos en las esquinas y
dos o tres rótulos pequeños. Todo en `theme.holo` con poca opacidad, sin brillos fuertes ni nada que se mueva.

Se pinta una sola vez por tamaño y tema (lo guarda HudScreen), así que no cuesta nada mientras está quieto.
"""
import math

from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import QColor, QFont, QPainter, QPen, QPolygonF, QRadialGradient

from kyora.ui import fonts, hud

INSET = 14  # el marco, separado de los bordes de la pantalla
CUT = 42  # lo que cortan sus esquinas
NOTCH = 220  # el ancho de la muesca de arriba, en el centro


def _ink(theme, strength=1.0):
    holo = QColor(theme.holo)
    return lambda alpha: hud.tint(holo, max(0, min(255, round(alpha * strength))))


def frame_points(w, h):
    """El contorno del marco: un rectángulo con las cuatro esquinas cortadas y una muesca arriba, en el centro."""
    left, top, right, bottom = INSET, INSET, w - INSET, h - INSET
    mid, half = w / 2, min(NOTCH, w / 4) / 2
    return [QPointF(left + CUT, top), QPointF(mid - half - 16, top), QPointF(mid - half, top + 12),
            QPointF(mid + half, top + 12), QPointF(mid + half + 16, top), QPointF(right - CUT, top),
            QPointF(right, top + CUT), QPointF(right, bottom - CUT), QPointF(right - CUT, bottom),
            QPointF(left + CUT, bottom), QPointF(left, bottom - CUT), QPointF(left, top + CUT)]


def paint_hud_backdrop(p, w, h, theme):
    """Pinta el fondo HUD en `p` (un QPainter sobre un lienzo de `w` × `h`)."""
    t = theme
    ink = _ink(t)
    full = QRectF(0, 0, w, h)
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    p.setRenderHint(QPainter.TextAntialiasing)
    # la base: azul marino en el centro que se apaga hacia los bordes
    p.fillRect(full, QColor(t.hud_edge))
    glow = QRadialGradient(QPointF(w * 0.56, h * 0.42), max(w, h) * 0.75)
    glow.setColorAt(0.0, QColor(t.hud_base))
    glow.setColorAt(0.55, hud.tint(t.hud_base, 150))
    glow.setColorAt(1.0, hud.tint(t.hud_base, 0))
    p.fillRect(full, glow)
    # un velo del holograma, muy leve, en el centro
    veil = QRadialGradient(QPointF(w * 0.56, h * 0.5), min(w, h) * 0.55)
    veil.setColorAt(0.0, ink(round(255 * t.hud_veil_alpha)))
    veil.setColorAt(1.0, ink(0))
    p.fillRect(full, veil)
    _paint_grid(p, w, h, t)
    _paint_frame(p, w, h, t)
    _paint_rulers(p, w, h, t)
    _paint_arcs(p, w, h, t)
    _paint_labels(p, w, h, t)
    p.restore()


def _paint_grid(p, w, h, t):
    """La cuadrícula: líneas finas cada `hud_grid` px y, en cada cruce de cada cuatro, una crucecita."""
    step = t.hud_grid
    faint = hud.tint(t.holo, round(255 * t.hud_grid_alpha))
    p.setPen(QPen(faint, 1))
    x = step
    while x < w:
        p.drawLine(QPointF(x + 0.5, 0), QPointF(x + 0.5, h))
        x += step
    y = step
    while y < h:
        p.drawLine(QPointF(0, y + 0.5), QPointF(w, y + 0.5))
        y += step
    p.setPen(QPen(hud.tint(t.holo, round(255 * t.hud_grid_alpha * 2.6)), 1))
    for i in range(4, int(w / step), 4):
        for j in range(4, int(h / step), 4):
            c = QPointF(i * step + 0.5, j * step + 0.5)
            p.drawLine(c - QPointF(4, 0), c + QPointF(4, 0))
            p.drawLine(c - QPointF(0, 4), c + QPointF(0, 4))


def _paint_frame(p, w, h, t):
    """El marco: el contorno fino, un trazo más fuerte en cada esquina y unos bloques en la muesca de arriba."""
    ink = _ink(t)
    line = round(255 * t.hud_line_alpha)
    points = frame_points(w, h)
    p.setBrush(Qt.NoBrush)
    p.setPen(QPen(ink(line), 1))
    p.drawPolygon(QPolygonF(points))
    p.setPen(QPen(ink(min(line * 3, 255)), 2))
    for i in (0, 5, 6, 7, 8, 9, 10, 11):  # las esquinas cortadas, más marcadas
        a, b = points[i], points[(i + 1) % len(points)]
        if abs(a.x() - b.x()) > 1 and abs(a.y() - b.y()) > 1:
            p.drawLine(a, b)
    mid = w / 2
    for k in range(5):
        p.fillRect(QRectF(mid - 46 + k * 20, INSET + 4, 12, 3), ink(line * (3 if k == 2 else 2)))
    # una segunda línea, por dentro, solo en los lados largos de abajo
    p.setPen(QPen(ink(line), 1, Qt.DashLine))
    p.drawLine(QPointF(INSET + CUT + 40, h - INSET - 8), QPointF(w * 0.3, h - INSET - 8))
    p.drawLine(QPointF(w * 0.7, h - INSET - 8), QPointF(w - INSET - CUT - 40, h - INSET - 8))


def _paint_rulers(p, w, h, t):
    """Reglas de marcas: a los dos lados (en vertical) y arriba, a los lados de la muesca."""
    color = hud.tint(t.holo, round(255 * t.hud_line_alpha * 2.2))
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    top, bottom = h * 0.3, h * 0.7
    for x, sign in ((INSET + 8, 1), (w - INSET - 8, -1)):
        i, y = 0, top
        while y <= bottom:
            tall = 9 if i % 5 == 0 else 4
            p.fillRect(QRectF(x if sign > 0 else x - tall, round(y), tall, 1), color)
            y += 8
            i += 1
    p.restore()
    hud.paint_ticks(p, w * 0.22, w / 2 - NOTCH / 2 - 30, INSET + 18, t, step=8, color=color)
    hud.paint_ticks(p, w / 2 + NOTCH / 2 + 30, w * 0.78, INSET + 18, t, step=8, color=color)


def _arc(p, center, radius, start, span):
    p.drawArc(QRectF(center.x() - radius, center.y() - radius, 2 * radius, 2 * radius),
              round(start * 16), round(span * 16))


def _paint_arcs(p, w, h, t):
    """Unos arcos finos en la esquina de abajo a la derecha y arriba a la derecha, con sus marcas."""
    ink = _ink(t)
    line = round(255 * t.hud_line_alpha)
    p.setBrush(Qt.NoBrush)
    center = QPointF(w - INSET - 70, h - t.band_height - 40)
    for radius, start, span, alpha in ((120, 95, 80, line * 2), (138, 100, 60, line), (156, 92, 30, line * 3)):
        p.setPen(QPen(ink(alpha), 1))
        _arc(p, center, radius, start, span)
    p.setPen(QPen(ink(line * 2), 1))
    for k in range(0, 80, 5):
        a = math.radians(95 + k)
        inner, outer = (112, 120) if k % 20 else (106, 120)
        p.drawLine(QPointF(center.x() + inner * math.cos(a), center.y() - inner * math.sin(a)),
                   QPointF(center.x() + outer * math.cos(a), center.y() - outer * math.sin(a)))
    top = QPointF(w - INSET - 40, INSET + 90)
    for radius, start, span, alpha in ((54, 180, 90, line * 2), (66, 190, 60, line)):
        p.setPen(QPen(ink(alpha), 1))
        _arc(p, top, radius, start, span)
    p.setPen(QPen(ink(line * 3), 2))
    _arc(p, top, 54, 200, 18)


def _paint_labels(p, w, h, t):
    """Los rótulos pequeños: el nombre del sistema bajo la muesca y unas coordenadas abajo a la izquierda. (El estado
    de abajo a la derecha lo pinta el escritorio, junto al servidor: desk_scene.py.)"""
    color = hud.tint(t.holo, round(255 * min(t.hud_line_alpha * 4.5, 0.75)))
    font = fonts.mono(t)
    font.setLetterSpacing(QFont.AbsoluteSpacing, 2.0)
    p.setFont(font)
    p.setPen(color)
    p.drawText(QRectF(w / 2 - NOTCH / 2, INSET + 14, NOTCH, 18), Qt.AlignCenter, "KYORA · SYS")
    p.drawText(QRectF(INSET + 24, h - t.band_height - 12, 280, 16), Qt.AlignLeft | Qt.AlignVCenter,
               f"GRID {t.hud_grid:03d} · {w}×{h}")
