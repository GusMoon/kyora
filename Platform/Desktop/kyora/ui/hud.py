"""Las piezas HUD de Kyora (ver Docs/DISEÑO.md, «Estilo JARVIS»): el marco de los componentes (pestaña en ángulo,
doble contorno, líneas de barrido y la línea que barre al aparecer), marcos y corchetes, rótulos con su triangulito,
medidores (barras por segmentos inclinados, diales de reactor, reloj), retículas, interruptores y botones en ángulo.
Solo pintura con QPainter: nada guarda estado ni conoce el núcleo. Todas reciben el tema y dejan el pintor como lo
encontraron.
"""
import math

from PySide6.QtCore import QPointF, QRect, QRectF, Qt
from PySide6.QtGui import (
    QColor,
    QFontMetrics,
    QLinearGradient,
    QPainter,
    QPainterPath,
    QPen,
    QPolygonF,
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


# ---------------------------------------------------------------- el fondo y la colocación

def paint_backdrop(p, shape, theme, opacity=1.0):
    """Rellena `shape` (QPainterPath o rectángulo) con el grafito liso de Kyora."""
    p.save()
    p.setOpacity(p.opacity() * opacity)
    color = QColor(theme.frame)
    if isinstance(shape, QPainterPath):
        p.fillPath(shape, color)
    else:
        p.fillRect(QRectF(shape), color)
    p.restore()


def free_zone(screen, theme):
    """(arriba, abajo) de la franja libre del escritorio, en coordenadas de `screen`: bajo la hora (arriba al centro)
    y hasta el borde de abajo. Lo emergente va ahí si cabe."""
    top = theme.desk_top_room
    bottom = screen.height() - theme.band_height - theme.desk_gap
    if bottom - top < screen.height() // 3:  # pantalla muy baja: toda la pantalla
        return 0, screen.height()
    return top, bottom


def popup_rect(screen, width, height, theme):
    """Dónde va una ventana emergente en `screen` (QRect): centrada a lo ancho y con su tamaño. Si cabe entre la hora y
    la banda de abajo, va centrada en esa franja (no tapa ninguna de las dos); si no, centrada en la pantalla, encima de
    lo que haya. Nunca se sale de la pantalla ni mueve nada."""
    w = min(int(width), screen.width())
    h = min(int(height), screen.height())
    top, bottom = free_zone(screen, theme)
    y = top + (bottom - top - h) // 2 if h <= bottom - top else (screen.height() - h) // 2
    return QRect(screen.x() + (screen.width() - w) // 2, screen.y() + max(y, 0), w, h)


# ---------------------------------------------------------------- los componentes (estilo micrográfico)

def outline_points(rect, cut=0):
    """Los vértices del contorno de un componente: un rectángulo con las esquinas de arriba a la derecha y de abajo a la
    izquierda cortadas en diagonal (`cut` px; 0, recto)."""
    r = QRectF(rect).adjusted(0.5, 0.5, -0.5, -0.5)
    cut = max(min(cut, r.width() / 3, r.height() / 3), 0)
    if cut <= 0:
        return [r.topLeft(), r.topRight(), r.bottomRight(), r.bottomLeft()]
    return [r.topLeft(), QPointF(r.right() - cut, r.top()), QPointF(r.right(), r.top() + cut), r.bottomRight(),
            QPointF(r.left() + cut, r.bottom()), QPointF(r.left(), r.bottom() - cut)]


def panel_path(rect, cut):
    """La forma de un componente (ver `outline_points`), para rellenarla o recortar con ella."""
    path = QPainterPath()
    path.addPolygon(QPolygonF(outline_points(rect, cut)))
    path.closeSubpath()
    return path


def button_path(rect, cut):
    """La forma de un botón JARVIS: las esquinas de arriba a la izquierda y de abajo a la derecha cortadas."""
    r = QRectF(rect).adjusted(0.5, 0.5, -0.5, -0.5)
    cut = max(min(cut, r.width() / 3, r.height() / 2), 0)
    path = QPainterPath()
    path.addPolygon(QPolygonF([QPointF(r.left() + cut, r.top()), r.topRight(), QPointF(r.right(), r.bottom() - cut),
                               QPointF(r.right() - cut, r.bottom()), r.bottomLeft(),
                               QPointF(r.left(), r.top() + cut)]))
    path.closeSubpath()
    return path


def paint_traced_outline(p, rect, color, drawn=1.0, cut=0):
    """El contorno de 1 px trazado desde sus vértices: con `drawn` < 1 cada lado está dibujado solo desde sus dos
    extremos hacia el centro (así se «vectoriza» al aparecer)."""
    if drawn <= 0.01:
        return
    points = outline_points(rect, cut)
    p.save()
    p.setRenderHint(QPainter.Antialiasing, cut > 0)
    p.setPen(QPen(QColor(color), 1))
    p.setBrush(Qt.NoBrush)
    if drawn >= 1.0:
        p.drawPolygon(QPolygonF(points))
    else:
        half = drawn / 2
        for a, b in zip(points, points[1:] + points[:1]):
            p.drawLine(a, a + (b - a) * half)
            p.drawLine(b, b + (a - b) * half)
    p.restore()


def paint_traced_rect(p, rect, color, drawn=1.0):
    """El contorno recto de 1 px de `rect`, trazado desde las cuatro esquinas (ver `paint_traced_outline`)."""
    paint_traced_outline(p, rect, color, drawn, 0)


def paint_corners(p, rect, theme, color=None, drawn=1.0, corners=("tl", "tr", "bl", "br")):
    """Las escuadras en L de las esquinas de un componente: aparecen primero."""
    arm = theme.corner_len * min(1.0, 0.35 + drawn)
    paint_brackets(p, rect, color or theme.corner_color, theme, corners, length=arm, inset=0)


def tab_polygon(rect, nick=4.0):
    """La pestaña en ángulo del estilo JARVIS: la esquina de arriba a la izquierda mordida y el lado derecho inclinado
    hacia fuera (lo que sobresale a la derecha mide `rect.height() * 0.6`)."""
    r = QRectF(rect)
    slant = r.height() * 0.6
    return QPolygonF([QPointF(r.left(), r.bottom()), QPointF(r.left(), r.top() + nick),
                      QPointF(r.left() + nick, r.top()), QPointF(r.right(), r.top()),
                      QPointF(r.right() + slant, r.bottom())])


def paint_tag(p, rect, text, theme, fill=None, ink=None):
    """Una etiqueta invertida (letra oscura sobre una pestaña clara en ángulo), que empieza en `rect.topLeft()` con el
    alto de `rect`; devuelve su ancho (con lo que sobresale el lado inclinado)."""
    font = fonts.label(theme, bold=True)
    width = QFontMetrics(font).horizontalAdvance(text) + 12
    box = QRectF(rect.left(), rect.top(), width, rect.height())
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    p.setPen(Qt.NoPen)
    p.setBrush(QColor(fill or theme.ink))
    p.drawPolygon(tab_polygon(box, 3))
    p.setFont(font)
    p.setPen(QColor(ink or theme.frame))
    p.drawText(box, Qt.AlignCenter, text)
    p.restore()
    return width + rect.height() * 0.6


def paint_tab(p, rect, text, theme, lit=True):
    """Una pestaña de título JARVIS hueca: contorno del acento, un velo suyo dentro y el texto claro en mayúsculas.
    Devuelve su ancho (con el lado inclinado)."""
    font = fonts.label(theme, bold=True)
    width = QFontMetrics(font).horizontalAdvance(fonts.upper(text)) + 18
    box = QRectF(rect.left(), rect.top(), width, rect.height())
    shape = tab_polygon(box)
    accent = QColor(theme.gold)
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    p.setBrush(tint(accent, 46 if lit else 22))
    p.setPen(QPen(tint(accent, 235 if lit else 120), 1))
    p.drawPolygon(shape)
    p.setFont(font)
    p.setPen(QColor(theme.ink if lit else theme.dim))
    p.drawText(box.adjusted(2, 0, 0, 0), Qt.AlignCenter, fonts.upper(text))
    p.restore()
    return width + rect.height() * 0.6


def paint_scanlines(p, shape, theme, step=3):
    """Las líneas de barrido del holograma, muy tenues, dentro de `shape` (QPainterPath)."""
    alpha = getattr(theme, "jv_scan", 0)
    if alpha <= 0:
        return
    box = shape.boundingRect()
    p.save()
    p.setClipPath(shape, Qt.IntersectClip)
    p.setRenderHint(QPainter.Antialiasing, False)
    p.setPen(QPen(tint(theme.gold, alpha), 1))
    y = box.top() + 1
    while y < box.bottom():
        p.drawLine(QPointF(box.left(), y), QPointF(box.right(), y))
        y += step
    p.restore()


def paint_sweep(p, rect, theme, drawn):
    """La línea de barrido de una transición: baja (al aparecer) o sube (al irse) por `rect` según `drawn`, con su
    estela suave por encima. Nada con `drawn` en 0 o 1."""
    if not 0.0 < drawn < 1.0:
        return
    rect = QRectF(rect)
    y = rect.top() + rect.height() * drawn
    accent = QColor(theme.gold)
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    trail = QLinearGradient(0, y - 26, 0, y)
    trail.setColorAt(0.0, tint(accent, 0))
    trail.setColorAt(1.0, tint(accent, 60))
    p.fillRect(QRectF(rect.left(), max(y - 26, rect.top()), rect.width(), min(26, y - rect.top())), trail)
    p.fillRect(QRectF(rect.left(), y - 1, rect.width(), 2), tint(accent, 235))
    p.restore()


LEAD = 12  # lo que ocupa el triangulito que va delante de un rótulo (ver `paint_lead`)


def paint_lead(p, rect, text, color, marker=None, elide=Qt.ElideRight):
    """Un rótulo con un triangulito delante (la letra de los rótulos no trae «▸»): el triángulo en `marker` (o en el
    color del texto) y el texto, con la letra que ya tenga el pintor, recortado para que quepa. Devuelve el ancho."""
    rect = QRectF(rect)
    metrics = QFontMetrics(p.font())
    side = max(min(metrics.ascent() * 0.55, 7.0), 4.0)
    cy = rect.center().y()
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    p.setPen(Qt.NoPen)
    p.setBrush(QColor(marker or color))
    p.drawPolygon(QPolygonF([QPointF(rect.left(), cy - side / 2), QPointF(rect.left() + side * 0.8, cy),
                             QPointF(rect.left(), cy + side / 2)]))
    p.restore()
    shown = metrics.elidedText(text, elide, int(max(rect.width() - LEAD, 10)))
    p.setPen(QColor(color))
    p.drawText(rect.adjusted(LEAD, 0, 0, 0), Qt.AlignLeft | Qt.AlignVCenter, shown)
    return LEAD + metrics.horizontalAdvance(shown)


def paint_caption(p, rect, title, code, theme, lit=False):
    """El rótulo de un modelo del escritorio: una pestaña con su nombre, el código a la derecha y una línea con
    cuadritos debajo. `lit`: bajo el ratón, encendido."""
    rect = QRectF(rect)
    accent = QColor(theme.gold)
    tab = paint_tab(p, QRectF(rect.left(), rect.top(), 0, 18), title, theme, lit=lit)
    p.save()
    font = fonts.label(theme)
    p.setFont(font)
    p.setPen(QColor(theme.accent_text if lit else theme.dim))
    if tab + 10 + QFontMetrics(font).horizontalAdvance(code) <= rect.width():  # el código, solo si cabe
        p.drawText(QRectF(rect.left() + tab + 6, rect.top(), rect.width() - tab - 6, 18),
                   Qt.AlignRight | Qt.AlignVCenter, code)
    p.setRenderHint(QPainter.Antialiasing, False)
    y = rect.top() + 23
    p.fillRect(QRectF(rect.left(), y, rect.width(), 1), tint(accent, 150 if lit else 70))
    for i in range(4):
        p.fillRect(QRectF(rect.right() - 6 - i * 9, y + 3, 6, 3), tint(accent, (220 if lit else 110) - i * 30))
    p.restore()


def paint_ticks(p, left, right, y, theme, step=6, color=None, every=5):
    """Una regla de marcas cortas de `right` hacia `left` (cada `every`, una más larga), colgando hacia arriba desde
    `y`."""
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    pen = QColor(color or theme.card_edge)
    i, x = 0, right
    while x >= left:
        tall = 6 if i % every == 0 else 3
        p.fillRect(QRectF(round(x), y - tall, 1, tall), pen)
        x -= step
        i += 1
    p.restore()


def paint_segment_strip(p, x, y, theme, count=5, lit=1, side=4, gap=3):
    """Una tira de cuadritos (los `lit` primeros, del acento); devuelve su ancho."""
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    for i in range(count):
        p.fillRect(QRectF(x + i * (side + gap), y, side, side), QColor(theme.gold if i < lit else theme.card_edge))
    p.restore()
    return count * (side + gap) - gap


def paint_panel(p, rect, theme, title, subtitle="", code="", closer=True, drawn=1.0):
    """El cuerpo de un componente con el estilo JARVIS (ver Docs/DISEÑO.md): marino casi opaco con líneas de barrido
    tenues, doble contorno fino con las esquinas de arriba a la derecha y de abajo a la izquierda cortadas, escuadras en
    L en las otras dos, el título en una pestaña en ángulo seguida de una línea con cuadritos, el subtítulo debajo, el
    código del componente (`code`, «SRCH-01») entre corchetes arriba a la derecha, una línea bajo la cabecera con una
    muesca del acento y una regla de marcas abajo. `closer`: deja a la derecha el sitio de la ✕. `drawn` (0 a 1):
    cuánto está trazado al aparecer o al irse; mientras tanto una línea de barrido recorre el panel."""
    rect = QRectF(rect)
    t = theme
    cut = t.chamfer
    shape = panel_path(rect, cut)
    accent = QColor(t.gold)
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    paint_backdrop(p, shape, t, t.card_alpha)
    p.fillPath(shape, QColor(t.card_veil))
    p.restore()
    paint_scanlines(p, shape, t)
    paint_traced_outline(p, rect, t.card_edge, drawn, cut)
    if drawn > 0.5:  # el segundo contorno, por dentro y más tenue, llega después
        inner = QColor(t.card_edge)
        inner.setAlpha(round(inner.alpha() * 0.4))
        paint_traced_outline(p, rect.adjusted(3, 3, -3, -3), inner, (drawn - 0.5) * 2, max(cut - 1, 0))
    paint_corners(p, rect, t, drawn=drawn, corners=("tl", "br"))
    head = rect.top() + t.card_head - 0.5
    reach = min(drawn, 1.0)
    if reach > 0.01:  # la línea de la cabecera se traza de izquierda a derecha, con una muesca al principio
        p.save()
        p.setRenderHint(QPainter.Antialiasing, False)
        p.setPen(QPen(QColor(t.card_edge), 1))
        p.drawLine(QPointF(rect.left(), head), QPointF(rect.left() + rect.width() * reach, head))
        p.fillRect(QRectF(rect.left() + 16, head - 1, 40 * reach, 3), accent)
        for i in range(3):
            p.fillRect(QRectF(rect.left() + 62 + i * 8, head - 1, 5 * reach, 3), tint(accent, 170 - i * 50))
        p.restore()
        paint_ticks(p, rect.right() - 16 - 60 * reach, rect.right() - 16, rect.bottom() - 4, t)
    room = rect.width() - 32 - (40 if closer else cut)
    left = rect.left() + 16
    p.save()
    label = fonts.label(t)
    if code:
        p.setFont(label)
        shown = f"[ {code} ]"
        width = QFontMetrics(label).horizontalAdvance(shown)
        right = rect.left() + 16 + room
        p.setPen(QColor(t.dim))
        p.drawText(QRectF(right - width - 4, rect.top() + 10, width + 4, 19), Qt.AlignVCenter | Qt.AlignRight, shown)
        room -= width + 16
    if title:
        tab = paint_tab(p, QRectF(left, rect.top() + 9, 0, 21), elide_label(title, t, room - 60), t)
        x = left + tab + 10
        if x + 40 < left + room:  # la línea que sigue a la pestaña, con sus cuadritos al final
            end = left + room - 4
            p.setRenderHint(QPainter.Antialiasing, False)
            p.fillRect(QRectF(x, rect.top() + 29, max(end - x - 34, 0), 1), tint(accent, 110))
            paint_segment_strip(p, end - 30, rect.top() + 27, t, count=4, lit=2, side=4, gap=3)
    if subtitle:
        p.setFont(label)
        p.setPen(QColor(t.dim))
        shown = QFontMetrics(label).elidedText(fonts.upper(subtitle), Qt.ElideRight, int(room))
        p.drawText(QRectF(left, rect.top() + 34, room, 18), Qt.AlignVCenter | Qt.AlignLeft, shown)
    p.restore()
    paint_sweep(p, rect, t, drawn)


def elide_label(text, theme, width):
    """`text` en mayúsculas, recortado para que quepa en `width` con la letra de los rótulos en negrita."""
    font = fonts.label(theme, bold=True)
    return QFontMetrics(font).elidedText(fonts.upper(text), Qt.ElideRight, int(max(width, 30)))


def paint_fade(p, rect, theme, edge="top", strength=1.0):
    """El contenido que se pierde en el fondo por un borde (`edge`: "top" o "bottom") al desplazar una lista."""
    rect = QRectF(rect)
    if strength <= 0.01 or rect.isEmpty():
        return
    solid, clear = QColor(theme.frame), QColor(theme.frame)
    solid.setAlphaF(min(strength, 1.0))
    clear.setAlpha(0)
    fade = QLinearGradient(rect.left(), rect.top(), rect.left(), rect.bottom())
    fade.setColorAt(0, solid if edge == "top" else clear)
    fade.setColorAt(1, clear if edge == "top" else solid)
    p.fillRect(rect, fade)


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


def paint_row(p, rect, theme, selected=False, hover=False, flat=False):
    """El fondo de una fila de lista: la elegida, más clara y con una barra de acento a la izquierda. `flat` (las listas del
    escritorio): solo un velo apenas visible y la barra, sin el extremo en ángulo."""
    if not (selected or hover):
        return
    rect = QRectF(rect)
    accent = QColor(theme.gold)
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    p.fillRect(rect, tint(accent, 16 if selected else 8) if flat else QColor(theme.plate_pick if selected else theme.hover))
    if selected and flat:
        p.fillRect(QRectF(rect.left(), rect.top(), 2, rect.height()), accent)
    elif selected:  # la barra del acento a la izquierda y, a la derecha, el extremo en ángulo
        p.fillRect(QRectF(rect.left(), rect.top(), 3, rect.height()), accent)
        p.fillRect(QRectF(rect.left(), rect.bottom() - 1, rect.width() * 0.4, 1), tint(accent, 150))
        p.setRenderHint(QPainter.Antialiasing)
        p.setPen(Qt.NoPen)
        p.setBrush(tint(accent, 200))
        side = min(rect.height() * 0.35, 9)
        p.drawPolygon(QPolygonF([QPointF(rect.right(), rect.top()), QPointF(rect.right(), rect.top() + side),
                                 QPointF(rect.right() - side, rect.top())]))
    p.restore()


# ---------------------------------------------------------------- textos

def paint_section(p, rect, title, theme, count=None):
    """El rótulo de una sección: «TÍTULO» con su triangulito, en el acento, y debajo una línea de 1 px con un tramo
    grueso inclinado bajo el título y tres cuadritos al final; `count`, a la derecha."""
    rect = QRectF(rect)
    accent = QColor(theme.gold)
    p.save()
    font = fonts.label(theme, bold=True)
    p.setFont(font)
    room = rect.width() - 40
    if count is not None:
        small = fonts.label(theme)
        p.setFont(small)
        p.setPen(QColor(theme.dim))
        p.drawText(rect.adjusted(0, 0, -30, 0), Qt.AlignRight | Qt.AlignVCenter, str(count))
        room -= QFontMetrics(small).horizontalAdvance(str(count)) + 10
        p.setFont(font)
    width = paint_lead(p, QRectF(rect.left(), rect.top(), room, rect.height()), fonts.upper(title),
                       theme.accent_text)
    y = rect.bottom() - 1
    p.fillRect(QRectF(rect.left(), y, rect.width(), 1), QColor(theme.line))
    under = min(width + 6, rect.width() * 0.6)
    p.setRenderHint(QPainter.Antialiasing)
    p.setPen(Qt.NoPen)
    p.setBrush(tint(accent, 200))
    p.drawPolygon(QPolygonF([QPointF(rect.left(), y - 1), QPointF(rect.left() + under, y - 1),
                             QPointF(rect.left() + under + 3, y + 1), QPointF(rect.left(), y + 1)]))
    p.setRenderHint(QPainter.Antialiasing, False)
    for i in range(3):
        p.fillRect(QRectF(rect.right() - 5 - i * 8, y - 3, 5, 3), tint(accent, 200 - i * 60))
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
    """Barra segmentada de 0 a 100: tramos inclinados (paralelogramos) si la barra es alta, rectos si es fina. Devuelve
    los tramos encendidos."""
    rect = QRectF(rect)
    lit = lit_segments(value, segments)
    gap = theme.seg_gap
    width = (rect.width() - gap * (segments - 1)) / segments
    on = QColor(theme.warn if warn else theme.gold)
    off = tint(on, 38)
    lean = rect.height() * 0.5 if rect.height() >= 4 and width >= 5 else 0.0
    p.save()
    p.setRenderHint(QPainter.Antialiasing, lean > 0)
    p.setPen(Qt.NoPen)
    for i in range(segments):
        x = rect.left() + i * (width + gap)
        color = on if i < lit else off
        if lean:
            p.setBrush(color)
            p.drawPolygon(QPolygonF([QPointF(x + lean, rect.top()), QPointF(x + width, rect.top()),
                                     QPointF(x + width - lean, rect.bottom()), QPointF(x, rect.bottom())]))
        else:
            p.fillRect(QRectF(x, rect.top(), width, rect.height()), color)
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
    if radius >= 22:  # el anillo interior del reactor: fino y partido en cuatro arcos
        inner = radius - 15
        core = QRectF(center.x() - inner, center.y() - inner, 2 * inner, 2 * inner)
        p.setPen(QPen(tint(on, 120), 1, Qt.SolidLine, Qt.FlatCap))
        for quarter in range(4):
            p.drawArc(core, (quarter * 90 + 10) * 16, 70 * 16)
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
    outer = radius + 9  # el aro de fuera del reactor, en tramos
    ring = QRectF(center.x() - outer, center.y() - outer, 2 * outer, 2 * outer)
    p.setPen(QPen(tint(theme.gold, 90), 1, Qt.SolidLine, Qt.FlatCap))
    for k in range(12):
        p.drawArc(ring, (k * 30 + 4) * 16, 22 * 16)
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
    """Botón con las esquinas de arriba a la izquierda y de abajo a la derecha cortadas en ángulo, con el rótulo en
    mayúsculas. `state`: "idle", "hover", "active", "danger" o "disabled"."""
    rect = QRectF(rect)
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    shape = button_path(rect, min(7.0, rect.height() / 3))
    tone = QColor(theme.warn if state == "danger" else theme.gold)
    p.fillPath(shape, QColor(theme.field))
    if state in ("hover", "active", "danger"):
        p.fillPath(shape, tint(tone, {"hover": 30, "active": 44, "danger": 40}[state]))
    p.setBrush(Qt.NoBrush)
    edge = {"idle": QColor(theme.line), "disabled": tint(tone, 40), "hover": tint(tone, 200)}.get(state, tone)
    p.setPen(QPen(edge, 1))
    p.drawPath(shape)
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
