"""El chat con la familia (abajo a la derecha; ver docs/design/designSystem.md, «Familia»): el mismo que tienen en HERA y en el
móvil (kyora/family/service.py).

- La lista enseña a cada familiar con lo que falta por leer, su último mensaje y dónde está.
- Un clic abre su conversación: abajo se escribe (Enter manda) y el clip adjunta un archivo; también se puede soltar encima.
- El botón «Mapa» abre el mapa grande del centro (familyMap.py) con los que comparten su ubicación.

Los avisos del servicio llegan por `on_event`.
"""
import datetime

from PySide6.QtCore import QRect, QRectF, Qt, Signal
from PySide6.QtGui import QFontMetricsF, QPixmap, QPolygonF
from PySide6.QtWidgets import QFileDialog, QLineEdit

from kyora.family.service import preview
from kyora.ui import fonts, glyphs, hud
from kyora.ui.deskCore import Focus
from kyora.ui.hudPanel import HudPanel
from kyora.ui.musicPanel import plane
from kyora.ui.serverView import local_paths, when_text

ROW_H = 46
QUIET_S = 180  # el teléfono avisa cada minuto: tres sin saber nada es que se apagó o se quedó sin red
PHOTOS = 12  # las fotos más nuevas de la conversación que se bajan solas


# ---------------------------------------------------------------- textos

def moment(stamp):
    """Un instante de Supabase, o None."""
    try:
        return datetime.datetime.fromisoformat(str(stamp))
    except (ValueError, TypeError):
        return None


def ago(seconds):
    seconds = max(int(seconds), 0)
    if seconds < 60:
        return f"hace {seconds} s"
    if seconds < 3600:
        return f"hace {seconds // 60} min"
    if seconds < 86_400:
        return f"hace {seconds // 3600} h"
    return f"hace {seconds // 86_400} d"


def has_place(place):
    return bool(place and place.get("sharing") and place.get("lat") is not None and place.get("lng") is not None)


def place_text(place, now=None):
    """Dónde está alguien, con las mismas palabras que el móvil: «hace 20 s · ±12 m · batería 80 %», «sin señal hace 8 min…» o
    que no comparte."""
    if not place or not place.get("sharing"):
        return "no comparte su ubicación"
    if not has_place(place):
        return "esperando la primera posición"
    now = now or datetime.datetime.now(datetime.UTC)
    seen = moment(place.get("updated_at")) or now
    quiet = (now - seen).total_seconds()
    head = f"sin señal {ago(quiet)}" if quiet >= QUIET_S else ago(
        (now - (moment(place.get("recorded_at")) or seen)).total_seconds())
    parts = [head]
    if place.get("accuracy") is not None:
        parts.append(f"±{round(place['accuracy'])} m")
    if place.get("battery") is not None:
        parts.append(f"batería {place['battery']} %")
    return " · ".join(parts)


def pin(p, box):
    """Una chincheta de mapa."""
    p.drawArc(QRectF(box.x() + box.width() * 0.18, box.y(), box.width() * 0.64, box.width() * 0.64), -30 * 16, 240 * 16)
    x, y, w, h = box.x(), box.y(), box.width(), box.height()
    p.drawPolyline(QPolygonF([QRectF(x + w * 0.22, y + h * 0.48, 0, 0).topLeft(), QRectF(x + w * 0.5, y + h, 0, 0).topLeft(),
                              QRectF(x + w * 0.78, y + h * 0.48, 0, 0).topLeft()]))
    p.drawEllipse(QRectF(x + w * 0.4, y + h * 0.22, w * 0.2, w * 0.2))


def clip(p, box):
    """Un clip: adjuntar."""
    w, h = box.width(), box.height()
    p.save()
    p.translate(box.center())
    p.rotate(35)
    p.drawRoundedRect(QRectF(-w * 0.2, -h * 0.48, w * 0.4, h * 0.92), w * 0.2, w * 0.2)
    p.drawLine(QRectF(0, -h * 0.2, 0, 0).topLeft(), QRectF(0, h * 0.24, 0, 0).topLeft())
    p.restore()


# ---------------------------------------------------------------- el panel

class FamilyPanel(HudPanel):
    BOX = "family"
    TITLE = "Familia"
    DROPS = True
    notify = Signal(str)
    people_changed = Signal(object, object)  # (hilos, ubicaciones): el mapa los sigue

    def __init__(self, theme, parent, call, open_map=lambda member="": None, launch=lambda path: None,
                 in_sight=lambda: False, step_back=lambda: None):
        """`call(acción, **datos)`: el núcleo; `open_map(familiar)`: abre el mapa del centro; `launch(ruta)`: abre un archivo;
        `in_sight()`: ¿está el escritorio delante?; `step_back()`: lo manda detrás antes de un diálogo."""
        super().__init__(theme, parent)
        self.setAcceptDrops(self.DROPS)
        self._call, self._open_map, self._launch = call, open_map, launch
        self._in_sight, self._step_back = in_sight, step_back
        self.threads, self.places, self.error = None, {}, ""  # None: aún no llegan
        self.member = ""  # la conversación abierta
        self.messages = {}  # {familiar: [mensajes]}
        self.pending = []  # lo que se mandó y aún no llega
        self.files = {}  # {id del mensaje: ruta en la PC}
        self._asked, self._open_after, self._thumbs = set(), set(), {}
        self.note, self._stick, self._dragging = "", True, False
        self.field = QLineEdit(self)
        self.field.setPlaceholderText("Escribe un mensaje…")
        self.field.setMaxLength(4000)
        self.field.returnPressed.connect(self.send_text)
        self.field.hide()
        self._style()

    # ---------- sitio ----------

    def _style(self):
        t, k = self.theme, self.k
        self.field.setFont(fonts.text(t, max(round(13 * k), 9)))
        self.field.setStyleSheet(
            f"QLineEdit {{ background: {hud.css(hud.tint(t.gold, 26))}; color: {t.ink}; border: 1px solid"
            f" {hud.css(hud.tint(t.gold, 150))}; padding: 0 {round(8 * k)}px; selection-background-color: {t.gold}; }}"
            f"QLineEdit:focus {{ border: 1px solid {t.gold}; }}")

    def arrange(self):
        k = self.k
        high, side = 28 * k, 30 * k
        left, bottom = 13 * k, self.height() - 19 * k
        self.field.setGeometry(QRect(round(left + side + 4 * k), round(bottom - high), round(self.width() - 2 * left - 2 * side - 8 * k),
                                     round(high)))
        self._style()

    def retheme(self, theme):
        super().retheme(theme)
        self._style()

    # ---------- lo que sabe ----------

    def set_on(self, on):
        if super().set_on(on):
            self._call("family.refresh") if on else self.leave()

    def thread(self, member=None):
        member = member or self.member
        return next((t for t in self.threads or [] if t["member_id"] == member), None)

    def name(self, member=None):
        return (self.thread(member) or {}).get("username") or "Familiar"

    def unread(self):
        return sum(int(row.get("unread") or 0) for row in self.threads or [])

    def on_event(self, event):
        kind = event.get("kind")
        if kind == "threads":
            self.error = event.get("error") or ""
            if event.get("threads") is not None:
                self.threads, self.places = event["threads"], event.get("locations") or {}
                self.people_changed.emit(self.threads, self.places)
            elif self.threads is None:
                self.threads = []
            self._look()
        elif kind == "messages":
            if event.get("messages") is None:
                self.note = event.get("error") or ""
            else:
                self.messages[event["member"]] = event["messages"]
                here = {m["id"] for m in event["messages"]}
                self.pending = [m for m in self.pending if m["id"] not in here]
                self._ask_photos(event["messages"])
                if event.get("unread") and event["member"] == self.member and self._in_sight():
                    self._call("family.read", member=self.member)
        elif kind == "incoming":
            if not (self._in_sight() and self.member == event["member"]):
                self.notify.emit(f"{event['username']}: {event['text'][:90]}")
        elif kind == "sent":
            self.pending = [m for m in self.pending if m["id"] != event["id"]]
            thread = self.messages.setdefault(event["message"].get("member_id", ""), [])
            if all(m["id"] != event["id"] for m in thread):
                thread.append(event["message"])
        elif kind == "failed":
            for message in self.pending:
                if message["id"] == event["id"]:
                    message.update(pending=False, failed=event["error"])
            self.note = event["error"]
        elif kind == "file":
            self.files[event["id"]] = event["path"]
            if event["id"] in self._open_after:
                self._open_after.discard(event["id"])
                self._launch(event["path"])
        elif kind == "file_failed":
            self._open_after.discard(event["id"])
            self.note = event["error"]
        else:
            return
        self.refresh()

    def _ask_photos(self, messages):
        """Las fotos más nuevas se bajan solas; el resto, al tocarlas."""
        for message in [m for m in messages if self.is_photo(m)][-PHOTOS:]:
            if message["id"] not in self.files and message["id"] not in self._asked:
                self._asked.add(message["id"])
                self._call("family.file", id=message["id"], path=message["file_path"], name=message.get("file_name") or "")

    @staticmethod
    def is_photo(message):
        return bool(message.get("file_name")) and (message.get("mime_type") or "").startswith("image/")

    def shown_messages(self):
        return [*self.messages.get(self.member, []), *(m for m in self.pending if m["member_id"] == self.member)]

    # ---------- lo que hace ----------

    def pinned(self):
        return bool(self.member)

    def _look(self):
        if not self.member:
            return
        place = place_text(self.places.get(self.member)).split(" · ")
        self.look(Focus("family", self.name(), tuple(place[:2])))

    def open_thread(self, member):
        self.member, self._stick, self.note = member, True, ""
        self.field.clear()
        self.field.show()
        result = self._call("family.open", member=member)
        if not result.get("ok"):
            self.note = (result.get("error") or {}).get("message") or ""
        self._look()
        self.refresh()

    def leave(self):
        """Vuelve a la lista."""
        if not self.member:
            return False
        self.member, self.offset, self.note = "", 0.0, ""
        self.field.hide()
        self._call("family.close")
        self.look(None)
        self.refresh()
        return True

    def clear_selection(self):
        return False  # un clic en vacío no cierra la conversación: se cierra con su flecha o Esc

    def handle_key(self, event):
        return event.key() == Qt.Key_Escape and self.leave()

    def send_text(self):
        text = self.field.text().strip()
        if text and self._send(body=text):
            self.field.clear()

    def _send(self, **data):
        result = self._call("family.send", member=self.member, **data)
        if result.get("ok"):
            message = result["data"]
            if message.get("local"):
                self.files[message["id"]] = message["local"]
            self.pending.append(message)
            self._stick, self.note = True, ""
        else:
            self.note = (result.get("error") or {}).get("message") or "No se pudo mandar"
        self.refresh()
        return result.get("ok")

    def attach(self):
        self._step_back()
        paths, _ = QFileDialog.getOpenFileNames(None, f"Enviar a {self.name()}")
        for path in paths:
            self._send(path=path)

    def tip(self, key):
        return {"map": "Ver en el mapa a los que comparten su ubicación", "back": "Volver a la lista", "attach": "Adjuntar un archivo",
                "send": "Enviar"}.get(key, "")

    def use(self, key):
        kind, _, index = key.partition(":")
        if kind == "row":
            self.open_thread(self.threads[int(index)]["member_id"])
        elif kind == "map":
            self._open_map(self.member)
        elif kind == "back":
            self.leave()
        elif kind == "send":
            self.send_text()
        elif kind == "attach":
            self.attach()
        elif kind == "message":
            message = next((m for m in self.shown_messages() if m["id"] == index), None)
            if message is None:
                return
            if message.get("failed"):
                message.update(pending=True, failed="")
                self._call("family.retry", id=message["id"])
                self.refresh()
            elif message.get("file_name"):
                self._open_file(message)

    def _open_file(self, message):
        path = self.files.get(message["id"])
        if path:
            self._launch(path)
        elif message.get("file_path"):
            self._open_after.add(message["id"])
            self._call("family.file", id=message["id"], path=message["file_path"], name=message.get("file_name") or "", open=True)
            self.note = "Bajando el archivo…"
            self.refresh()

    # ---------- soltar archivos ----------

    def _set_dragging(self, on):
        if on != self._dragging:
            self._dragging = on
            self.refresh()

    def dragEnterEvent(self, event):
        if event.mimeData().hasUrls() and self.member:
            event.acceptProposedAction()
            self._set_dragging(True)

    def dragLeaveEvent(self, _):
        self._set_dragging(False)

    def dropEvent(self, event):
        self._set_dragging(False)
        for path in local_paths(event.mimeData()):
            self._send(path=path)
        event.acceptProposedAction()

    def wheelEvent(self, event):
        self._stick = False
        super().wheelEvent(event)
        self._stick = self.offset >= self._rows_tall - self._rows_area.height() - 2

    # ---------- pintura ----------

    def draw(self, kit):
        k, unread = kit.k, self.unread()
        note = f"{unread} sin leer" if unread else ""
        room = kit.frame(QRectF(self.rect()), "Familia", note)
        head = QRectF(room.x(), room.y(), room.width(), 28 * k)
        wide = kit.width("Mapa", 11.5) + 36 * k
        box = QRectF(head.right() - wide, head.y(), wide, 26 * k)
        kit.button(box, "Mapa", self.hit(box, "map"), pin)
        head.setRight(box.x() - 8 * k)
        area = QRectF(room.x(), head.bottom() + 5 * k, room.width(), room.bottom() - head.bottom() - 5 * k)
        if self.member:
            self._draw_thread(kit, head, area)
        else:
            self._draw_people(kit, head, area)

    def _draw_people(self, kit, head, area):
        k = kit.k
        sharing = sum(has_place(p) for p in self.places.values())
        text = f"{sharing} comparte{'n' if sharing != 1 else ''} su ubicación" if sharing else "Nadie comparte su ubicación"
        kit.text(head, text if self.threads else "Tu familia en HERA", 12, "accent_text")
        if not self.threads:
            text = self.error or ("Conectando con tu familia…" if self.threads is None else
                                  "Aún no hay familiares: crea sus cuentas en Kyora, en el móvil.")
            kit.paragraph(area.adjusted(0, 14 * k, 0, 0), text, 12.5, "warn" if self.error else "dim", Qt.AlignHCenter | Qt.AlignTop)
            return
        if self.error:
            kit.text(QRectF(area.x(), area.bottom() - 16 * k, area.width(), 16 * k), self.error, 11, "warn")
            area.setBottom(area.bottom() - 18 * k)
        self.draw_rows(kit, area, len(self.threads), ROW_H * k,
                       lambda i, rect, state: self._draw_person(kit, self.threads[i], rect, state))

    def _draw_person(self, kit, thread, rect, state):
        k = kit.k
        kit.row(rect.adjusted(0, 1 * k, 0, -1 * k), state)
        place, unread = self.places.get(thread["member_id"]), int(thread.get("unread") or 0)
        side = 30 * k
        ring = QRectF(rect.x() + 7 * k, rect.center().y() - side / 2, side, side)
        kit.fill("gold", 36)
        kit.p.drawEllipse(ring)
        kit.pen("gold" if has_place(place) else "blue_deep", 1.6)
        kit.p.drawEllipse(ring)
        name = thread.get("username") or "Familiar"
        kit.text(ring, fonts.upper(name[:1]), 15, "ink", Qt.AlignCenter, bold=True)
        left, right = ring.right() + 9 * k, rect.right() - 6 * k
        last = thread.get("last") or {}
        when = when_text(last.get("created_at")) if last else ""
        room = kit.width(when, 10.5) + 6 * k
        kit.text(QRectF(right - room, rect.y() + 5 * k, room, 17 * k), when, 10.5, "dim", Qt.AlignRight | Qt.AlignVCenter)
        kit.text(QRectF(left, rect.y() + 5 * k, right - room - left, 17 * k), name, 13.5, "ink", bold=True)
        line = preview(last) if last else place_text(place)
        if last and last.get("sender_id") != thread["member_id"]:
            line = f"Tú: {line}"
        count = 20 * k if unread else 0
        kit.text(QRectF(left, rect.y() + 23 * k, right - count - left - 5 * k, 16 * k), line, 12, "blue_pale" if unread else "dim")
        if unread:
            badge = QRectF(right - count, rect.y() + 23 * k, count, 16 * k)
            kit.fill("gold")
            kit.p.drawPolygon(kit.cut(badge, 4))
            kit.text(badge, str(min(unread, 99)), 11, "on_accent", Qt.AlignCenter, bold=True)

    def _draw_thread(self, kit, head, area):
        k = kit.k
        back = QRectF(head.x(), head.y(), 26 * k, 26 * k)
        state = self.hit(back, "back")
        kit.button(back, "", state, lambda p, b: glyphs.arrow(p, b, "left"))
        left = back.right() + 8 * k
        kit.text(QRectF(left, head.y() - 2 * k, head.right() - left, 17 * k), self.name(), 14, "ink", bold=True)
        kit.text(QRectF(left, head.y() + 13 * k, head.right() - left, 15 * k), place_text(self.places.get(self.member)), 10.5,
                 "accent_text")
        line = QRectF(self.field.geometry())
        side = 28 * k
        clip_box = QRectF(area.x() - 1 * k, line.y(), side, line.height())
        kit.button(clip_box, "", self.hit(clip_box, "attach"), clip)
        send = QRectF(line.right() + 5 * k, line.y(), side, line.height())
        kit.button(send, "", self.hit(send, "send") or "on", plane)
        area = QRectF(area.x(), area.y(), area.width(), line.y() - area.y() - 6 * k)
        if self.note:
            kit.text(QRectF(area.x(), area.bottom() - 15 * k, area.width(), 15 * k), self.note, 11, "warn")
            area.setBottom(area.bottom() - 17 * k)
        self._draw_messages(kit, area)
        if self._dragging:
            kit.fill("gold", 54)
            kit.p.drawRect(area)
            kit.text(area, f"Suelta para enviar a {self.name()}", 14, "ink", Qt.AlignCenter, bold=True)

    def _bubbles(self, kit, width):
        """[(mensaje, ancho, alto, alto de la foto)] de la conversación."""
        k, out = kit.k, []
        metrics = QFontMetricsF(kit.font(13))
        most = width * 0.8 - 18 * k
        for message in self.shown_messages():
            wide, high, photo = 0.0, 0.0, 0.0
            if message.get("body"):
                box = metrics.boundingRect(QRectF(0, 0, most, 1e6), Qt.TextWordWrap, message["body"])
                wide, high = box.width() + 1, box.height()
            if self.is_photo(message):
                pix = self._thumb(message, round(min(most, 170 * k)), round(120 * k))
                photo = (pix.height() / pix.devicePixelRatio() if pix is not None else 40 * k) + 4 * k
                wide = max(wide, pix.width() / pix.devicePixelRatio() if pix is not None else 120 * k)
            elif message.get("file_name"):
                photo = 24 * k
                wide = max(wide, min(kit.width(message["file_name"], 12.5) + 26 * k, most))
            wide = max(wide, kit.width(self._stamp(message), 9.5) + 2 * k)
            out.append((message, wide + 18 * k, high + photo + 24 * k, photo))
        return out

    @staticmethod
    def _stamp(message):
        if message.get("failed"):
            return "No llegó · toca para reintentar"
        if message.get("pending"):
            return "Enviando…"
        return when_text(message.get("created_at"))

    def _thumb(self, message, wide, high):
        path = self.files.get(message["id"])
        if not path:
            return None
        dpr = self.devicePixelRatioF()
        key = (path, wide, high, dpr)
        if key not in self._thumbs:
            pix = QPixmap(path)
            if not pix.isNull():
                pix = pix.scaled(round(wide * dpr), round(high * dpr), Qt.KeepAspectRatio, Qt.SmoothTransformation)
                pix.setDevicePixelRatio(dpr)
            self._thumbs[key] = None if pix.isNull() else pix
        return self._thumbs[key]

    def _draw_messages(self, kit, area):
        k, p = kit.k, kit.p
        bubbles, gap = self._bubbles(kit, area.width()), 5 * k
        if not bubbles:
            kit.text(QRectF(area.x(), area.y() + 14 * k, area.width(), 20 * k),
                     "Cargando…" if self.member not in self.messages else "Aún no hay mensajes: escribe el primero", 12.5, "dim",
                     Qt.AlignCenter)
        total = sum(high + gap for _m, _w, high, _p in bubbles)
        self._rows_area, self._rows_tall = QRectF(area), total
        most = max(total - area.height(), 0.0)
        self.offset = most if self._stick else max(0.0, min(self.offset, most))
        y = area.y() - self.offset + max(area.height() - total, 0.0)  # pocas: pegadas abajo, como en el móvil
        p.save()
        p.setClipRect(area)
        for message, wide, high, photo in bubbles:
            mine = message.get("sender_id") != self.member
            box = QRectF(area.right() - wide - 5 * k if mine else area.x(), y, wide, high)
            y += high + gap
            if box.bottom() < area.y() or box.y() > area.bottom():
                continue
            tone = "warn" if message.get("failed") else "gold"
            usable = message.get("failed") or message.get("file_name")
            over = usable and self.hit(box.intersected(area), f"message:{message['id']}")
            p.setBrush(kit.color(tone, (96 if over else 72) if mine else (44 if over else 20)))
            p.setPen(kit.color(tone, 190 if mine else 110))
            p.drawPolygon(kit.cut(box, 5))
            inner = box.adjusted(9 * k, 5 * k, -9 * k, -5 * k)
            if self.is_photo(message):
                pix = self._thumb(message, round(min(area.width() * 0.8 - 18 * k, 170 * k)), round(120 * k))
                if pix is not None:
                    p.drawPixmap(inner.topLeft(), pix)
                else:
                    kit.glyph(glyphs.picture, QRectF(inner.x(), inner.y() + 8 * k, 20 * k, 20 * k), "ink")
                    kit.text(QRectF(inner.x() + 28 * k, inner.y(), inner.width() - 28 * k, 36 * k), "Bajando foto…", 12, "blue_pale")
            elif message.get("file_name"):
                kit.glyph(glyphs.copy, QRectF(inner.x(), inner.y() + 2 * k, 15 * k, 15 * k), "ink")
                kit.text(QRectF(inner.x() + 22 * k, inner.y(), inner.width() - 22 * k, 19 * k), message["file_name"], 12.5, "ink",
                         elide=Qt.ElideMiddle)
            if message.get("body"):
                kit.paragraph(QRectF(inner.x(), inner.y() + photo, inner.width() + 1, inner.height() - photo), message["body"], 13)
            kit.text(QRectF(inner.x(), inner.bottom() - 11 * k, inner.width(), 13 * k), self._stamp(message), 9.5,
                     "warn" if message.get("failed") else "accent_text", Qt.AlignRight | Qt.AlignVCenter)
        p.restore()
        if most > 1:
            share = area.height() / total
            kit.fill("gold", 235)
            p.drawRect(QRectF(area.right() - 2.6 * k, area.y() + self.offset / total * area.height(), 2.6 * k,
                              max(area.height() * share, 14 * k)))
