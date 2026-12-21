"""El mapa de la familia (ver docs/design/designSystem.md, «El mapa»): una ventana grande en el centro del escritorio con los que
comparten su ubicación en HERA. El mapa es OpenStreetMap, como en el móvil, oscurecido y en azul (kyora/family/tiles.py).

Se arrastra para moverlo y la rueda lo acerca donde está el cursor. A la derecha, la lista de personas con hace cuánto se supo
de ellas: un clic centra a esa persona y «Google Maps» la abre en el navegador. Esc o la ✕ lo cierran.
"""
import itertools
import time

from PySide6.QtCore import QPointF, QRectF, Qt, QTimer, Signal
from PySide6.QtGui import QColor, QImage, QPainter, QPixmap, QPolygonF

from kyora.family import tiles
from kyora.ui import deskGrid, fonts, glyphs, hud
from kyora.ui.deskCore import Focus
from kyora.ui.familyPanel import has_place, pin, place_text
from kyora.ui.hudPanel import HudPanel

ROW_H = 62
KEEP = 400  # los cuadros que se guardan ya pintados
PULSE_MS = 60
SEA = (6, 18, 31)  # el fondo de la ventana y de los cuadros que aún no llegan
NIGHT = ((0, (150, 205, 240)), (90, (58, 118, 168)), (185, (20, 52, 86)), (225, (9, 26, 47)), (255, (6, 18, 34)))


def night_table():
    """Los tonos del mapa de noche: lo claro del original pasa a marino y las letras y líneas oscuras, a azul claro."""
    table = []
    for i in range(256):
        for (a, one), (b, two) in itertools.pairwise(NIGHT):
            if a <= i <= b:
                share = (i - a) / (b - a)
                table.append(QColor(*(round(m + (n - m) * share) for m, n in zip(one, two))).rgb())
                break
    return table


_NIGHT = night_table()


def night(data):
    """Un cuadro del mapa (los bytes de su PNG) en oscuro, o None si no se entiende."""
    image = QImage.fromData(data)
    if image.isNull():
        return None
    grey = image.convertToFormat(QImage.Format_Grayscale8)
    dark = QImage(bytes(grey.constBits()), grey.width(), grey.height(), grey.bytesPerLine(), QImage.Format_Indexed8)
    dark.setColorTable(_NIGHT)
    return dark.convertToFormat(QImage.Format_RGB32)


def google_url(place):
    return f"https://www.google.com/maps/search/?api=1&query={place['lat']},{place['lng']}"


class FamilyMap(HudPanel):
    _arrived = Signal(int, int, int, object)

    def __init__(self, theme, parent, store_folder, open_url, fetch=None):
        """`store_folder`: dónde se guardan los cuadros; `open_url(url)`: abre una página en el navegador; `fetch(url)`: baja un
        cuadro (las pruebas lo cambian)."""
        super().__init__(theme, parent)
        self._open_url = open_url
        extra = {"fetch": fetch} if fetch else {}
        self.store = tiles.TileStore(store_folder, lambda z, x, y, data: self._arrived.emit(z, x, y, night(data)), **extra)
        self._arrived.connect(self._tile)
        self.tiles = {}  # {(z, x, y): QPixmap}
        self.threads, self.places = [], {}
        self.member = ""  # la persona elegida
        self.lat, self.lng, self.zoom = tiles.fit([], 800, 600)
        self._placed = False  # ¿ya se centró en la gente?
        self._drag = None  # (punto, centro en píxeles del mundo) mientras se arrastra
        self._pulse = QTimer(self)
        self._pulse.setInterval(PULSE_MS)
        self._pulse.timeout.connect(self._beat)
        self._minute = QTimer(self)  # «hace 20 s» avanza
        self._minute.setInterval(5000)
        self._minute.timeout.connect(self.refresh)
        self.hide()

    # ---------- abrir y cerrar ----------

    def place(self, width, height):
        self.k = deskGrid.scale(width, height)
        self.setGeometry(deskGrid.window(width, height).toAlignedRect())
        self.refresh()

    def open(self, member=""):
        """Lo abre: centrado en `member` si comparte su ubicación o, si no, con todos a la vista."""
        self.member = member if has_place(self.places.get(member)) else ""
        self.show()
        self.raise_()
        if self.member:
            self.center_on(self.member)
        else:
            self.fit()
        self._pulse.start()
        self._minute.start()
        self.refresh()
        self._look()

    def close_map(self):
        if not self.isVisible():
            return False
        self._pulse.stop()
        self._minute.stop()
        self.hide()
        self.looked.emit(None, False)
        return True

    def toggle(self, member=""):
        if self.isVisible() and not member:
            self.close_map()
        else:
            self.open(member)

    def pinned(self):
        return self.isVisible()

    def _look(self):
        sharing = len(self.shown())
        name = next((row.get("username") for row in self.threads if row["member_id"] == self.member), "") or "Mapa"
        self.look(Focus("map", name, (f"{sharing} en el mapa",)))

    # ---------- la gente ----------

    def set_people(self, threads, places):
        self.threads, self.places = list(threads or []), dict(places or {})
        if self.isVisible() and not self._placed:
            self.fit()
        self.refresh()

    def shown(self):
        """[(id, nombre, ubicación)] de los que se ven en el mapa."""
        return [(row["member_id"], row.get("username") or "Familiar", self.places[row["member_id"]]) for row in self.threads
                if has_place(self.places.get(row["member_id"]))]

    def fit(self):
        area = self.map_rect()
        points = [(place["lat"], place["lng"]) for _id, _name, place in self.shown()]
        self.lat, self.lng, self.zoom = tiles.fit(points, area.width(), area.height(), margin=80 * self.k)
        self._placed = bool(points)
        self.refresh()

    def center_on(self, member):
        place = self.places.get(member)
        if has_place(place):
            self.member, self.lat, self.lng, self._placed = member, place["lat"], place["lng"], True
            self.zoom = max(self.zoom, 16)
            self._look()
            self.refresh()

    # ---------- mover y acercar ----------

    def map_rect(self):
        k = self.k
        return QRectF(12 * k, 36 * k, self.width() - 24 * k - self.side_wide(), self.height() - 50 * k)

    def side_wide(self):
        return min(258 * self.k, self.width() * 0.32)

    def move_to(self, x, y):
        """El centro, en píxeles del mundo."""
        size = tiles.SIDE * 2 ** self.zoom
        self.lat, self.lng = tiles.unproject(x % size, max(0.0, min(y, size)), self.zoom)
        self.refresh()

    def zoom_by(self, steps, at=None):
        """Acerca o aleja sin mover lo que hay bajo `at` (un punto de la ventana; si no, el centro)."""
        zoom = max(tiles.MIN_ZOOM, min(tiles.MAX_ZOOM, self.zoom + steps))
        if zoom == self.zoom:
            return
        away = (at - self.map_rect().center()) if at is not None else QPointF(0, 0)
        x, y = tiles.project(self.lat, self.lng, self.zoom)
        scale = 2.0 ** (zoom - self.zoom)
        self.zoom = zoom
        self.move_to((x + away.x()) * scale - away.x(), (y + away.y()) * scale - away.y())

    def spot(self, place):
        """Dónde cae una ubicación en la ventana."""
        cx, cy = tiles.project(self.lat, self.lng, self.zoom)
        x, y = tiles.project(place["lat"], place["lng"], self.zoom)
        middle, size = self.map_rect().center(), tiles.SIDE * 2 ** self.zoom
        away = (x - cx + size / 2) % size - size / 2  # por el lado corto del mundo
        return QPointF(middle.x() + away, middle.y() + y - cy)

    def _tile(self, z, x, y, image):
        if image is None:
            return
        self.tiles[(z, x, y)] = QPixmap.fromImage(image)
        while len(self.tiles) > KEEP:
            self.tiles.pop(next(iter(self.tiles)))
        if z == self.zoom:
            self.refresh()

    # ---------- ratón y teclas ----------

    def mousePressEvent(self, event):
        key = self.key_at(event.position())
        if key == "map" and event.button() == Qt.LeftButton:
            self._drag = (event.position(), tiles.project(self.lat, self.lng, self.zoom))
            self.setCursor(Qt.ClosedHandCursor)
            return
        super().mousePressEvent(event)
        event.accept()  # la ventana tapa lo de detrás: sus clics no llegan al escritorio

    def mouseMoveEvent(self, event):
        if self._drag is not None:
            start, (x, y) = self._drag
            away = event.position() - start
            self.move_to(x - away.x(), y - away.y())
            return
        super().mouseMoveEvent(event)
        if self.hover == "map":
            self.setCursor(Qt.OpenHandCursor)

    def mouseReleaseEvent(self, event):
        if self._drag is not None:
            self._drag = None
            self.setCursor(Qt.OpenHandCursor)
            return
        super().mouseReleaseEvent(event)
        event.accept()

    def mouseDoubleClickEvent(self, event):
        if self.key_at(event.position()) == "map":
            self.zoom_by(1, event.position())
        event.accept()

    def _set_hover(self, key):
        if key == "map" or (self.hover == "map" and not key):
            self.hover = key  # el mapa no cambia al pasar por encima: no hace falta volver a pintarlo
            self.setToolTip("")
            return
        super()._set_hover(key)

    def wheel(self, key, steps):
        return False

    def wheelEvent(self, event):
        if self.map_rect().contains(event.position()):
            steps = event.angleDelta().y()
            if steps:
                self.zoom_by(1 if steps > 0 else -1, event.position())
            event.accept()
            return
        super().wheelEvent(event)

    def handle_key(self, event):
        if not self.isVisible():
            return False
        if event.key() == Qt.Key_Escape:
            return self.close_map()
        if event.text() in ("+", "-"):
            self.zoom_by(1 if event.text() == "+" else -1)
            return True
        return False

    def use(self, key):
        kind, _, name = key.partition(":")
        if kind == "close":
            self.close_map()
        elif kind == "in":
            self.zoom_by(1)
        elif kind == "out":
            self.zoom_by(-1)
        elif kind == "fit":
            self.member = ""
            self.fit()
        elif kind == "row":
            self.center_on(self.threads[int(name)]["member_id"])
        elif kind == "google":
            self._open_url(google_url(self.places[name]))

    # ---------- pintura ----------

    def _beat(self):
        if self.isVisible():
            for _id, _name, place in self.shown():
                at = self.spot(place)
                self.update(QRectF(at.x() - 30 * self.k, at.y() - 30 * self.k, 60 * self.k, 60 * self.k).toAlignedRect())

    def paintEvent(self, event):
        super().paintEvent(event)
        p = QPainter(self)  # el latido de cada persona, encima de lo guardado
        p.setRenderHint(QPainter.Antialiasing)
        p.setClipRect(self.map_rect())
        share = time.monotonic() % 1.8 / 1.8
        p.setBrush(Qt.NoBrush)
        for _id, _name, place in self.shown():
            r = (8 + 20 * share) * self.k
            p.setPen(hud.tint(self.theme.gold, round(200 * (1 - share))))
            p.drawEllipse(self.spot(place), r, r)
        p.end()

    def draw(self, kit):
        k, p = kit.k, kit.p
        full = QRectF(self.rect())
        p.setPen(Qt.NoPen)
        p.setBrush(QColor(*SEA, 246))
        p.drawRect(full.adjusted(2, 2, -2, -5 * k))
        kit.frame(full, "Mapa familiar")
        close = QRectF(full.right() - 34 * k, 22 * k, 24 * k, 24 * k)
        side = QRectF(self.map_rect().right() + 10 * k, 50 * k, self.side_wide() - 14 * k, full.height() - 66 * k)
        self._draw_map(kit)
        kit.glyph(glyphs.cross, close.adjusted(6 * k, 6 * k, -6 * k, -6 * k), "ink" if self.hit(close, "close") else "blue_pale")
        self._draw_side(kit, side)

    def _draw_map(self, kit):
        k, p, area = kit.k, kit.p, self.map_rect()
        self.hit(area, "map")
        p.save()
        p.setClipRect(area)
        p.fillRect(area, QColor(*SEA))
        for x, y, left, top in tiles.cover(self.lat, self.lng, self.zoom, area.width(), area.height()):
            where = QRectF(area.x() + left, area.y() + top, tiles.SIDE, tiles.SIDE)
            pix = self.tiles.get((self.zoom, x, y))
            if pix is not None:
                p.drawPixmap(where, pix, QRectF(pix.rect()))
                continue
            self.store.ask(self.zoom, x, y)
            wide = self.tiles.get((self.zoom - 1, x // 2, y // 2))  # mientras llega, el cuadro de antes, ampliado
            if wide is not None:
                half = tiles.SIDE / 2
                p.drawPixmap(where, wide, QRectF((x % 2) * half, (y % 2) * half, half, half))
        for ident, name, place in self.shown():
            self._draw_marker(kit, area, ident, name, place)
        p.restore()
        kit.pen("gold", 1.0, 170)
        p.drawRect(area)
        size = 28 * k
        for i, (key, glyph) in enumerate((("in", glyphs.plus), ("out", _minus), ("fit", pin))):
            box = QRectF(area.x() + 10 * k, area.y() + 10 * k + i * (size + 5 * k), size, size)
            kit.fill("hud_edge", 205)
            p.drawPolygon(kit.cut(box))
            kit.button(box, "", self.hit(box, key), glyph)
        credit = "© OpenStreetMap"
        wide = kit.width(credit, 10.5) + 12 * k
        box = QRectF(area.right() - wide, area.bottom() - 18 * k, wide, 18 * k)
        kit.fill("hud_edge", 190)
        p.drawRect(box)
        kit.text(box, credit, 10.5, "blue_pale", Qt.AlignCenter)

    def _draw_marker(self, kit, area, ident, name, place):
        k, p, at = kit.k, kit.p, self.spot(place)
        if not area.adjusted(-60 * k, -60 * k, 60 * k, 60 * k).contains(at):
            return
        margin = (place.get("accuracy") or 0) / tiles.meters_per_pixel(place["lat"], self.zoom)
        if 6 * k < margin < area.width():  # el margen de error
            kit.fill("gold", 26)
            p.drawEllipse(at, margin, margin)
            kit.pen("gold", 1.0, 120)
            p.drawEllipse(at, margin, margin)
        chosen = ident == self.member
        kit.fill("blue_pale" if chosen else "gold")
        p.drawEllipse(at, 5.5 * k, 5.5 * k)
        kit.pen("ink", 1.6)
        p.drawEllipse(at, 7.5 * k, 7.5 * k)
        wide = kit.width(name, 12.5, bold=True) + 18 * k
        tag = QRectF(at.x() - wide / 2, at.y() - 38 * k, wide, 21 * k)
        kit.fill("hud_edge", 225)
        p.drawPolygon(kit.cut(tag, 5))
        kit.pen("ink" if chosen else "gold", 1.2)
        p.drawPolygon(kit.cut(tag, 5))
        p.drawLine(QPointF(at.x(), tag.bottom()), QPointF(at.x(), at.y() - 8 * k))
        kit.text(tag, name, 12.5, "ink", Qt.AlignCenter, bold=True)

    def _draw_side(self, kit, area):
        k = kit.k
        kit.text(QRectF(area.x(), area.y(), area.width(), 20 * k), fonts.upper("Personas"), 12, "accent_text", bold=True)
        rows = area.adjusted(0, 26 * k, 0, 0)
        if not self.threads:
            kit.paragraph(rows, "Aún no hay familiares.", 12.5, "dim")
            return
        self.draw_rows(kit, rows, len(self.threads), ROW_H * k, lambda i, rect, state: self._draw_person(kit, i, rect, state))

    def _draw_person(self, kit, i, rect, state):
        k, thread = kit.k, self.threads[i]
        place = self.places.get(thread["member_id"])
        here = has_place(place)
        kit.row(rect.adjusted(0, 1 * k, 0, -3 * k), "on" if here and thread["member_id"] == self.member else (state if here else ""))
        kit.glyph(pin, QRectF(rect.x() + 9 * k, rect.y() + 9 * k, 16 * k, 18 * k), "gold" if here else "dim")
        left = rect.x() + 34 * k
        wide = rect.right() - left - 5 * k
        kit.text(QRectF(left, rect.y() + 5 * k, wide, 18 * k), thread.get("username") or "Familiar", 14, "ink" if here else "dim",
                 bold=True)
        text = place_text(place)
        head, _, rest = text.partition(" · ")
        kit.text(QRectF(left, rect.y() + 22 * k, wide, 15 * k), head, 11.5, "warn" if text.startswith("sin señal") else "blue_pale")
        kit.text(QRectF(left, rect.y() + 37 * k, wide, 15 * k), rest, 11, "accent_text")
        if here:
            label = "Google Maps"
            room = kit.width(label, 10.5) + 4 * k
            box = QRectF(rect.right() - room - 4 * k, rect.y() + 5 * k, room, 17 * k)
            over = self.hit(box, f"google:{thread['member_id']}")
            kit.text(box, label, 10.5, "ink" if over else "gold", Qt.AlignRight | Qt.AlignVCenter)


def _minus(p, box):
    y = box.center().y()
    p.drawPolyline(QPolygonF([QPointF(box.x() + box.width() * 0.2, y), QPointF(box.right() - box.width() * 0.2, y)]))

