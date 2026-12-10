"""Lo que enseña el escritorio de Kyora además del Server (ver Docs/DISEÑO.md): arriba a la izquierda, la hora en grande
con la fecha debajo en pequeño; abajo, el fondo de pantalla oscurecido hacia abajo (nítido, sin desenfocar) y encima la
ubicación, el clima, la CPU, la RAM y el almacenamiento, en columnas separadas por líneas finas.

Solo textos y pintura: los textos salen de funciones puras (se prueban sin pantalla) y la ventana del escritorio
(hudscreen.py) decide cuándo repintar.
"""
from PySide6.QtCore import QRectF, Qt
from PySide6.QtGui import QColor, QFont, QFontMetrics, QLinearGradient, QPainter, QPen

from kyora.core.calendar_grid import MONTHS, WEEKDAYS
from kyora.system.stats import gigabytes
from kyora.ui import fonts, hud

COLUMNS = ("UBICACIÓN", "CLIMA", "CPU", "RAM", "ALMACENAMIENTO")
CONTENT_H = 76  # lo que ocupan el rótulo, el valor, la barra y el detalle dentro de la banda
SEGMENTS = 20
NO_DATA = "—"


# ---------------------------------------------------------------- textos

def clock_text(now):
    return f"{now.hour:02d}:{now.minute:02d}"


def date_text(now):
    """"domingo 30 de noviembre"."""
    return f"{WEEKDAYS[now.weekday()]} {now.day} de {MONTHS[now.month - 1]}"


def coords_text(lat, lon):
    """"19.4326° N   99.1332° O" (O de oeste, como se escribe en español)."""
    if lat is None or lon is None:
        return ""
    return f"{abs(lat):.4f}° {'N' if lat >= 0 else 'S'}   {abs(lon):.4f}° {'E' if lon >= 0 else 'O'}"


def columns(weather, devices, warn_at=90):
    """[{label, value, detail, percent, warn}] de la banda, en orden. Lo que aún no se sabe sale como «—»."""
    w, d = weather or {}, devices or {}
    error = w.get("error")
    place = w.get("place") or ("Sin ubicación" if error else NO_DATA)
    rows = [{"label": COLUMNS[0], "value": place, "detail": coords_text(w.get("lat"), w.get("lon")) or (error or "")}]
    if w.get("temp") is not None:
        rows.append({"label": COLUMNS[1], "value": f"{w['temp']}° C", "detail": w.get("text", "")})
    else:
        rows.append({"label": COLUMNS[1], "value": NO_DATA, "detail": "Sin datos del clima" if error else ""})
    cpu = d.get("cpu")
    rows.append({"label": COLUMNS[2], "value": NO_DATA if cpu is None else f"{cpu} %", "detail": "Procesador",
                 "percent": cpu})
    ram = d.get("ram")
    detail = (f"{gigabytes(d['ram_used'])} / {gigabytes(d['ram_total'])} GB"
              if d.get("ram_total") else "")
    rows.append({"label": COLUMNS[3], "value": NO_DATA if ram is None else f"{ram} %", "detail": detail,
                 "percent": ram})
    disk = d.get("disk")
    detail = (f"{gigabytes(d['disk_total'] - d['disk_used'])} GB libres de {gigabytes(d['disk_total'])}"
              if d.get("disk_total") else "")
    rows.append({"label": COLUMNS[4], "value": NO_DATA if disk is None else f"{disk} %", "detail": detail,
                 "percent": disk})
    for row in rows:
        percent = row.get("percent")
        row["warn"] = percent is not None and percent >= warn_at
        row.setdefault("percent", None)
    return rows


# ---------------------------------------------------------------- dónde va cada cosa

def clock_rect(width, height, theme):
    """La zona de la hora y la fecha (arriba a la izquierda), en coordenadas de la pantalla."""
    m = theme.desk_margin
    return QRectF(m, m - 12, min(width / 2, 520), theme.clock_px + theme.date_px + 36)


def band_rect(width, height, theme):
    return QRectF(0, height - theme.band_height, width, theme.band_height)


def shade_rect(width, height, theme):
    """Lo que se oscurece abajo: la banda y, por encima, el tramo en el que la sombra entra suave."""
    tall = min(theme.band_height + theme.band_fade, height)
    return QRectF(0, height - tall, width, tall)


def column_rects(band, theme, count=None):
    """Las columnas de la banda: del mismo ancho, con el margen de la hora a los lados, abajo del todo."""
    count = count or len(COLUMNS)
    m = theme.desk_margin
    width = (band.width() - 2 * m) / count
    top = band.bottom() - CONTENT_H - 22
    return [QRectF(m + i * width, top, width, CONTENT_H) for i in range(count)]


# ---------------------------------------------------------------- pintura

def paint_band_shade(p, rect, theme):
    """La sombra de abajo: el color de fondo de Kyora, transparente arriba y casi opaco abajo del todo. El fondo de
    pantalla se sigue viendo nítido (no se desenfoca)."""
    shade = QLinearGradient(rect.left(), rect.top(), rect.left(), rect.bottom())
    for stop, share in ((0.0, 0.0), (0.22, 0.14), (0.42, 0.42), (0.6, 0.68), (0.8, 0.87), (1.0, 1.0)):
        color = QColor(theme.frame)
        color.setAlpha(round(theme.band_shade * share))
        shade.setColorAt(stop, color)
    p.fillRect(rect, shade)


def paint_clock(p, rect, theme, now):
    """La hora grande (fina, blanca con un toque del acento) y, debajo, la fecha en mayúsculas espaciadas con una
    línea del acento y sus marcas, como los rótulos JARVIS."""
    t = theme
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    p.setRenderHint(QPainter.TextAntialiasing)
    big = fonts.text(t, t.clock_px)
    big.setWeight(QFont.Light)
    big.setLetterSpacing(QFont.AbsoluteSpacing, -0.02 * t.clock_px)
    metrics = QFontMetrics(big)
    p.setFont(big)
    p.setPen(QColor(t.ink))
    line = QRectF(rect.left(), rect.top(), rect.width(), metrics.height())
    shown = clock_text(now)
    p.drawText(line, Qt.AlignLeft | Qt.AlignVCenter, shown)
    width = metrics.horizontalAdvance(shown)
    small = fonts.label(t, px=t.date_px - 2)
    p.setFont(small)
    under = QRectF(rect.left() + 4, line.bottom() - metrics.descent() + 2, rect.width(), t.date_px + 10)
    hud.paint_lead(p, under, fonts.upper(date_text(now)), t.accent_text)
    p.setRenderHint(QPainter.Antialiasing, False)
    y = under.bottom() + 4
    accent = QColor(t.gold)
    reach = max(width, 220)
    p.fillRect(QRectF(rect.left() + 4, y, reach, 1), hud.tint(accent, 90))
    p.fillRect(QRectF(rect.left() + 4, y - 1, 44, 3), accent)
    for i in range(3):
        p.fillRect(QRectF(rect.left() + 4 + reach - 6 - i * 9, y - 1, 6, 3), hud.tint(accent, 200 - i * 60))
    p.restore()


def paint_columns(p, band, theme, rows):
    """Las columnas de la banda, como los paneles JARVIS: el rótulo en una pestaña pequeña, el valor grande, una barra
    por segmentos si es un porcentaje y el detalle."""
    t = theme
    rects = column_rects(band, t, len(rows))
    label, value_font, detail = fonts.label(t), fonts.text(t, t.band_value_px), fonts.label(t)
    value_font.setWeight(QFont.Medium)
    accent = QColor(t.gold)
    p.save()
    p.setRenderHint(QPainter.TextAntialiasing)
    for i, (row, rect) in enumerate(zip(rows, rects)):
        x = rect.left() + (18 if i else 0)
        room = rect.width() - (36 if i else 18)
        if i:  # la línea que separa una columna de la anterior, con su cuadrito arriba
            p.setPen(QPen(hud.tint(t.gold, 46), 1))
            p.drawLine(round(rect.left()) + 0.5, rect.top() + 8, round(rect.left()) + 0.5, rect.bottom() - 2)
            p.fillRect(QRectF(round(rect.left()) - 1, rect.top() + 2, 3, 3), hud.tint(accent, 170))
        p.setFont(label)
        hud.paint_lead(p, QRectF(x, rect.top(), room, 16), row["label"], t.accent_text)
        p.setFont(value_font)
        p.setPen(QColor(t.warn if row["warn"] else t.ink))
        text = QFontMetrics(value_font).elidedText(str(row["value"]), Qt.ElideRight, int(room))
        p.drawText(QRectF(x, rect.top() + 18, room, 32), Qt.AlignLeft | Qt.AlignVCenter, text)
        y = rect.top() + 54
        if row["percent"] is not None:
            hud.paint_segments(p, QRectF(x, y - 1, min(room, 170), 5), row["percent"], t, segments=SEGMENTS,
                               warn=row["warn"])
        if row["detail"]:
            p.setFont(detail)
            p.setPen(QColor(t.dim))
            text = QFontMetrics(detail).elidedText(fonts.upper(row["detail"]), Qt.ElideRight, int(room))
            p.drawText(QRectF(x, y + 6, room, 16), Qt.AlignLeft | Qt.AlignVCenter, text)
    p.restore()
