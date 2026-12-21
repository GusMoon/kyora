"""Lo de arriba a la izquierda del escritorio (ver docs/design/designSystem.md, «Fecha y accesos»): la fecha en grande dentro de su
aro, que se va llenando con el mes, y los accesos rápidos: Wi-Fi, Bluetooth, volumen, fotos, notas, buscar, configuración y
energía. Un clic en la fecha abre el calendario. En el volumen, la rueda lo sube y lo baja y un clic lo silencia.
"""
import calendar

from PySide6.QtCore import QPointF, QRectF, Qt

from kyora.core.calendarGrid import MONTHS, WEEKDAYS
from kyora.ui import fonts, glyphs
from kyora.ui.hudPanel import HudPanel

VOLUME_STEP = 4  # lo que sube o baja el volumen con cada paso de la rueda
ITEMS = (  # (clave, glifo, ayuda)
    ("wifi", glyphs.wifi, "Wi-Fi"),
    ("bluetooth", glyphs.bluetooth, "Bluetooth"),
    ("volume", glyphs.speaker, "Volumen: la rueda lo cambia y un clic lo silencia"),
    ("photos", glyphs.picture, "Fotos"),
    ("notes", glyphs.task, "Notas"),
    ("search", glyphs.magnifier, "Buscar"),
    ("config", glyphs.gear, "Configuración"),
    ("power", glyphs.power, "Apagar, reiniciar o suspender"),
)


def month_share(day, month, year):
    """La parte del mes que ya pasó, contando hoy (0 a 1)."""
    return day / calendar.monthrange(year, month)[1]


class DeskSide(HudPanel):
    BOX = "date"

    def __init__(self, theme, parent, act, set_volume, now):
        """`act(clave)`: lo que abre un acceso («action:wifi»…); `set_volume(nivel, silencio)`; `now()`: la hora."""
        super().__init__(theme, parent)
        self._act, self._set_volume, self._now = act, set_volume, now
        self.wifi, self.bluetooth, self.volume, self.muted = None, None, None, False  # None: aún no se sabe

    # ---------- lo que sabe ----------

    def set_wifi(self, name):
        """La red a la que está conectada la PC ("" ninguna)."""
        if name != self.wifi:
            self.wifi = name
            self.refresh()

    def set_bluetooth(self, state):
        """Lo que devolvió `bluetooth.status`."""
        on = bool((state or {}).get("on"))
        names = [d.get("name") for d in (state or {}).get("devices") or [] if d.get("connected") and d.get("name")]
        value = (on, names[0] if names else "")
        if value != self.bluetooth:
            self.bluetooth = value
            self.refresh()

    def set_devices(self, data):
        value = ((data or {}).get("volume"), bool((data or {}).get("muted")))
        if value != (self.volume, self.muted):
            self.volume, self.muted = value
            self.refresh()

    def minute(self):
        self.refresh()

    # ---------- lo que hace ----------

    def tip(self, key):
        if key == "calendar":
            return "Abrir el calendario"
        if key == "wifi" and self.wifi is not None:
            return f"Wi-Fi: {self.wifi or 'sin conexión'}"
        if key == "bluetooth" and self.bluetooth:
            on, name = self.bluetooth
            return f"Bluetooth: {name or ('encendido' if on else 'apagado')}"
        return next((tip for name, _g, tip in ITEMS if name == key), "")

    def use(self, key):
        if key == "volume":
            if self.volume is not None:
                self._change_volume(self.volume, not self.muted)
        elif key == "notes":
            self._act("open:notes")
        else:
            self._act(f"action:{key}")

    def wheel(self, key, steps):
        if key != "volume" or self.volume is None:
            return False
        self._change_volume(max(0, min(100, round(self.volume + steps * VOLUME_STEP))), False)
        return True

    def _change_volume(self, level, muted):
        self.volume, self.muted = level, muted  # se ve al momento; el equipo contesta después
        self.refresh()
        self._set_volume(level, muted)

    # ---------- pintura ----------

    def off(self, key):
        """¿Está apagado o sin conexión?"""
        return ((key == "wifi" and self.wifi == "") or (key == "bluetooth" and self.bluetooth and not self.bluetooth[0])
                or (key == "volume" and self.muted))

    def draw(self, kit):
        k, p, now = kit.k, kit.p, self._now()
        r = 50 * k
        middle = QPointF(r + 3 * k, r + 3 * k)
        dial = QRectF(middle.x() - r, middle.y() - r, 2 * r, 2 * r)
        lit = self.hit(dial, "calendar")
        if lit:
            kit.fill("gold", 30)
            p.drawEllipse(dial)
        kit.pen("blue_mid", 1.0, 200)
        p.drawEllipse(dial.adjusted(6 * k, 6 * k, -6 * k, -6 * k))
        kit.pen("blue_deep", 4.0, 200)
        p.drawEllipse(dial.adjusted(2 * k, 2 * k, -2 * k, -2 * k))
        kit.pen("gold", 4.0)
        p.drawArc(dial.adjusted(2 * k, 2 * k, -2 * k, -2 * k), 90 * 16,
                  -round(360 * 16 * month_share(now.day, now.month, now.year)))
        kit.pen("gold", 1.6)
        p.drawArc(dial.adjusted(15 * k, 15 * k, -15 * k, -15 * k), 200 * 16, 140 * 16)
        month = QRectF(dial.x() + 12 * k, dial.y() + 20 * k, dial.width() - 24 * k, 16 * k)
        kit.text(month, fonts.upper(MONTHS[now.month - 1][:3]), 13, "accent_text", Qt.AlignCenter)
        kit.text(QRectF(dial.x(), dial.y() + 32 * k, dial.width(), 44 * k), f"{now.day:02d}", 38, "blue_pale", Qt.AlignCenter,
                 bold=True)
        # al lado, el día en grande con su línea quebrada
        left, right = dial.right() + 16 * k, self.width() - 2 * k
        name = fonts.upper(WEEKDAYS[now.weekday()])
        kit.text(QRectF(left, 14 * k, right - left, 34 * k), name, 27, "ink", bold=True)
        kit.pen("gold", 1.6)
        y = 54 * k
        p.drawPolyline([QPointF(dial.right() + 2 * k, middle.y() - 6 * k), QPointF(left, y), QPointF(right - 34 * k, y),
                        QPointF(right - 26 * k, y + 8 * k), QPointF(right, y + 8 * k)])
        kit.fill("gold", 90)
        p.drawRect(QRectF(left, y + 3 * k, (right - left) * 0.3, 2.2 * k))
        kit.text(QRectF(left, 60 * k, right - left, 22 * k), f"{now.day} de {MONTHS[now.month - 1]}", 15, "blue_pale")
        kit.text(QRectF(left, 80 * k, right - left, 18 * k), f"{now.year} · semana {now.isocalendar()[1]}", 11.5, "accent_text")
        self._draw_items(kit, dial.bottom() + 9 * k)

    def _draw_items(self, kit, top):
        k, p, wide = kit.k, kit.p, self.width()
        side = min(33 * k, wide / len(ITEMS) - 3 * k)
        step = (wide - side - 2 * k) / (len(ITEMS) - 1)
        for i, (key, glyph, _tip) in enumerate(ITEMS):
            box = QRectF(1 * k + i * step, top, side, side)
            lit, off = self.hit(box, key), self.off(key)
            kit.fill("gold", 70 if lit else 12)
            p.drawEllipse(box)
            kit.pen("blue_deep" if off else "gold", 1.2, 255 if lit else 170)
            p.drawEllipse(box)
            kit.pen("gold", 2.2, 80 if off else 255)
            circle = box.adjusted(1 * k, 1 * k, -1 * k, -1 * k)
            if key == "volume" and self.volume is not None:  # el aro es el propio volumen
                p.drawArc(circle, 225 * 16, -round(270 * 16 * self.volume / 100))
            else:
                p.drawArc(circle, (55 + i * 13) * 16, 70 * 16)
            room = side * 0.27
            tone = "dim" if off else "ink"
            spot = box.adjusted(room, room, -room, -room)
            if key == "volume":
                kit.glyph(lambda q, b: glyphs.speaker(q, b, (self.volume or 0) / 100, self.muted), spot, tone)
            elif key == "wifi":
                kit.glyph(lambda q, b, on=not off: glyphs.wifi(q, b, on), spot, tone)
            else:
                kit.glyph(glyph, spot, tone)
