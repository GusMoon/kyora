"""La pintura del reactor del escritorio (la geometría y los textos, en deskCore.py). Todo se pinta en las unidades de la
referencia: el pintor se pone en el centro del núcleo y a escala, y las medidas son las de aquella imagen.

`Reactor` guarda lo quieto en un `QPixmap` que solo se rehace cuando cambia un dato, el cursor o el tamaño; cada cuadro pinta
encima lo vivo: los arcos, el sonido, la K (holoArt.py) y el holograma que cambia (holoModels.py).
"""
import math

from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import (
    QColor,
    QFontMetricsF,
    QLinearGradient,
    QPainter,
    QPainterPath,
    QPen,
    QPixmap,
    QPolygonF,
    QRadialGradient,
    QTransform,
)

from kyora.ui import fonts, holoArt, holoModels, hud
from kyora.ui.deskCore import (
    LIST_DOT,
    LIST_STEP,
    LIST_TOP,
    LIST_X,
    area,
    bar_angles,
    bar_level,
    icon_source,
    outline,
    piece_of,
    polar,
    spoke,
    to_screen,
)
from kyora.ui.icons import app_icon

MARK_BOX = QRectF(-46, -46, 92, 92)  # la K, dentro del aro dentado
MODEL_BOX = QRectF(-168, -58, 78, 70)  # el holograma que cambia, en la pieza de diagnóstico
TEETH, TEETH_IN, TEETH_OUT = 60, 58.0, 68.0  # el aro dentado
BARS_IN, BARS_LONG = 79.0, 27.0  # las barras del sonido: dónde nacen y lo más que crecen
MIN_PX = 9.0  # ninguna letra se pinta más pequeña
SPINNERS = (  # arcos que se mueven: (radio, inicio, tamaño, grados por segundo, grosor, tono)
    (73.5, 100.0, 44.0, 9.0, 2.4, "gold"), (73.5, 262.0, 36.0, 9.0, 2.4, "gold"), (54.0, 20.0, 80.0, -14.0, 2.0, "gold"),
    (54.0, 200.0, 80.0, -14.0, 2.0, "gold"), (50.5, 120.0, 130.0, 7.0, 0.8, "blue_mid"),
)


# ---------------------------------------------------------------- las herramientas

class Ink:
    """El pintor, ya puesto en el centro y a escala, con los tonos del tema."""

    def __init__(self, p, plan, theme):
        self.p, self.unit, self.theme = p, plan.unit, theme

    def color(self, tone, alpha=255):
        return hud.tint(QColor(getattr(self.theme, tone)), max(0, min(255, round(alpha))))

    def pen(self, tone, width=1.0, alpha=255):
        """Una línea de `width` unidades, que nunca baja de un píxel de la pantalla."""
        pen = QPen(self.color(tone, alpha), max(width, 1.0 / self.unit))
        pen.setCapStyle(Qt.FlatCap)
        pen.setJoinStyle(Qt.MiterJoin)
        self.p.setPen(pen)
        self.p.setBrush(Qt.NoBrush)

    def fill(self, tone, alpha=255):
        self.p.setPen(Qt.NoPen)
        self.p.setBrush(self.color(tone, alpha))

    def line(self, x0, y0, x1, y1):
        self.p.drawLine(QPointF(x0, y0), QPointF(x1, y1))

    def link(self, r0, a0, r1, a1):
        self.p.drawLine(polar(r0, a0), polar(r1, a1))

    def ray(self, r0, r1, degrees):
        self.link(r0, degrees, r1, degrees)

    def arc(self, radius, start, end):
        self.p.drawArc(QRectF(-radius, -radius, 2 * radius, 2 * radius), round(start * 16), round((end - start) * 16))

    def band(self, r0, r1, start, end):
        """Un trozo de anillo entre dos radios."""
        self.p.drawPolygon(outline(("a", r1, start, end), ("a", r0, end, start)))

    # ---------- letras ----------

    def font(self, size, bold=False, mono=False):
        """La letra a 100 px (se pinta reducida, como dibujo: así gira y se curva sin saltos) y su escala."""
        size = max(size, MIN_PX / self.unit)
        font = fonts.mono(self.theme, 100, bold=bold) if mono else fonts.text(self.theme, 100, bold=bold)
        return font, size / 100.0

    def fitted(self, text, size, room, bold=False, mono=False):
        """(texto, tamaño) que caben en `room`: primero se encoge hasta lo mínimo que se lee y luego se corta."""
        font, k = self.font(size, bold, mono)
        full = QFontMetricsF(font).horizontalAdvance(text) * k
        if full > room:
            size = size * room / full
        font, k = self.font(size, bold, mono)
        return QFontMetricsF(font).elidedText(text, Qt.ElideRight, room / k + 1), size

    def text(self, x, y, text, size, tone, angle=0.0, align="left", room=None, bold=False, mono=False):
        """Una línea con su base en (x, y), girada `angle` grados con el reloj."""
        if room is not None:
            text, size = self.fitted(text, size, room, bold, mono)
        font, k = self.font(size, bold, mono)
        wide = QFontMetricsF(font).horizontalAdvance(text)
        path = QPainterPath()
        path.addText({"left": 0.0, "center": -wide / 2, "right": -wide}[align], 0.0, font, text)
        path.setFillRule(Qt.WindingFill)
        self.fill(tone)
        self.p.drawPath(QTransform().translate(x, y).rotate(angle).scale(k, k).map(path))

    def curved(self, radius, degrees, text, size, tone, align="center", room=None, bold=False, inward=False, spacing=0.0,
               mono=False):
        """Texto sobre un arco: se lee con el reloj y con la cabeza hacia fuera o, con `inward`, contra el reloj y con la cabeza
        hacia el centro (lo de abajo). `room`: los grados que tiene; `degrees`: su centro, o donde empieza con "left"."""
        if room is not None:
            limit = math.radians(room) * radius - spacing * len(text)
            text, size = self.fitted(text, size, max(limit, 4.0), bold, mono)
        font, k = self.font(size, bold, mono)
        metrics = QFontMetricsF(font)
        steps = [metrics.horizontalAdvance(ch) * k + spacing for ch in text]
        way = 1.0 if inward else -1.0
        at = degrees - (way * math.degrees(sum(steps) / 2 / radius) if align == "center" else 0.0)
        path = QPainterPath()
        for ch, step in zip(text, steps):
            half = way * math.degrees(step / 2 / radius)
            at += half
            glyph = QPainterPath()
            glyph.addText(-(step - spacing) / 2 / k, 0.0, font, ch)
            spot = polar(radius, at)
            turn = 270.0 - at if inward else 90.0 - at
            path.addPath(QTransform().translate(spot.x(), spot.y()).rotate(turn).scale(k, k).map(glyph))
            at += half
        path.setFillRule(Qt.WindingFill)
        self.fill(tone)
        self.p.drawPath(path)


# ---------------------------------------------------------------- lo que nunca cambia

def paint_far(ink):
    """Lo más tenue, detrás de todo: arcos grandes, líneas largas y manchas de puntos."""
    ink.pen("blue_mid", 1.2, 120)
    ink.arc(277, 34, 1)
    ink.line(277, -5, 284, -5)
    ink.arc(284, 1, -32)
    ink.pen("blue_deep", 1.0, 90)
    ink.arc(218, 44, 12)
    ink.arc(290, 156, 143)
    ink.line(-300, 32, -236, 24)
    ink.line(290, -40, 316, -44)
    ink.pen("blue_deep", 6.0, 60)
    ink.arc(107, 62, 34)
    ink.arc(107, 256, 290)
    ink.arc(196, 300, 312)
    for radius, width, alpha, start, end in (  # la maquinaria a oscuras de la referencia
            (118, 9, 46, 200, 246), (133, 14, 34, 332, 392), (176, 16, 30, 52, 118), (207, 5, 40, 62, 108),
            (182, 12, 34, 262, 296), (212, 18, 24, 268, 318), (236, 4, 46, 44, 69), (246, 10, 22, 330, 352)):
        ink.pen("blue_deep", width, alpha)
        ink.arc(radius, start, end)
    ink.pen("blue_deep", 1.0, 70)
    for degrees in (48, 55, 84, 96, 262, 274, 290, 304):
        ink.ray(168, 180, degrees)
    ink.fill("blue_mid", 90)
    for cx, cy, turn in ((-272, 84, 24), (-286, -66, -18), (226, -112, -20), (236, 150, 30), (-30, 172, 0)):
        ink.p.save()
        ink.p.translate(cx, cy)
        ink.p.rotate(turn)
        for row in range(4):
            for col in range(5):
                ink.p.drawRect(QRectF(col * 5, row * 5, 2.4, 1.2))
        ink.p.restore()


def paint_arcs(ink):
    """Los arcos gruesos de alrededor."""
    ink.fill("gold", 245)
    for r0, r1, start, end in ((92, 97, 77, 128), (91, 97, 257, 311), (151, 157, 32, 27), (150, 155.5, -78, -93)):
        ink.band(r0, r1, start, end)
    ink.pen("gold", 1.2, 230)
    ink.arc(92, 128, 146)
    ink.arc(92, 246, 257)
    ink.pen("blue_mid", 1.0, 220)
    ink.arc(92, 77, -12)
    ink.fill("gold", 205)
    for i in range(30):  # los tramos partidos
        ink.band(151, 157, 26.4 - i * 1.32, 25.4 - i * 1.32)
        if i < 25:
            ink.band(150, 155.5, -46 - i * 1.28, -47 - i * 1.28)
    ink.pen("gold", 2.6)
    ink.arc(167.5, 43, -13)
    ink.arc(164.5, -45, -104)


def paint_ring(ink):
    """El núcleo sin su K: el resplandor, los aros y el aro dentado."""
    p, middle = ink.p, QPointF(0, 0)
    glow = QRadialGradient(middle, 76)
    glow.setColorAt(0.0, ink.color("blue_mid", 84))
    glow.setColorAt(0.6, ink.color("blue_deep", 44))
    glow.setColorAt(1.0, ink.color("blue_deep", 0))
    p.setPen(Qt.NoPen)
    p.setBrush(glow)
    p.drawEllipse(middle, 76, 76)
    ink.pen("gold", 1.0, 200)
    for radius in (TEETH_IN - 1.4, TEETH_OUT + 1.2):
        p.drawEllipse(middle, radius, radius)
    step = 360.0 / TEETH
    for i in range(TEETH):
        ink.fill("gold" if i % 5 else "blue_mid", 205)
        ink.band(TEETH_IN, TEETH_OUT, i * step + 0.7, (i + 1) * step - 0.7)
    ink.pen("blue_pale", 1.4, 170)
    for i in range(180):  # el aro de puntos claros
        ink.p.drawPoint(polar(71, i * 2.0))
    ink.pen("blue_mid", 1.0)
    p.drawEllipse(middle, 76, 76)


# ---------------------------------------------------------------- lo que dicen los datos

def paint_scale(ink, core):
    """La escala de arriba con la N y, sobre su arco, la hora, la fecha y el clima."""
    ink.pen("gold", 1.2, 230)
    ink.arc(144, 140, -4)
    for i in range(145):  # las marcas, una por grado
        ink.pen("gold", 1.4 if i % 2 == 0 else 1.0, 235)
        ink.ray(138.8 if i % 2 == 0 else 140.0, 144, 140 - i)
    ink.pen("blue_mid", 1.0)
    ink.arc(120, 100, 30)
    ink.link(120, 30, 131, 23)
    ink.arc(131, 23, -4)
    ink.link(131, -4, 144, -4)
    ink.link(120, 100, 131, 103)
    ink.arc(131, 103, 132)
    ink.pen("gold", 1.6)
    for degrees in (124.6, 112.8, 101, 77.5, 65.6, 53, 42, 30, 6):
        ink.ray(120 if 29 < degrees < 101 else 131, 144, degrees)
    ink.text(0, -124.5, "N", 11, "gold", align="center", bold=True)
    ink.curved(113, 117.5, core.time, 15.5, "blue_pale", bold=True, spacing=0.6)
    ink.curved(149, 118, fonts.upper(core.date), 6.8, "accent_text", room=52, spacing=0.5)
    if core.weather:
        ink.curved(149, 68, fonts.upper(core.weather), 6.8, "accent_text", room=40, spacing=0.5)


def paint_body(ink, piece, tone, lit, wide=1.3):
    """El cuerpo de una pieza: transparente, su contorno con resplandor y, con el cursor encima, un velo azul."""
    p, polygon = ink.p, piece.outline
    if lit:
        ink.fill("gold", 34)
        p.drawPolygon(polygon)
    for width, alpha in ((6.0, 26), (3.4, 48)):
        ink.pen("gold", width, alpha * (1.8 if lit else 1.0))
        p.drawPolygon(polygon)
    ink.pen(tone, wide * (1.35 if lit else 1.0))
    p.drawPolygon(polygon)


def paint_ruler(ink, r0, r1, gauge):
    """Una regla de la pieza de diagnóstico: su caja, sus marcas y lo lleno, de abajo arriba."""
    low, high = 175.8, 154.0
    if gauge.percent > 0:
        ink.fill("warn" if gauge.warn else "gold", 170)
        ink.band(r0 + 1.4, r1 - 3.4, low, low + (high - low) * min(gauge.percent, 100) / 100)
    ink.pen("blue_pale", 1.0, 235)
    ink.p.drawPolygon(outline(("a", r1, low, high), ("a", r0, high, low)))
    for i in range(1, 40):
        long_mark = i % 5 == 0
        ink.pen("blue_pale", 0.9, 235 if long_mark else 170)
        ink.ray(r0, r0 + (4.2 if long_mark else 2.6), low + (high - low) * i / 40)


def paint_flow(ink, radius, wide, gauge, tone):
    """Una columna de la red: hecha de puntos, llena de arriba abajo."""
    start, end, count = 181.5, 204.0, 44
    full, step = round(count * max(gauge.percent, 0) / 100), (end - start) / count
    for i in range(count):
        ink.fill(tone if i < full else "blue_deep", 245 if i < full else 150)
        ink.band(radius, radius + wide, start + step * i, start + step * (i + 0.72))


def paint_diagnosis(ink, core, lit):
    p = ink.p
    paint_body(ink, piece_of("diagnosis"), "gold", lit)
    ink.curved(248, 163.2, "DIAGNÓSTICO", 11, "gold", bold=True, spacing=0.9, room=23)
    ink.pen("blue_pale", 1.0, 190)  # el marco de dentro y el del holograma, con los mismos lados hacia el centro
    p.drawPolygon(outline(("a", 85, 203.4, 149.6), spoke(206, 149.6), spoke(217, 151.8), ("a", 217, 152, 203.4)))
    p.drawPolyline(outline(spoke(160, 149.6), spoke(173.5, 154.6), ("a", 173.5, 154.6, 203.4)))
    focus = core.focus  # qué se está viendo, debajo del holograma
    ink.text(-164, 25, focus.title, 8.2, "ink", room=70, bold=True)
    for i, line in enumerate(focus.lines[:2]):
        ink.text(-162 + i * 3, 35 + i * 9, line, 6.8, "accent_text", room=74 - i * 19)
    for radius, gauge in ((197, core.cpu), (176.5, core.ram)):  # cada rótulo, encima de su regla
        paint_ruler(ink, radius, radius + 8.5, gauge)
        ink.curved(radius + 10.5, 175.4, gauge.label, 6.8, "blue_pale", align="left", mono=True)
        ink.curved(radius + 10.5, 158.2, gauge.value, 7.2, "warn" if gauge.warn else "ink", bold=True, room=10)
    ink.pen("blue_pale", 0.9, 150)
    ink.line(-240, 0, -175, 0)
    paint_flow(ink, 219.5, 3.0, core.down, "gold")
    paint_flow(ink, 194, 3.0, core.up, "blue_pale")
    ink.curved(228, 192.5, f"{core.down.label} {core.down.value}", 6.4, "ink", room=22)
    ink.curved(202, 192.5, f"{core.up.label} {core.up.value}", 6.4, "ink", room=22)
    cells, battery = 13, core.battery  # la batería: bloques, como la columna partida de la referencia
    full = round(cells * max(battery.percent, 0) / 100)
    for i in range(cells):
        on = i >= cells - full
        ink.fill(("warn" if battery.warn else "gold") if on else "blue_deep", 235 if on else 170)
        ink.band(180.5, 188.5, 182.4 + i * 1.55, 183.35 + i * 1.55)
    ink.text(-176, -2.6, f"BAT {battery.value}", 6.4, "warn" if battery.warn else "blue_pale", align="right", mono=True)


def paint_bar(ink, box, gauge, slope):
    """Una barra de la pieza del disco, con el corte inclinado de la derecha y el valor dentro."""
    x0, y0, x1, y1 = box
    inner = x1 - slope * (y1 - y0)
    form = QPolygonF([QPointF(x0, y0), QPointF(x1, y0), QPointF(inner, y1), QPointF(x0, y1)])
    if gauge.percent > 0:
        end = x0 + (x1 - x0) * min(gauge.percent, 100) / 100
        filled = QPolygonF([QPointF(x0, y0), QPointF(end, y0), QPointF(min(end, inner), y1), QPointF(x0, y1)])
        ink.fill("warn" if gauge.warn else "gold", 185)
        ink.p.drawPolygon(filled)
    ink.pen("blue_pale", 1.0, 220)
    ink.p.drawPolygon(form)
    ink.text(x0 + 3, y1 - 4.2, gauge.label, 5.6, "ink", room=24)
    ink.text(inner - 2.5, y1 - 3.6, gauge.value, 7.8, "ink", align="right", bold=True, room=20)


def paint_disk(ink, core, lit):
    p, disk = ink.p, core.disk
    tone = "warn" if disk.warn else "gold"
    share = min(max(disk.percent, 0), 100) / 100
    paint_body(ink, piece_of("disk"), "blue_pale", lit, 1.1)
    paint_bar(ink, (-99, 76, -41, 89.5), disk, 0.49)
    paint_bar(ink, (-99, 92.5, -49, 106), core.cloud, 0.49)
    p.save()  # el recuadro inclinado: lo que queda libre, con su regla
    p.translate(-157, 96)
    p.rotate(-27)
    ink.fill("blue_deep", 150)
    p.drawRect(QRectF(0, -1.4, 48, 8))
    ink.pen("blue_pale", 0.9, 220)
    p.drawRect(QRectF(0, -1.4, 48, 27))
    for i in range(1, 24):
        ink.line(i * 2, 25.6, i * 2, 25.6 - (4.6 if i % 6 == 0 else 2.6))
    if disk.percent >= 0:
        ink.pen(tone, 1.6)
        ink.line(48 * share, 25.6, 48 * share, 18.5)
    ink.text(24, 5.0, "LIBRE", 5.6, "blue_pale", align="center", room=44, mono=True)
    ink.text(24, 17, core.free or "—", 9, "ink", align="center", room=44, bold=True)
    p.restore()
    ink.pen("blue_mid", 1.0)  # la cinta de abajo, con la escala del disco
    p.drawPolygon(outline(("a", 194, 212, 240.6), ("a", 178.5, 240.6, 212)))
    for i in range(21):
        ink.pen("gold", 1.0, 235 if i % 5 == 0 else 150)
        ink.ray(194, 194 - (4.4 if i % 5 == 0 else 2.4), 212.8 + i * 1.35)
    ink.curved(203, 219.5, "DISCO", 9, "blue_pale", bold=True, inward=True, spacing=0.8)
    if disk.percent >= 0:
        spot = 212.8 + 27 * share
        ink.fill("warn" if disk.warn else "blue_pale")
        p.drawPolygon(QPolygonF([polar(189, spot), polar(180.5, spot - 1.5), polar(180.5, spot + 1.5)]))
    p.save()  # el dial del disco
    p.translate(-90, 131.5)
    ink.pen("blue_deep", 3.4)
    ink.arc(19, 0, 360)
    if disk.percent > 0:
        ink.pen(tone, 3.6)
        ink.arc(19, 90, 90 - 360 * share)
    ink.pen("blue_pale", 0.9, 180)
    for i in range(36):
        ink.ray(13, 15.4, i * 10)
    ink.pen("gold", 1.0, 200)
    ink.arc(10.5, 0, 360)
    ink.fill("gold", 90)
    p.drawEllipse(QPointF(0, 0), 7.5, 7.5)
    if disk.percent >= 0:
        ink.pen("blue_pale", 1.6)
        ink.ray(3, 15.4, 90 - 360 * share)
    p.restore()


def paint_devices(ink, core, lit):
    p = ink.p
    paint_body(ink, piece_of("devices"), "blue_pale", lit, 1.1)
    ink.pen("blue_mid", 2.2)
    ink.arc(112, -19.5, -40.5)
    ink.pen("blue_pale", 1.0, 200)
    ink.arc(115.5, -19, -40.8)
    ink.text(118, 38.4, "DISPOSITIVOS", 6.4, "blue_pale", angle=16, bold=True, room=60)
    p.save()  # entre el núcleo y la división: una pantalla y un móvil
    p.translate(88, 40)
    p.rotate(27)
    ink.pen("gold", 1.4)
    p.drawRect(QRectF(-9, -8, 20, 13))
    ink.line(-3, 9, 5, 9)
    ink.line(1, 5, 1, 9)
    ink.pen("blue_pale", 1.2)
    p.drawRect(QRectF(9, -3, 8, 13))
    p.restore()
    for chip, turn in zip(core.devices, (21.9, 29.4, 36.9)):
        tone = {"holo": "gold", "warn": "warn"}.get(chip.tone, "blue_mid")
        full = round(8 * max(chip.percent, 0) / 100)
        p.save()
        p.rotate(turn)
        for i in range(8):  # la barrita partida de cada uno
            ink.fill(tone if i < full else "blue_deep", 235 if i < full else 170)
            p.drawRect(QRectF(120 + i * 2.3, -5.4, 1.6, 6.2))
        ink.text(141, -0.6, chip.label, 5.8, "blue_pale", mono=True, room=45)
        ink.text(120, 7.9, chip.value, 7, "warn" if chip.tone == "warn" else "ink", bold=True, room=62)
        p.restore()


def paint_list(ink, core, zone, dpr):
    """La lista de apps: el corchete y una fila por app con su línea y su punto (con el cursor encima, su icono)."""
    p, apps = ink.p, core.apps
    names = [app.name for app in apps] or ["+ Añade apps"]
    bottom = LIST_TOP + LIST_STEP * (len(names) - 1) + 19.5
    ink.pen("gold", 1.6)
    p.drawPolyline(QPolygonF([QPointF(150, -79), QPointF(184.5, -79), QPointF(184.5, bottom), QPointF(160, bottom)]))
    for i, name in enumerate(names):
        y = LIST_TOP + LIST_STEP * i
        lit = zone == (f"app:{i}" if apps else "add")
        if lit:
            ink.fill("gold", 46)
            p.drawRect(QRectF(185.5, y - LIST_STEP + 1, LIST_DOT - 185.5, LIST_STEP - 1))
        ink.pen("gold" if lit else "blue_mid", 1.0)
        ink.line(LIST_X, y, LIST_DOT - 6, y)
        ink.text(189, y - 4, name, 8.4, "ink" if lit else "blue_pale", room=LIST_DOT - 200)
        if lit and apps:
            side = 12.0
            icon = app_icon(icon_source(apps[i].id), px=max(round(side * ink.unit), 8), dpr=dpr)
            p.drawPixmap(QRectF(LIST_DOT - side / 2, y - 10.5, side, side), icon, QRectF(icon.rect()))
            continue
        dot = QRadialGradient(QPointF(LIST_DOT - 1, y - 5.5), 6)
        dot.setColorAt(0.0, ink.color("blue_pale" if lit else "gold"))
        dot.setColorAt(0.55, ink.color("gold", 235))
        dot.setColorAt(1.0, ink.color("blue_mid", 0))
        p.setPen(Qt.NoPen)
        p.setBrush(dot)
        p.drawEllipse(QPointF(LIST_DOT, y - 4.5), 6, 6)


# ---------------------------------------------------------------- el rótulo

def paint_title(p, box, theme, art, now, dpr=1.0):
    """«KYORA ECOSYSTEM» en una línea y, debajo, su trazo: el de «Stark Industries» de la referencia, que corre bajo las
    letras, se pasa de largo hasta una punta y vuelve hacia arriba en diagonal."""
    nose = box.height() * 0.62  # lo que sobresale la punta
    letters = QRectF(box.x(), box.y(), box.width() - nose * 0.7, box.height() * 0.68)
    spot = art.rect(letters)
    spot.moveTopLeft(QPointF(box.right() - nose * 0.7 - spot.width(), box.y()))
    art.paint(p, spot, now, dpr)
    k = spot.height() / 24
    y, x0, x1 = spot.bottom() + 5 * k, spot.x() - 2 * k, box.right()
    tone = QColor(theme.gold)
    fade = QLinearGradient(x0, 0, x1, 0)
    for stop, alpha in ((0.0, 0), (0.12, 150), (1.0, 255)):
        fade.setColorAt(stop, hud.tint(tone, alpha))
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    p.setPen(Qt.NoPen)
    p.setBrush(fade)
    p.drawPolygon(QPolygonF([QPointF(x0, y - 0.7 * k), QPointF(x1 - 9 * k, y - 1.2 * k), QPointF(x1 - 17 * k, y - 11 * k),
                             QPointF(x1 - 14.4 * k, y - 11 * k), QPointF(x1, y + 1.4 * k), QPointF(x0, y + 0.7 * k)]))
    p.setBrush(hud.tint(tone, 70))
    p.drawRect(QRectF(x0 + (x1 - x0) * 0.58, y + 4 * k, (x1 - x0) * 0.24, 1.6 * k))
    p.restore()


# ---------------------------------------------------------------- todo junto

class Reactor:
    def __init__(self):
        self.mark = holoArt.Art(holoArt.MARK)
        self.slot = holoModels.Slot()  # el holograma que cambia con lo que se está viendo
        self._under = None  # (clave, pixmap): lo que nunca cambia
        self._over = None  # (clave, pixmap): lo de debajo más lo que dicen los datos

    @staticmethod
    def _canvas(plan, dpr, paint, start=None):
        """Un lienzo del tamaño del reactor (vacío, o una copia de `start`) pintado con `paint(p)` en unidades."""
        box = area(plan)
        if start is None:
            pix = QPixmap(max(round(box.width() * dpr), 1), max(round(box.height() * dpr), 1))
            pix.setDevicePixelRatio(dpr)
            pix.fill(Qt.transparent)
        else:
            pix = QPixmap(start)
        p = QPainter(pix)
        p.setRenderHints(QPainter.Antialiasing | QPainter.SmoothPixmapTransform)
        p.translate(plan.center - box.topLeft())
        p.scale(plan.unit, plan.unit)
        paint(p)
        p.end()
        return pix

    def layer(self, plan, theme, core, zone, dpr):
        """Todo lo quieto, con los datos de ahora."""
        size = (round(plan.unit, 4), dpr, theme)
        if self._under is None or self._under[0] != size:
            def under(p):
                ink = Ink(p, plan, theme)
                paint_arcs(ink)
                paint_ring(ink)

            self._under, self._over = (size, self._canvas(plan, dpr, under)), None
        key = (core, zone)
        if self._over is None or self._over[0] != key:
            def over(p):
                ink = Ink(p, plan, theme)
                paint_scale(ink, core)
                paint_diagnosis(ink, core, zone == "piece:diagnosis")
                paint_disk(ink, core, zone == "piece:disk")
                paint_devices(ink, core, zone == "piece:devices")
                paint_list(ink, core, zone, dpr)

            self._over = (key, self._canvas(plan, dpr, over, self._under[1]))
        return self._over[1]

    def paint(self, p, plan, theme, core, now, audio=(0.0, 0.0), zone="", dpr=1.0, opacity=1.0):
        """El reactor completo. `core`: un CoreView; `audio`: (salida, entrada) ya suavizados (0 a 1); `zone`: lo que hay bajo
        el cursor (ver deskCore.zone_at)."""
        if opacity <= 0.01:
            return
        out, mic = audio
        p.save()
        p.setOpacity(p.opacity() * opacity)
        p.drawPixmap(area(plan).topLeft(), self.layer(plan, theme, core, zone, dpr))
        p.save()
        p.setRenderHint(QPainter.Antialiasing)
        p.translate(plan.center)
        p.scale(plan.unit, plan.unit)
        ink = Ink(p, plan, theme)
        self._paint_live(ink, now, out, mic)
        if core.playing and out > 0.02:
            ink.curved(128, 281, f"SUENA · {core.playing}", 7.4, "blue_pale", room=54, inward=True, spacing=0.3)
        p.restore()
        self.mark.paint(p, to_screen(plan, MARK_BOX), now, dpr, boost=out * 0.5)
        self.slot.show(core.focus.kind, core.focus.photo, theme.hud_accent, now)
        self.slot.paint(p, to_screen(plan, MODEL_BOX), now, dpr, boost=0.35 if zone == "piece:diagnosis" else 0.0)
        p.restore()

    @staticmethod
    def _paint_live(ink, now, out, mic):
        for radius, start, span, speed, width, tone in SPINNERS:
            ink.pen(tone, width, 235)
            at = (start + speed * now) % 360
            ink.arc(radius, at, at + span)
        for i, degrees in enumerate(bar_angles()):  # el sonido: una barra y su punta clara, como en la referencia
            end = BARS_IN + BARS_LONG * bar_level(i, out, now)
            ink.pen("gold", 2.0, 130 + 100 * out)
            ink.ray(BARS_IN, end, degrees)
            ink.pen("blue_pale", 2.0, 235)
            ink.ray(end, end + 1.8, degrees)
        if mic > 0.02:  # el micrófono: los dientes del aro se encienden desde arriba hacia los dos lados
            ink.fill("blue_pale", 235)
            step = 360.0 / TEETH
            for i in range(round(TEETH / 2 * min(mic, 1.0))):
                for at in (90 + i * step, 90 - (i + 1) * step):
                    ink.band(TEETH_IN, TEETH_OUT, at + 0.7, at + step - 0.7)
