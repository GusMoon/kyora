"""La pantalla dividida del escritorio (ver Docs/DISEÑO.md, «La torre»): lo que se pinta al abrir un nivel de la torre, con la
organización de la referencia y siempre en azul. Son funciones de pintura sin estado (las llama desk_scene.py, que guarda
el estado y reparte el ratón); las que dibujan zonas que responden al ratón **devuelven sus zonas** (`Hit`), así quien las
pintó sabe dónde se pulsó.

- `paint_head`: arriba, el nivel (icono, título, subtítulo y su código).
- `paint_hero`: el panel grande donde se pone el nivel, con su leyenda.
- `paint_cards`: la lista de tarjetas del nivel, una elegida.
- `paint_detail`: el detalle de la tarjeta elegida (interruptores de las secciones, la hora, el equipo, los accesos…).
  El Server y las carpetas (nivel 2) no se pintan aquí: son sus propios paneles encima (server_view.py, files_panel.py).
- `paint_foot`: la línea de estado de abajo.
"""
from dataclasses import dataclass

from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import QColor, QFontMetrics, QLinearGradient, QPainter, QPen

from kyora.ui import desk_info, fonts, glass, glyphs, hud
from kyora.ui import desk_levels_data as data
from kyora.ui.desk_text import phone_text, supabase_text

LEVEL_GLYPHS = ("chip", "bubble", "folder", "gear")  # el icono de cada nivel, de abajo arriba
ROW_H, ROW_GAP = 56, 6
BUTTON_H = 38
PAD = 20  # el aire dentro del panel de detalle


@dataclass
class Hit:
    key: str  # "toggle:music", "action:wifi", "open:music"…
    rect: QRectF


def _glyph(p, name, box, color, width=1.4):
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    p.setPen(glyphs.pen(QColor(color), width))
    p.setBrush(Qt.NoBrush)
    getattr(glyphs, name)(p, box)
    p.restore()


def _text(p, rect, text, font, color, align=Qt.AlignLeft | Qt.AlignVCenter, elide=True):
    p.setFont(font)
    p.setPen(QColor(color))
    if elide:
        text = QFontMetrics(font).elidedText(str(text), Qt.ElideRight, int(max(rect.width(), 1)))
    p.drawText(QRectF(rect), align, text)


def _icon_box(p, rect, theme, name, lit=False):
    """El icono en su cuadrito (el de las tarjetas y el de la cabecera)."""
    t = theme
    glass.paint_box(p, rect, t, lit=lit)
    _glyph(p, name, rect.adjusted(rect.width() * 0.26, rect.height() * 0.26, -rect.width() * 0.26, -rect.height() * 0.26),
           t.gold if lit else t.ink)


def toggle_rect(rect):
    """El interruptor de `rect` (a su derecha, centrado en vertical)."""
    return QRectF(rect.right() - 46, rect.center().y() - 12, 46, 24)


def paint_toggle(p, rect, theme, on, hover=False):
    """Un interruptor recto: encendido, el bloque va a la derecha y en azul (ver `glass.paint_switch`)."""
    glass.paint_switch(p, rect, theme, on, hover)


# ---------------------------------------------------------------- cabecera, panel grande y pie

def paint_head(p, rect, theme, level):
    """El nivel: su icono, su título, su subtítulo y su código."""
    t, info = theme, data.LEVELS[level]
    box = QRectF(rect.left(), rect.top() + 4, 48, 48)
    _icon_box(p, box, t, LEVEL_GLYPHS[level], lit=True)
    title = fonts.text(t, 22, bold=True)
    left = box.right() + 16
    p.setFont(title)
    p.setPen(QColor(t.ink))
    width = QFontMetrics(title).horizontalAdvance(info.title)
    p.drawText(QRectF(left, rect.top() + 2, rect.width() - 220, 30), Qt.AlignLeft | Qt.AlignVCenter, info.title)
    glass.paint_tag(p, QRectF(left + width + 12, rect.top() + 9, 0, 17), info.code, t)
    _text(p, QRectF(left, rect.top() + 32, rect.width() - 240, 20), info.subtitle, fonts.text(t, 13), t.dim)
    line = QLinearGradient(rect.left(), 0, rect.right(), 0)
    line.setColorAt(0.0, hud.tint(t.holo_line, 150))
    line.setColorAt(1.0, hud.tint(t.holo_line, 0))
    p.fillRect(QRectF(rect.left(), rect.top() + 62, rect.width(), 1), line)


def paint_hero(p, rect, theme, left, right):
    """El marco del panel grande y su leyenda de abajo: `left` (lo que se puede hacer) y `right` (lo elegido)."""
    t = theme
    glass.paint_glass_frame(p, rect, t)
    base = QRectF(rect.left() + 18, rect.bottom() - 34, rect.width() - 36, 24)
    p.fillRect(QRectF(base.left(), base.top() - 6, base.width(), 1), hud.tint(t.holo_line, 90))
    small = fonts.label(t)
    shown = QFontMetrics(small).horizontalAdvance(fonts.upper(right)) if right else 0
    room = base.width() - shown - 20
    if left and room >= 110:  # si no cabe junto a lo elegido, no se pone
        _text(p, QRectF(base.left(), base.top(), room, base.height()), fonts.upper(left), small, t.dim)
    if right:
        _text(p, base, fonts.upper(right), fonts.label(t, bold=True), t.ink, Qt.AlignRight | Qt.AlignVCenter)


def paint_foot(p, rect, theme, status, hint):
    """La línea de estado: lo que pasa a la izquierda y las teclas a la derecha."""
    t = theme
    p.fillRect(QRectF(rect.left(), rect.top(), rect.width(), 1), hud.tint(t.holo_line, 70))
    small = fonts.label(t)
    p.fillRect(QRectF(rect.left(), rect.center().y() - 2, 5, 5), QColor(t.gold))
    room = rect.width() * 0.62
    _text(p, QRectF(rect.left() + 14, rect.top() + 2, room, rect.height() - 2), fonts.upper(status), small, t.ink)
    _text(p, QRectF(rect.right() - rect.width() * 0.36, rect.top() + 2, rect.width() * 0.36, rect.height() - 2),
          fonts.upper(hint), small, t.dim, Qt.AlignRight | Qt.AlignVCenter)


# ---------------------------------------------------------------- los textos de las categorías y la marca del modelo

def paint_tabs(p, rects, theme, level, selected, hover):
    """Los nombres de las tarjetas del nivel como textos sueltos en la esquina del panel grande (las categorías del
    Server): el elegido, en claro y con un cuadrito naranja delante; el resto, apagados. Sin cajas ni fondo."""
    t = theme
    for i, (rect, card) in enumerate(zip(rects, data.CARDS[level])):
        lit, over = i == selected, i == hover
        if lit:
            p.fillRect(QRectF(rect.left(), rect.center().y() - 3, 6, 6), QColor(t.warm))
        font = fonts.text(t, 14, bold=lit)
        _text(p, QRectF(rect.left() + 16, rect.top(), rect.width() - 16, rect.height()), card.title, font,
              t.ink if lit or over else t.dim)
        if lit:
            width = QFontMetrics(font).horizontalAdvance(card.title)
            p.fillRect(QRectF(rect.left() + 16, rect.bottom() - 3, min(width, rect.width() - 16), 1), hud.tint(t.warm, 200))


def paint_callout(p, hero, theme, anchor, title):
    """El rótulo de la pieza marcada, en naranja, como en las pantallas de película: una línea sale de la pieza (`anchor`), sube
    en diagonal y sigue recta bajo el texto, que va arriba a la derecha del panel grande."""
    t = theme
    warm = QColor(t.warm)
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    font = fonts.label(t, bold=True)
    small = fonts.label(t)
    text = fonts.upper(title)
    right = hero.right() - 18
    width = max(QFontMetrics(font).horizontalAdvance(text), QFontMetrics(small).horizontalAdvance("PIEZA MARCADA")) + 4
    line_y = hero.top() + 44
    p.setFont(font)
    p.setPen(warm)
    p.drawText(QRectF(right - width, hero.top() + 12, width, 16), Qt.AlignRight | Qt.AlignVCenter, text)
    p.setFont(small)
    p.setPen(hud.tint(t.warm, 170))
    p.drawText(QRectF(right - width, hero.top() + 27, width, 14), Qt.AlignRight | Qt.AlignVCenter, "PIEZA MARCADA")
    start = right - width
    p.setPen(QPen(hud.tint(t.warm, 230), 1))
    if anchor is not None:
        elbow = QPointF(min(anchor.x() + max(anchor.y() - line_y, 0.0) * 0.55, right), line_y)
        p.drawLine(anchor, elbow)
        start = min(start, elbow.x())
        p.setBrush(warm)
        p.drawEllipse(anchor, 2.4, 2.4)
    p.drawLine(QPointF(start, line_y), QPointF(right, line_y))
    p.restore()


def paint_note(p, rect, theme, title, text):
    """Una caja con una nota (debajo del panel grande cuando la lista no es de archivos): un título y un párrafo."""
    t = theme
    glass.paint_glass_frame(p, rect, t)
    inner = QRectF(rect).adjusted(PAD, PAD - 4, -PAD, -PAD)
    _text(p, QRectF(inner.left(), inner.top(), inner.width(), 22), title, fonts.text(t, 15, bold=True), t.ink)
    _note(p, QRectF(inner.left(), inner.top() + 30, inner.width(), 80), t, text)


# ---------------------------------------------------------------- las tarjetas

def paint_cards(p, rects, theme, level, views, selected, hover):
    """Las tarjetas del nivel: una por rectángulo de `rects`; `views` son (subtítulo, valor, barra, encendida) de cada una."""
    t = theme
    for i, (rect, card, view) in enumerate(zip(rects, data.CARDS[level], views)):
        sub, value, bar, on = view
        lit, over = i == selected, i == hover
        glass.paint_box(p, rect, t, lit=lit, hover=over)
        box = QRectF(rect.left() + 14, rect.center().y() - 17, 34, 34)
        _icon_box(p, box, t, card.glyph, lit=lit and on)
        right = 0.0
        if value:
            vfont = fonts.mono(t, 13, bold=True)
            right = QFontMetrics(vfont).horizontalAdvance(value) + 8
            _text(p, QRectF(rect.right() - right - 14, rect.top() + 9, right, 20), value, vfont,
                  t.ink if on else t.dim, Qt.AlignRight | Qt.AlignVCenter)
        if bar is not None and on:
            hud.paint_segments(p, QRectF(rect.right() - 94, rect.bottom() - 18, 80, 4), bar, t, segments=16)
        room = rect.width() - 62 - right - 28
        _text(p, QRectF(box.right() + 14, rect.top() + 8, room, 22), card.title, fonts.text(t, 15, bold=True),
              t.ink if on else t.dim)
        _text(p, QRectF(box.right() + 14, rect.top() + 29, room, 18), sub, fonts.text(t, 12), t.dim)


# ---------------------------------------------------------------- el detalle

def _head(p, rect, theme, glyph, title, subtitle, toggle=None, hover=None):
    """La cabecera del detalle: el icono, el título, el subtítulo y, a la derecha, el interruptor (`toggle`: True, False o
    None si no lleva). Devuelve (el rectángulo del interruptor o None, lo que ocupa)."""
    t = theme
    box = QRectF(rect.left(), rect.top(), 42, 42)
    _icon_box(p, box, t, glyph, lit=toggle is not False)
    room = rect.width() - 42 - 16 - (58 if toggle is not None else 0)
    _text(p, QRectF(box.right() + 14, rect.top() - 1, room, 24), title, fonts.text(t, 17, bold=True), t.ink)
    _text(p, QRectF(box.right() + 14, rect.top() + 22, room, 20), subtitle, fonts.text(t, 12), t.dim)
    switch = None
    if toggle is not None:
        switch = toggle_rect(QRectF(rect.left(), rect.top(), rect.width(), 42))
        paint_toggle(p, switch, t, toggle, hover)
    return switch, 42


def _big(p, rect, theme, value, label, percent=None, warn=False, note=""):
    """Un número grande con su rótulo y, debajo, su barra segmentada."""
    t = theme
    p.setFont(fonts.text(t, 40, bold=True))
    p.setPen(QColor(t.warn if warn else t.ink))
    p.drawText(QRectF(rect.left(), rect.top(), rect.width() * 0.7, 52), Qt.AlignLeft | Qt.AlignVCenter, value)
    _text(p, QRectF(rect.left(), rect.top() + 4, rect.width(), 20), fonts.upper(label), fonts.label(t), t.dim,
          Qt.AlignRight | Qt.AlignVCenter)
    if note:
        _text(p, QRectF(rect.left(), rect.top() + 28, rect.width(), 20), note, fonts.text(t, 12), t.dim,
              Qt.AlignRight | Qt.AlignVCenter)
    if percent is not None:
        hud.paint_segments(p, QRectF(rect.left(), rect.top() + 60, rect.width(), 8), percent, t, segments=40, warn=warn)
    return 76


def _meter(p, rect, theme, label, value, detail, percent, warn=False):
    """Una fila de medidor: rótulo a la izquierda, valor a la derecha, su barra y un detalle."""
    t = theme
    _text(p, QRectF(rect.left(), rect.top(), rect.width() * 0.5, 18), fonts.upper(label), fonts.label(t, bold=True), t.ink)
    _text(p, QRectF(rect.left(), rect.top(), rect.width(), 18), value, fonts.mono(t, 13, bold=True),
          t.warn if warn else t.ink, Qt.AlignRight | Qt.AlignVCenter)
    hud.paint_segments(p, QRectF(rect.left(), rect.top() + 24, rect.width(), 6), percent, t, segments=36, warn=warn)
    if detail:
        _text(p, QRectF(rect.left(), rect.top() + 33, rect.width(), 16), detail, fonts.text(t, 11), t.dim)
    return 56


def _kv(p, rect, theme, label, value, tone=""):
    t = theme
    color = {"warn": t.warn, "holo": t.gold}.get(tone, t.ink)
    _text(p, QRectF(rect.left(), rect.top(), rect.width() * 0.4, rect.height()), fonts.upper(label), fonts.label(t), t.dim)
    _text(p, QRectF(rect.left() + rect.width() * 0.34, rect.top(), rect.width() * 0.66, rect.height()), value,
          fonts.text(t, 13, bold=True), color, Qt.AlignRight | Qt.AlignVCenter)
    p.fillRect(QRectF(rect.left(), rect.bottom() - 1, rect.width(), 1), hud.tint(QColor(t.line), 90))
    return rect.height()


def _button(p, rect, theme, text, key, hits, hover, state=None):
    hits.append(Hit(key, QRectF(rect)))
    glass.paint_button(p, rect, text, theme, state or ("hover" if hover == key else "idle"))
    return rect.height()


def _note(p, rect, theme, text):
    """Un párrafo corto en gris, con ajuste de línea; devuelve lo que ocupa."""
    p.setFont(fonts.text(theme, 12))
    p.setPen(QColor(theme.dim))
    box = QRectF(rect.left(), rect.top(), rect.width(), 200)
    used = p.boundingRect(box, Qt.AlignLeft | Qt.AlignTop | Qt.TextWordWrap, text)
    p.drawText(QRectF(rect.left(), rect.top(), rect.width(), used.height()), Qt.AlignLeft | Qt.AlignTop | Qt.TextWordWrap,
               text)
    return used.height()


def paint_detail(p, rect, theme, level, key, facts, sections, hover=""):
    """El detalle de la tarjeta `key` del nivel `level` en `rect` (el panel de cristal y lo que lleva dentro). Devuelve las
    zonas que responden al ratón. Las tarjetas del Server y de las carpetas (con su sección encendida) no se pintan aquí."""
    t = theme
    glass.paint_glass_frame(p, rect, t)
    card = data.CARDS[level][data.card_index(level, key)]
    hits = []
    inner = QRectF(rect).adjusted(PAD, PAD, -PAD, -PAD)
    on = data.section_on(sections, card.section) if card.section else None
    switch, used = _head(p, inner, t, card.glyph, card.title, _subtitle(level, key), on,
                         hover == f"toggle:{card.section}" if card.section else None)
    if switch is not None:
        hits.append(Hit(f"toggle:{card.section}", switch))
    y = inner.top() + used + 20
    p.fillRect(QRectF(inner.left(), y - 10, inner.width(), 1), hud.tint(t.holo_line, 80))
    body = QRectF(inner.left(), y, inner.width(), inner.bottom() - y)
    if on is False:
        _note(p, body, t, f"«{card.title}» está apagada. Enciéndela con el interruptor de arriba, o en la tarjeta "
                          "«Secciones» de Configuración.")
        return hits
    painter = _DETAIL.get(key)
    if painter is not None:
        painter(p, body, t, facts or {}, sections, hover, hits)
    return hits


def _subtitle(level, key):
    return {"music": "Tus listas de YouTube y el MP3", "notes": "Tus notas en archivos .md",
            "quick": "Los accesos rápidos del equipo", "claude": "Los proyectos de Claude Code de tu móvil",
            "phone": "Tu móvil y la conversación con la PC", "folders": "Las carpetas y unidades de la PC",
            "sections": "Enciende o apaga cada parte de Kyora", "clock": "La hora, la fecha y el clima",
            "system": "Lo que pasa en este equipo", "settings": "Los ajustes de Kyora",
            "images": "Lo que el Server guarda", "audio": "Lo que el Server guarda", "video": "Lo que el Server guarda",
            "docs": "Lo que el Server guarda"}.get(key, "")


def _paint_sections(p, body, t, facts, sections, hover, hits):
    up, total = data.sections_count(sections)
    y = body.top() + _big(p, body, t, f"{up} de {total}", "secciones encendidas", round(100 * up / total))
    y += 14
    for key, name, why in data.SECTIONS:
        row = QRectF(body.left(), y, body.width(), ROW_H)
        if row.bottom() > body.bottom() + 2:
            break
        on = data.section_on(sections, key)
        over = hover == f"toggle:{key}"
        glass.paint_box(p, row, t, lit=on, hover=over)
        _text(p, QRectF(row.left() + 16, row.top() + 8, row.width() - 100, 20), name, fonts.text(t, 14, bold=True),
              t.ink if on else t.dim)
        _text(p, QRectF(row.left() + 16, row.top() + 29, row.width() - 100, 18), why, fonts.text(t, 11), t.dim)
        switch = toggle_rect(row.adjusted(0, 0, -14, 0))
        paint_toggle(p, switch, t, on, over)
        hits.append(Hit(f"toggle:{key}", QRectF(row)))
        y += ROW_H + ROW_GAP


def _paint_clock(p, body, t, facts, sections, hover, hits):
    now, weather = facts.get("now"), facts.get("weather") or {}
    y = body.top()
    if now is not None:
        p.setFont(fonts.text(t, 54, bold=False))
        p.setPen(QColor(t.ink))
        p.drawText(QRectF(body.left(), y, body.width(), 64), Qt.AlignLeft | Qt.AlignVCenter, desk_info.clock_text(now))
        _text(p, QRectF(body.left(), y + 62, body.width(), 22), fonts.upper(desk_info.date_text(now)), fonts.label(t),
              t.accent_text)
        y += 100
    rows = desk_info.columns(weather, facts.get("devices"))[:2]
    for row in rows:
        y += _kv(p, QRectF(body.left(), y, body.width(), 32), t, row["label"].title(), row["value"]) + 4
        if row.get("detail"):
            _text(p, QRectF(body.left(), y - 2, body.width(), 18), row["detail"], fonts.text(t, 11), t.dim,
                  Qt.AlignRight | Qt.AlignVCenter)
            y += 22
    y += 12
    _button(p, QRectF(body.left(), y, body.width(), BUTTON_H), t, "Abrir el calendario", "action:calendar", hits, hover)


def _paint_system(p, body, t, facts, sections, hover, hits):
    rows = desk_info.columns(facts.get("weather"), facts.get("devices"), t.warn_at)[2:]
    y = body.top()
    for row in rows:
        y += _meter(p, QRectF(body.left(), y, body.width(), 52), t, row["label"].title(), row["value"],
                    row.get("detail", ""), row["percent"], row["warn"]) + 8
    devices = facts.get("devices") or {}
    battery = devices.get("battery")
    if battery is not None:
        y += _meter(p, QRectF(body.left(), y, body.width(), 52), t, "Batería", f"{battery} %",
                    "Enchufado" if devices.get("plugged") else "Con batería", battery, battery <= 15) + 8
    for label, key, unit in (("Volumen", "volume", " %"), ("Brillo", "brightness", " %")):
        if devices.get(key) is not None:
            y += _kv(p, QRectF(body.left(), y, body.width(), 30), t, label, f"{devices[key]}{unit}") + 2


def _paint_settings(p, body, t, facts, sections, hover, hits):
    y = body.top()
    for key, label in data.SETTINGS:
        y += _button(p, QRectF(body.left(), y, body.width(), BUTTON_H), t, label, f"action:{key}", hits, hover) + 8


def _paint_quick(p, body, t, facts, sections, hover, hits):
    y = body.top()
    for key, label in data.QUICK:
        y += _button(p, QRectF(body.left(), y, body.width(), BUTTON_H), t, label, f"action:{key}", hits, hover) + 8


def _paint_music(p, body, t, facts, sections, hover, hits):
    y = body.top()
    song = facts.get("playing")
    y += _kv(p, QRectF(body.left(), y, body.width(), 34), t, "Ahora", song or "Nada suena") + 10
    y += _note(p, QRectF(body.left(), y, body.width(), 80),
               t, "Las listas de YouTube se escuchan en streaming, se bajan en MP3 y se mandan al móvil.") + 14
    _button(p, QRectF(body.left(), y, body.width(), BUTTON_H), t, "Abrir Música", "open:music", hits, hover)


def _paint_notes(p, body, t, facts, sections, hover, hits):
    y = body.top()
    count = facts.get("notes")
    y += _kv(p, QRectF(body.left(), y, body.width(), 34), t, "Notas", data.NO_DATA if count is None else str(count)) + 10
    y += _note(p, QRectF(body.left(), y, body.width(), 80), t,
               "Cada nota es un archivo .md en Documentos\\Notas Kyora, con su barra de formato.") + 14
    _button(p, QRectF(body.left(), y, body.width(), BUTTON_H), t, "Abrir mis notas", "open:notes", hits, hover)


def _paint_claude(p, body, t, facts, sections, hover, hits):
    info = facts.get("claude") or {}
    y = body.top()
    y += _kv(p, QRectF(body.left(), y, body.width(), 34), t, "Proyectos",
             data.NO_DATA if info.get("projects") is None else str(info["projects"])) + 4
    y += _kv(p, QRectF(body.left(), y, body.width(), 34), t, "Control desde el móvil",
             "Encendido" if info.get("control") else ("Apagado" if info.get("control") is False else data.NO_DATA),
             "holo" if info.get("control") else "") + 14
    _note(p, QRectF(body.left(), y, body.width(), 120), t,
          "Los proyectos se abren desde la sección Claude del móvil: cada uno es la carpeta principal de un repositorio, "
          "con un chat por proyecto. Los permisos y los prompts llegan al móvil.")


def _paint_phone(p, body, t, facts, sections, hover, hits):
    text, tone = phone_text(facts.get("presence"))
    state, state_tone = supabase_text(facts.get("state"))
    y = body.top()
    y += _kv(p, QRectF(body.left(), y, body.width(), 34), t, "Móvil", text, tone) + 4
    y += _kv(p, QRectF(body.left(), y, body.width(), 34), t, "Supabase", state, state_tone) + 14
    _note(p, QRectF(body.left(), y, body.width(), 100), t,
          "El móvil y la PC se hablan por Supabase: los archivos que mandas, los avisos y lo que Claude te pregunta.")


_DETAIL = {"sections": _paint_sections, "clock": _paint_clock, "system": _paint_system, "settings": _paint_settings,
           "quick": _paint_quick, "music": _paint_music, "notes": _paint_notes, "claude": _paint_claude,
           "phone": _paint_phone}


def hit_at(hits, pos):
    """La clave de la zona de `hits` bajo `pos`, o ""."""
    point = QPointF(pos)
    return next((h.key for h in reversed(hits) if h.rect.contains(point)), "")
