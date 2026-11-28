"""Las piezas HUD de Kyora (ver Docs/DISEÑO.md): el fondo de cuadrícula con puntitos, marcos y corchetes, medidores
(barras segmentadas, diales, reloj), retículas, interruptores y botones. Solo pintura con QPainter: nada guarda estado
ni conoce el núcleo. Todas reciben el tema y dejan el pintor como lo encontraron.
"""
import math
from functools import lru_cache

from PySide6.QtCore import QPointF, QRect, QRectF, Qt
from PySide6.QtGui import (
    QBrush,
    QColor,
    QFontMetrics,
    QLinearGradient,
    QPainter,
    QPainterPath,
    QPen,
    QPixmap,
    QTransform,
)

from kyora.ui import fonts

GAUGE_START = 225  # los diales abren por abajo: de las 7:30...
GAUGE_SPAN = 270  # ...en el sentido de las agujas hasta las 4:30


def css(color):
    """#aarrggbb (como lo entiende QColor) -> rgba() de las hojas de estilo de Qt."""
    c = QColor(color)
    return f"rgba({c.red()}, {c.green()}, {c.blue()}, {c.alpha()})"


def tint(color, alpha):
    """`color` con otra opacidad (0 a 255)."""
    c = QColor(color)
    c.setAlpha(alpha)
    return c


# ---------------------------------------------------------------- el fondo

@lru_cache(maxsize=8)
def _tile(base, line, dot, cell, step, dpr):
    """Un cuadro de la cuadrícula en píxeles físicos: la línea de arriba y la de la izquierda, y los puntitos de dentro.

    Las dos líneas no se pisan (en el cruce no queda un punto más claro) y ningún puntito cae sobre una línea."""
    side = max(round(cell * dpr), 1)
    thick = max(int(dpr), 1)
    tile = QPixmap(side, side)
    tile.fill(QColor(base))
    p = QPainter(tile)
    p.fillRect(0, 0, side, thick, QColor(line))
    p.fillRect(0, thick, thick, side - thick, QColor(line))
    count = max(cell // step, 1)
    for i in range(1, count):
        for j in range(1, count):
            p.fillRect(round(i * side / count), round(j * side / count), thick, thick, QColor(dot))
    p.end()
    return tile


def backdrop_tile(theme, dpr=1.0):
    return _tile(theme.frame, theme.grid_line, theme.grid_dot, theme.grid_cell, theme.grid_step, float(dpr))


def paint_backdrop(p, shape, theme, origin=None, opacity=1.0):
    """Rellena `shape` (QPainterPath o rectángulo) con el fondo de Kyora. `origin`: dónde empieza la cuadrícula en las
    coordenadas del pintor; con el de la ventana, la cuadrícula se queda quieta aunque la pieza se mueva o crezca."""
    dpr = p.device().devicePixelRatioF()
    brush = QBrush(backdrop_tile(theme, dpr))
    origin = QPointF() if origin is None else origin
    x, y = round(origin.x() * dpr) / dpr, round(origin.y() * dpr) / dpr
    brush.setTransform(QTransform().translate(x, y).scale(1 / dpr, 1 / dpr))
    p.save()
    p.setRenderHint(QPainter.SmoothPixmapTransform, False)  # los puntitos, nítidos
    p.setOpacity(p.opacity() * opacity)
    if isinstance(shape, QPainterPath):
        p.fillPath(shape, brush)
    else:
        p.fillRect(QRectF(shape), brush)
    p.restore()


def paint_grid(p, rect, theme, origin=None, line=None, dot=None):
    """Solo las líneas y los puntitos de la cuadrícula (sin el grafito), sobre lo que ya haya: el fondo de pantalla."""
    dpr = p.device().devicePixelRatioF()
    tile = _tile("#00000000", line or theme.grid_line, dot or theme.grid_dot, theme.grid_cell, theme.grid_step,
                 float(dpr))
    brush = QBrush(tile)
    origin = QPointF() if origin is None else origin
    brush.setTransform(QTransform().translate(round(origin.x() * dpr) / dpr, round(origin.y() * dpr) / dpr)
                       .scale(1 / dpr, 1 / dpr))
    p.save()
    p.setRenderHint(QPainter.SmoothPixmapTransform, False)
    p.fillRect(QRectF(rect), brush)
    p.restore()


def grid_origin(width, theme):
    """Dónde empieza la cuadrícula de una pantalla de ancho `width`: una línea cae justo en el centro."""
    return QPointF((int(width) // 2) % theme.grid_cell, 0)


def snap(value, step):
    return round(value / step) * step


def snap_up(value, step):
    return math.ceil(value / step) * step


def popup_rect(screen, width, height, theme):
    """Dónde va una ventana emergente en `screen` (QRect): centrada, con sus lados sobre la cuadrícula. El tamaño se
    redondea hacia arriba al paso de la cuadrícula (el ancho, al doble, para que al centrarla los dos lados caigan
    en él)."""
    step = theme.grid_step
    w, h = snap_up(width, 2 * step), snap_up(height, step)
    x = screen.width() // 2 - w // 2
    y = max(snap((screen.height() - h) / 2, step), 0)
    return QRect(screen.x() + x, screen.y() + y, w, h)


def paint_card(p, rect, theme, title, subtitle="", origin=None, closer=True):
    """El cuerpo de una ventana emergente: grafito casi opaco con la cuadrícula de la pantalla (`origin`), borde claro
    de 1 px y arriba el título con su subtítulo. `closer`: deja a la derecha el sitio de la ✕."""
    rect = QRectF(rect)
    paint_backdrop(p, rect, theme, origin, theme.card_alpha)
    p.fillRect(rect, QColor(theme.card_veil))
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    p.setBrush(Qt.NoBrush)
    p.setPen(QPen(QColor(theme.card_edge), 1))
    p.drawRect(rect.adjusted(0.5, 0.5, -0.5, -0.5))
    p.restore()
    room = rect.width() - 32 - (36 if closer else 0)
    p.save()
    for text, font, color, top in ((title, fonts.label(theme, bold=True), theme.ink, 10),
                                   (subtitle, fonts.label(theme), theme.dim, 29)):
        if not text:
            continue
        p.setFont(font)
        p.setPen(QColor(color))
        shown = QFontMetrics(font).elidedText(fonts.upper(text), Qt.ElideRight, int(room))
        p.drawText(QRectF(rect.left() + 16, rect.top() + top, room, 18), Qt.AlignVCenter | Qt.AlignLeft, shown)
    p.restore()


def paint_fade(p, rect, theme, origin=None, edge="top", strength=1.0):
    """El contenido que se pierde en el fondo por un borde (`edge`: "top" o "bottom") al desplazar una lista."""
    rect = QRectF(rect)
    if strength <= 0.01 or rect.isEmpty():
        return
    dpr = p.device().devicePixelRatioF()
    layer = QPixmap(max(math.ceil(rect.width() * dpr), 1), max(math.ceil(rect.height() * dpr), 1))
    layer.setDevicePixelRatio(dpr)
    layer.fill(Qt.transparent)
    q = QPainter(layer)
    paint_backdrop(q, QRectF(0, 0, rect.width(), rect.height()), theme, (origin or QPointF()) - rect.topLeft())
    mask = QLinearGradient(0, 0, 0, rect.height())
    solid, clear = QColor(0, 0, 0, round(255 * min(strength, 1.0))), QColor(0, 0, 0, 0)
    mask.setColorAt(0, solid if edge == "top" else clear)
    mask.setColorAt(1, clear if edge == "top" else solid)
    q.setCompositionMode(QPainter.CompositionMode_DestinationIn)
    q.fillRect(QRectF(0, 0, rect.width(), rect.height()), mask)
    q.end()
    p.drawPixmap(rect.topLeft(), layer)


# ---------------------------------------------------------------- marcos

def paint_brackets(p, rect, color, theme, corners=("tl", "br"), length=None, inset=None):
    """Las escuadras de las esquinas `corners` ("tl", "tr", "bl", "br")."""
    rect = QRectF(rect)
    inset = theme.bracket_inset if inset is None else inset
    box = rect.adjusted(inset, inset, -inset, -inset)
    arm = min(theme.bracket_len if length is None else length, box.width() / 2, box.height() / 2)
    w = theme.bracket_w
    if arm <= 0:
        return
    color = QColor(color)
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    for corner in corners:
        left, top = corner[1] == "l", corner[0] == "t"
        x = box.left() if left else box.right()
        y = box.top() if top else box.bottom()
        p.fillRect(QRectF(x if left else x - arm, y if top else y - w, arm, w), color)
        p.fillRect(QRectF(x if left else x - w, y if top else y - arm, w, arm), color)
    p.restore()


def paint_frame(p, rect, theme, active=False, hover=False, fill=None, corners=()):
    """Un rectángulo con borde de 1 px. `fill`: color de relleno. `active`: relleno y borde del acento. `corners`:
    esquinas con corchete (pegados al borde)."""
    box = QRectF(rect).adjusted(0.5, 0.5, -0.5, -0.5)
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    if fill is not None:
        p.fillRect(box, QColor(fill))
    if active:
        p.fillRect(box, QColor(theme.gold_soft))
    p.setBrush(Qt.NoBrush)
    p.setPen(QPen(QColor(theme.gold_line if active else (theme.edge_strong if hover else theme.line)), 1))
    p.drawRect(box)
    p.restore()
    if corners:
        paint_brackets(p, rect, theme.gold, theme, corners, inset=0)


def paint_hatch(p, rect, color, gap=6, width=1):
    """Rayado diagonal dentro de `rect` (la sección abierta, el destino de un arrastre)."""
    rect = QRectF(rect)
    p.save()
    p.setClipRect(rect, Qt.IntersectClip)
    p.setRenderHint(QPainter.Antialiasing)
    p.setPen(QPen(QColor(color), width))
    x = rect.left() - rect.height()
    while x < rect.right():
        p.drawLine(QPointF(x, rect.bottom()), QPointF(x + rect.height(), rect.top()))
        x += gap
    p.restore()


def paint_row(p, rect, theme, selected=False, hover=False):
    """El fondo de una fila de lista: la elegida, más clara y con una barra de acento a la izquierda."""
    if not (selected or hover):
        return
    rect = QRectF(rect)
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    p.fillRect(rect, QColor(theme.plate_pick if selected else theme.hover))
    if selected:
        p.fillRect(QRectF(rect.left(), rect.top(), 3, rect.height()), QColor(theme.gold))
    p.restore()


# ---------------------------------------------------------------- textos

def paint_section(p, rect, title, theme, count=None):
    """El rótulo de una sección: "> TÍTULO" y debajo una línea de 1 px; `count`, a la derecha."""
    rect = QRectF(rect)
    p.save()
    p.setFont(fonts.label(theme, bold=True))
    p.setPen(QColor(theme.accent_text))
    text = QFontMetrics(p.font()).elidedText(f"> {fonts.upper(title)}", Qt.ElideRight, int(rect.width() - 40))
    p.drawText(rect, Qt.AlignLeft | Qt.AlignVCenter, text)
    if count is not None:
        p.setFont(fonts.label(theme))
        p.setPen(QColor(theme.dim))
        p.drawText(rect, Qt.AlignRight | Qt.AlignVCenter, str(count))
    p.fillRect(QRectF(rect.left(), rect.bottom() - 1, rect.width(), 1), QColor(theme.line))
    p.restore()


def paint_stat(p, rect, label, value, theme, warn=False, align=Qt.AlignLeft):
    """Un dato: el rótulo atenuado arriba y el valor debajo."""
    rect = QRectF(rect)
    half = rect.height() / 2
    p.save()
    p.setFont(fonts.label(theme))
    p.setPen(QColor(theme.dim))
    p.drawText(QRectF(rect.left(), rect.top(), rect.width(), half), align | Qt.AlignVCenter, fonts.upper(label))
    p.setFont(fonts.text(theme, bold=True))
    p.setPen(QColor(theme.warn if warn else theme.ink))
    value = QFontMetrics(p.font()).elidedText(str(value), Qt.ElideRight, int(rect.width()))
    p.drawText(QRectF(rect.left(), rect.top() + half, rect.width(), half), align | Qt.AlignVCenter, value)
    p.restore()


# ---------------------------------------------------------------- medidores

def lit_segments(value, segments):
    """Cuántos tramos se encienden para `value` (0 a 100): ninguno sin dato, al menos uno si hay algo."""
    if value is None or value <= 0:
        return 0
    return max(1, min(segments, int(value * segments / 100 + 0.5)))


def paint_segments(p, rect, value, theme, segments=10, warn=False):
    """Barra segmentada de 0 a 100. Devuelve los tramos encendidos."""
    rect = QRectF(rect)
    lit = lit_segments(value, segments)
    gap = theme.seg_gap
    width = (rect.width() - gap * (segments - 1)) / segments
    on = QColor(theme.warn if warn else theme.gold)
    off = tint(on, 40)
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    for i in range(segments):
        p.fillRect(QRectF(rect.left() + i * (width + gap), rect.top(), width, rect.height()), on if i < lit else off)
    p.restore()
    return lit


def _around(center, radius, degrees):
    """El punto a `radius` del centro en el ángulo `degrees` (0 = las 12, en el sentido de las agujas)."""
    a = math.radians(degrees)
    return QPointF(center.x() + radius * math.sin(a), center.y() - radius * math.cos(a))


def paint_gauge(p, center, radius, value, theme, ticks=36, warn=False, text=None):
    """Un dial con marcas alrededor y un arco hasta `value` (0 a 100; None: apagado). `text`: lo que va en el centro."""
    center = QPointF(center)
    share = 0.0 if value is None else min(max(value, 0), 100) / 100
    on = QColor(theme.warn if warn else theme.gold)
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    p.setBrush(Qt.NoBrush)
    for i in range(ticks + 1):
        degrees = GAUGE_START + GAUGE_SPAN * i / ticks
        reached = value is not None and share > 0 and i / ticks <= share
        p.setPen(QPen(on if reached else QColor(theme.edge_strong), 1))
        p.drawLine(_around(center, radius - 4, degrees), _around(center, radius, degrees))
    ring = radius - 8
    box = QRectF(center.x() - ring, center.y() - ring, 2 * ring, 2 * ring)
    start = (90 - GAUGE_START) * 16  # Qt mide desde las 3 y en contra de las agujas
    p.setPen(QPen(QColor(theme.line), 3, Qt.SolidLine, Qt.FlatCap))
    p.drawArc(box, start, -GAUGE_SPAN * 16)
    if share > 0:
        p.setPen(QPen(on, 3, Qt.SolidLine, Qt.FlatCap))
        p.drawArc(box, start, round(-GAUGE_SPAN * 16 * share))
    if text is not None:
        p.setFont(fonts.display(theme, max(radius * 0.46, 12)))
        p.setPen(QColor(theme.warn if warn else theme.ink))
        p.drawText(box, Qt.AlignCenter, text)
    p.restore()


def paint_clock_dial(p, center, radius, when, theme, seconds=False):
    """Un reloj de esfera con la hora de `when`: marcas de minutos, agujas y, con `seconds`, el segundero."""
    center = QPointF(center)
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    p.setBrush(Qt.NoBrush)
    p.setPen(QPen(QColor(theme.line), 1))
    p.drawEllipse(center, radius, radius)
    for i in range(60):
        long = i % 5 == 0
        p.setPen(QPen(QColor(theme.ink if i % 15 == 0 else (theme.dim if long else theme.edge_strong)), 1))
        p.drawLine(_around(center, radius - (8 if long else 5), i * 6), _around(center, radius - 2, i * 6))
    hours = (when.hour % 12 + when.minute / 60) * 30
    minutes = (when.minute + when.second / 60) * 6
    for degrees, reach, width, color in ((hours, 0.48, 2.6, theme.ink), (minutes, 0.7, 1.6, theme.ink)):
        p.setPen(QPen(QColor(color), width, Qt.SolidLine, Qt.FlatCap))
        p.drawLine(center, _around(center, radius * reach, degrees))
    if seconds:
        p.setPen(QPen(QColor(theme.gold), 1))
        p.drawLine(_around(center, radius * 0.16, when.second * 6 + 180), _around(center, radius * 0.78, when.second * 6))
    p.setPen(QPen(QColor(theme.gold), 2))  # un arco de acento hasta el minuto actual
    ring = radius + 4
    p.drawArc(QRectF(center.x() - ring, center.y() - ring, 2 * ring, 2 * ring), 90 * 16, round(-minutes * 16))
    p.setPen(Qt.NoPen)
    p.setBrush(QColor(theme.gold))
    p.drawEllipse(center, 2.4, 2.4)
    p.restore()


def paint_reticle(p, center, radius, theme, color=None, cross=True):
    """Una mira: un aro fino, tres arcos gruesos y, con `cross`, las cuatro marcas en cruz."""
    center = QPointF(center)
    color = QColor(theme.gold if color is None else color)
    box = QRectF(center.x() - radius, center.y() - radius, 2 * radius, 2 * radius)
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    p.setBrush(Qt.NoBrush)
    p.setPen(QPen(tint(color, 90), 1))
    p.drawEllipse(box)
    p.setPen(QPen(color, 2, Qt.SolidLine, Qt.FlatCap))
    for start in (30, 150, 270):
        p.drawArc(box.adjusted(-4, -4, 4, 4), start * 16, 44 * 16)
    if cross:
        p.setPen(QPen(color, 1))
        for degrees in (0, 90, 180, 270):
            p.drawLine(_around(center, radius * 0.78, degrees), _around(center, radius * 1.22, degrees))
    p.restore()


def paint_signal(p, rect, percent, theme, bars=4):
    """Barras de señal (wifi): crecen de izquierda a derecha; encendidas según `percent`."""
    rect = QRectF(rect)
    lit = 0 if not percent else max(1, min(bars, math.ceil(percent * bars / 100)))
    width = (rect.width() - 2 * (bars - 1)) / bars
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    for i in range(bars):
        h = rect.height() * (i + 1) / bars
        p.fillRect(QRectF(rect.left() + i * (width + 2), rect.bottom() - h, width, h),
                   QColor(theme.gold if i < lit else theme.line))
    p.restore()
    return lit


# ---------------------------------------------------------------- controles

def paint_switch(p, rect, on, theme, hover=False):
    """Interruptor cuadrado: el bloque va a la derecha y en el acento si está encendido."""
    rect = QRectF(rect)
    paint_frame(p, rect, theme, active=on, hover=hover, fill=theme.field)
    side = rect.height() - 8
    x = rect.right() - side - 4 if on else rect.left() + 4
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    p.fillRect(QRectF(x, rect.top() + 4, side, side), QColor(theme.gold if on else theme.dim))
    p.restore()


def paint_check(p, rect, on, theme, hover=False):
    """Casilla cuadrada: marcada, un cuadro de acento con la palomita oscura."""
    rect = QRectF(rect)
    paint_frame(p, rect, theme, hover=hover, fill=theme.gold if on else theme.field)
    if not on:
        return
    x, y, w, h = rect.x(), rect.y(), rect.width(), rect.height()
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    p.setPen(QPen(QColor(theme.on_accent), 2, Qt.SolidLine, Qt.FlatCap, Qt.MiterJoin))
    p.drawPolyline([QPointF(x + w * 0.24, y + h * 0.52), QPointF(x + w * 0.43, y + h * 0.7),
                    QPointF(x + w * 0.76, y + h * 0.32)])
    p.restore()


def paint_button(p, rect, text, theme, state="idle"):
    """Botón cuadrado con el rótulo en mayúsculas. `state`: "idle", "hover", "active", "danger" o "disabled"."""
    rect = QRectF(rect)
    p.save()
    if state == "danger":
        p.fillRect(rect, tint(theme.warn, 40))
        p.setBrush(Qt.NoBrush)
        p.setPen(QPen(QColor(theme.warn), 1))
        p.drawRect(rect.adjusted(0.5, 0.5, -0.5, -0.5))
    else:
        paint_frame(p, rect, theme, active=state == "active", hover=state == "hover", fill=theme.field)
    color = {"active": theme.accent_text, "danger": theme.warn, "disabled": theme.dim}.get(state, theme.ink)
    p.setFont(fonts.label(theme, bold=state == "active"))
    p.setPen(QColor(color))
    words = QFontMetrics(p.font()).elidedText(fonts.upper(text), Qt.ElideRight, int(rect.width() - 8))
    p.drawText(rect, Qt.AlignCenter, words)
    p.restore()


def qss_controls(theme):
    """La hoja de estilo de los controles de Qt (botones, campos y barras de desplazamiento): planos y cuadrados."""
    t = theme
    return (
        f"QPushButton {{ color: {t.ink}; background: {css(t.field)}; border: 1px solid {css(t.line)};"
        f" border-radius: 0px; padding: 6px 12px; font: {fonts.qss(t, 'label')}; }}"
        f"QPushButton:hover {{ border-color: {css(t.edge_strong)}; }}"
        f"QPushButton:focus, QPushButton:checked {{ color: {t.accent_text}; border-color: {css(t.gold_line)}; }}"
        f"QPushButton:pressed {{ background: {css(t.gold_soft)}; }}"
        f"QPushButton:disabled {{ color: {t.dim}; }}"
        f"QLineEdit {{ color: {t.ink}; background: {css(t.field)}; border: 1px solid {css(t.line)};"
        f" border-radius: 0px; padding: 6px 10px; font: {fonts.qss(t)};"
        f" selection-background-color: {css(t.gold_soft)}; }}"
        f"QLineEdit:focus {{ border-color: {css(t.gold_line)}; }}"
        f"QScrollBar:vertical {{ width: 8px; background: transparent; margin: 0; }}"
        f"QScrollBar:horizontal {{ height: 8px; background: transparent; margin: 0; }}"
        f"QScrollBar::handle {{ background: {css(t.edge_strong)}; border-radius: 0px; min-height: 30px; min-width: 30px; }}"
        f"QScrollBar::handle:hover {{ background: {css(t.gold_line)}; }}"
        f"QScrollBar::add-line, QScrollBar::sub-line {{ width: 0; height: 0; }}"
        f"QScrollBar::add-page, QScrollBar::sub-page {{ background: transparent; }}"
    )
