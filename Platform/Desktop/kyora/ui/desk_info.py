"""La hora del escritorio de Kyora (ver Docs/DISEÑO.md): en el panel de arriba a la izquierda, con la fecha debajo. Un clic
en ella abre el calendario (desk_side.py). Aquí también están los textos de la ubicación, el clima y el equipo.

Solo textos y pintura: los textos salen de funciones puras (se prueban sin pantalla) y la ventana del escritorio
(hudscreen.py) decide cuándo repintar.
"""
from PySide6.QtCore import QRectF, Qt
from PySide6.QtGui import QColor, QFont, QFontMetrics, QPainter

from kyora.core.calendar_grid import MONTHS, WEEKDAYS
from kyora.system.stats import gigabytes
from kyora.ui import fonts

COLUMNS = ("UBICACIÓN", "CLIMA", "CPU", "RAM", "ALMACENAMIENTO")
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
    """[{label, value, detail, percent, warn}] de la ubicación, el clima, la CPU, la RAM y el almacenamiento, en orden.
    Lo que aún no se sabe sale como «—»."""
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


# ---------------------------------------------------------------- pintura

def clock_height(theme):
    """Lo que ocupan la hora y la fecha juntas."""
    return theme.clock_px + theme.date_px + 12


def paint_clock(p, rect, theme, now, lit=False):
    """La hora (fina, grande, a la izquierda) y, debajo, la fecha en mayúsculas espaciadas, con un cuadrito naranja
    delante. `lit`: bajo el ratón (abre el calendario)."""
    t = theme
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    p.setRenderHint(QPainter.TextAntialiasing)
    big = fonts.text(t, t.clock_px)
    big.setWeight(QFont.Light)
    big.setLetterSpacing(QFont.AbsoluteSpacing, 0.02 * t.clock_px)
    metrics = QFontMetrics(big)
    p.setFont(big)
    p.setPen(QColor(t.gold if lit else t.ink))
    line = QRectF(rect.left(), rect.top(), rect.width(), metrics.height())
    p.drawText(line, Qt.AlignLeft | Qt.AlignVCenter, clock_text(now))
    small = fonts.label(t, px=t.date_px - 3)
    p.setFont(small)
    y = line.bottom() - metrics.descent() + 2
    p.fillRect(QRectF(rect.left() + 2, y + 6, 5, 5), QColor(t.warm))
    p.setPen(QColor(t.accent_text))
    p.drawText(QRectF(rect.left() + 14, y, rect.width() - 14, t.date_px + 6), Qt.AlignLeft | Qt.AlignVCenter,
               fonts.upper(date_text(now)))
    p.restore()
