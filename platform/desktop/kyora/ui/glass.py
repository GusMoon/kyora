"""Los paneles del escritorio (ver docs/diseno.md, «Paneles de cristal»): el estilo de las pantallas de las películas,
un contorno fino de 1 px **recto** (sin esquinas cortadas, en L ni redondeadas), **sin fondo** (se ve el escritorio a través),
con dos pestañas pequeñas en el centro de los lados y una cabecera mínima (un código pequeño en naranja, el título y un
filete que se desvanece). También los controles del mismo estilo: botones, interruptores y cajas de las listas.

Solo lo usa lo que vive en el propio fondo del escritorio (la pantalla dividida, el Server y Archivos); las ventanas
emergentes siguen con `hud.paint_panel`, que se lee mejor sobre las aplicaciones.
"""
from PySide6.QtCore import QRectF, Qt
from PySide6.QtGui import (
    QColor,
    QFontMetrics,
    QLinearGradient,
    QPainter,
    QPen,
    QPolygonF,
)

from kyora.ui import fonts, hud

TAB_W, TAB_H = 3, 18  # las pestañas del centro de los lados (cuando el marco es lo bastante alto)


def _edge(rect):
    return QRectF(rect).adjusted(0.5, 0.5, -0.5, -0.5)


def _trace(p, rect, drawn):
    """El contorno trazado según `drawn` (0 a 1): cada lado se dibuja desde sus dos extremos hacia el centro."""
    points = [rect.topLeft(), rect.topRight(), rect.bottomRight(), rect.bottomLeft()]
    if drawn >= 1.0:
        p.drawPolygon(QPolygonF(points))
        return
    half = drawn / 2
    for a, b in zip(points, points[1:] + points[:1]):
        p.drawLine(a, a + (b - a) * half)
        p.drawLine(b, b + (a - b) * half)


def paint_box(p, rect, theme, lit=False, hover=False):
    """Una caja de lista (una tarjeta, una fila): solo el contorno de 1 px; la elegida lo enciende y lleva un velo apenas
    visible. Sin fondo."""
    t = theme
    r = _edge(rect)
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    if lit or hover:
        p.fillRect(QRectF(rect), hud.tint(t.gold, 14 if lit else 7))
    p.setBrush(Qt.NoBrush)
    p.setPen(QPen(QColor(t.gold_line if lit else (t.edge_strong if hover else t.line)), 1))
    p.drawRect(r)
    p.restore()


def paint_glass_frame(p, rect, theme, drawn=1.0, lit=False):
    """El marco sin cabecera (también el de la lista y el del contenido del Server). `drawn`: cuánto está trazado al
    aparecer o al irse; `lit`: el cursor encima (el contorno se enciende). No tiene relleno."""
    rect = QRectF(rect)
    if drawn <= 0.01 or rect.width() < 4 or rect.height() < 4:
        return
    t = theme
    r = _edge(rect)
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    p.setBrush(Qt.NoBrush)
    line = QColor(t.holo_line)
    if lit:
        line.setAlpha(255)
    p.setPen(QPen(line, 1))
    _trace(p, r, drawn)
    if drawn > 0.6 and rect.height() >= 4 * TAB_H:  # las pestañas del centro de los lados
        bright = QColor(t.holo_line)
        bright.setAlpha(255)
        h = TAB_H * min((drawn - 0.6) / 0.4, 1.0)
        for x in (r.left() - TAB_W // 2, r.right() - TAB_W // 2):
            p.fillRect(QRectF(x, r.center().y() - h / 2, TAB_W, h), bright)
    p.restore()


def paint_button(p, rect, text, theme, state="idle"):
    """Un botón: contorno de 1 px recto y sin fondo, con el rótulo en mayúsculas. `state`: idle, hover, active, danger
    o disabled. Encima del cursor o activo lleva un velo apenas visible."""
    rect = QRectF(rect)
    t = theme
    tone = QColor(t.warn if state == "danger" else t.gold)
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    if state in ("hover", "active", "danger"):
        p.fillRect(rect, hud.tint(tone, {"hover": 22, "active": 34, "danger": 30}[state]))
    p.setBrush(Qt.NoBrush)
    edge = {"idle": QColor(t.line), "disabled": hud.tint(tone, 40), "hover": hud.tint(tone, 200)}.get(state, tone)
    p.setPen(QPen(edge, 1))
    p.drawRect(_edge(rect))
    color = {"active": t.accent_text, "danger": t.warn, "disabled": t.dim}.get(state, t.ink)
    p.setFont(fonts.label(t, bold=state == "active"))
    p.setPen(QColor(color))
    words = QFontMetrics(p.font()).elidedText(fonts.upper(text), Qt.ElideRight, int(rect.width() - 8))
    p.drawText(rect, Qt.AlignCenter, words)
    p.restore()


def paint_switch(p, rect, theme, on, hover=False):
    """Un interruptor recto: el contorno, y dentro un bloque cuadrado que va a la derecha y en azul si está encendido."""
    t = theme
    rect = QRectF(rect)
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    if on:
        p.fillRect(rect, hud.tint(t.gold, 22))
    p.setBrush(Qt.NoBrush)
    p.setPen(QPen(QColor(t.gold_line if on else (t.edge_strong if hover else t.line)), 1))
    p.drawRect(_edge(rect))
    side = rect.height() - 8
    x = rect.right() - side - 4 if on else rect.left() + 4
    p.fillRect(QRectF(x, rect.top() + 4, side, side), QColor(t.gold if on else t.dim))
    p.restore()


def paint_tag(p, rect, text, theme):
    """Una etiqueta de código (MED-02…): un rectángulo azul con la letra oscura; empieza en `rect.topLeft()` con el alto de
    `rect`. Devuelve su ancho."""
    t = theme
    font = fonts.label(t, bold=True)
    width = QFontMetrics(font).horizontalAdvance(text) + 14
    box = QRectF(rect.left(), rect.top(), width, rect.height())
    p.save()
    p.setRenderHint(QPainter.Antialiasing, False)
    p.fillRect(box, QColor(t.gold))
    p.setFont(font)
    p.setPen(QColor(t.frame))
    p.drawText(box, Qt.AlignCenter, text)
    p.restore()
    return width


def paint_glass(p, rect, theme, title, code="", subtitle="", tag="", drawn=1.0, lit=False):
    """Un panel de cristal con su cabecera (`theme.card_head` de alto): el código en naranja con un cuadrito, la
    etiqueta (`tag`) a la derecha, el título en grande y el subtítulo a su lado en rótulo pequeño, y un filete que
    se desvanece hacia la derecha."""
    rect = QRectF(rect)
    t = theme
    paint_glass_frame(p, rect, t, drawn, lit=lit)
    if drawn < 0.7:
        return
    left, right = rect.left() + 18, rect.right() - 16
    warm = QColor(t.warm)
    p.save()
    p.setOpacity(p.opacity() * min((drawn - 0.7) / 0.3, 1.0))
    small = fonts.label(t, px=10)
    p.setFont(small)
    if code:
        p.fillRect(QRectF(left, rect.top() + 14, 5, 5), warm)
        p.setPen(warm)
        p.drawText(QRectF(left + 12, rect.top() + 9, 120, 15), Qt.AlignLeft | Qt.AlignVCenter, code)
    if tag:
        p.setPen(QColor(t.dim))
        shown = QFontMetrics(small).elidedText(fonts.upper(tag), Qt.ElideRight, int(max(right - left - 140, 40)))
        p.drawText(QRectF(left, rect.top() + 9, right - left, 15), Qt.AlignRight | Qt.AlignVCenter, shown)
    head = fonts.text(t, 16, bold=True)
    p.setFont(head)
    p.setPen(QColor(t.ink))
    width = QFontMetrics(head).horizontalAdvance(title)
    p.drawText(QRectF(left, rect.top() + 24, right - left, 22), Qt.AlignLeft | Qt.AlignVCenter,
               QFontMetrics(head).elidedText(title, Qt.ElideRight, int(right - left)))
    if subtitle and width + 24 < right - left:
        p.setFont(small)
        p.setPen(QColor(t.dim))
        p.drawText(QRectF(left + width + 12, rect.top() + 24, right - left - width - 12, 22),
                   Qt.AlignLeft | Qt.AlignVCenter,
                   QFontMetrics(small).elidedText(fonts.upper(subtitle), Qt.ElideRight,
                                                  int(right - left - width - 12)))
    y = rect.top() + t.card_head - 6
    fade = QLinearGradient(left, 0, right, 0)
    fade.setColorAt(0.0, hud.tint(t.holo_line, 190))
    fade.setColorAt(1.0, hud.tint(t.holo_line, 0))
    p.fillRect(QRectF(left, y, right - left, 1), fade)
    p.fillRect(QRectF(left, y - 1, 26, 3), QColor(t.gold))
    p.restore()
