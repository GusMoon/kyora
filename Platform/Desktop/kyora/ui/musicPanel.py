"""La música en el escritorio (arriba a la derecha; ver docs/design/designSystem.md, «Música»): tus listas de YouTube, sus
canciones y lo que suena.

- «Listas» enseña tus listas; al elegir una salen sus canciones y queda recordada para la próxima vez.
- Un clic en una canción la reproduce (y detrás, las siguientes). El avión de papel la **envía**: pregunta a quién ahí mismo.
- Abajo, lo que suena: su barra, anterior, pausa y siguiente.

Reproduce y manda con el reproductor de la ventana de Música (musicpage.py): lo que suena es uno solo. Las respuestas del
núcleo (`music.*`) llegan por `on_result`.
"""
from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import QPolygonF

from kyora.ui import glyphs
from kyora.ui.deskCore import Focus
from kyora.ui.hudPanel import HudPanel

ROW_H, LIST_H = 29, 32
ME = {"id": None, "name": "Yo", "me": True}
SEND_STATES = {"queued": "en cola", "doing": "bajando", "sending": "enviando", "done": "enviada", "error": "falló"}


def time_text(seconds):
    """«3:05»; vacío si no se sabe."""
    if not seconds:
        return ""
    minutes, rest = divmod(int(seconds), 60)
    hours, minutes = divmod(minutes, 60)
    return f"{hours}:{minutes:02d}:{rest:02d}" if hours else f"{minutes}:{rest:02d}"


def plane(p, box):
    """Un avión de papel: enviar."""
    def at(fx, fy):
        return QPointF(box.x() + box.width() * fx, box.y() + box.height() * fy)

    p.drawPolygon(QPolygonF([at(0.06, 0.46), at(0.94, 0.08), at(0.62, 0.92), at(0.44, 0.58)]))
    p.drawLine(at(0.44, 0.58), at(0.94, 0.08))


def previous(p, box):
    p.save()
    p.translate(box.center().x() * 2, 0)
    p.scale(-1, 1)
    glyphs.skip_next(p, box)
    p.restore()


class MusicPanel(HudPanel):
    BOX = "music"
    TITLE = "Música"

    def __init__(self, theme, parent, invoke, player, act, remember=lambda playlist: None, playlist=None):
        """`invoke(acción, **datos)`: el núcleo; `player`: la página de Música (reproduce y manda); `act(clave)`: abre su
        ventana; `remember(lista)`: la guarda para la próxima vez; `playlist`: la guardada ({id, title})."""
        super().__init__(theme, parent)
        self._invoke, self.player, self._act, self._remember = invoke, player, act, remember
        self.playlist = dict(playlist) if playlist and playlist.get("id") else None
        self.playlists, self.songs, self.people = None, None, None  # None: aún no llegan
        self.mode = "songs" if self.playlist else "lists"
        self.asking = None  # la canción que se está mandando
        self.now, self.position, self.length = None, 0, 0  # lo que suena
        self.note, self.warn = "", False
        player.playing_changed.connect(self._playing)
        player.progress_changed.connect(self._moved)

    # ---------- pedir ----------

    def load(self):
        """Lo primero: las canciones de la lista recordada y tus listas."""
        if not self.on:
            return
        if self.playlist:
            self._invoke("music.songs", playlist=self.playlist["id"])
        else:
            self._invoke("music.playlists")

    def set_on(self, on):
        if super().set_on(on):
            self.load()

    def say(self, text, warn=False):
        self.note, self.warn = text, warn
        self.refresh()

    # ---------- lo que llega ----------

    def on_result(self, result):
        kind = result.get("kind")
        if kind == "playlists":
            self.playlists = list(result.get("playlists") or [])
        elif kind == "songs" and self.playlist and result.get("playlist") == self.playlist["id"]:
            self.songs = [dict(s) for s in result.get("songs") or []]
        elif kind == "recipients":
            self.people = list(result.get("recipients") or []) or [ME]
        elif kind == "progress":
            for song in self.songs or []:
                if song["id"] == result.get("id"):
                    song.update(state=result.get("state"), percent=result.get("percent", 0))
        elif kind == "sync":
            title, to = result.get("title") or "la canción", result.get("to") or "Yo"
            if result.get("state") == "synced":
                self.note, self.warn = f"«{title}» enviada a {'tu móvil' if to == 'Yo' else to}", False
            elif result.get("state") == "uploading":
                self.note, self.warn = f"Enviando «{title}»…", False
            else:
                self.note, self.warn = result.get("message") or "No se pudo mandar", True
        elif kind == "error":
            where = result.get("where")
            if where == "recipients":
                self.people = [ME]
            elif where == "playlists" and self.playlists is None:
                self.playlists = []
            elif where == "songs" and self.songs is None:
                self.songs = []
            self.note, self.warn = result.get("error") or "Algo falló con la música", True
        else:
            return
        self.refresh()

    def _playing(self, now):
        self.now = now
        if now is None:
            self.position = self.length = 0
        self.look(Focus("music", now["title"], ("Suena ahora" if now["playing"] else "En pausa", (self.playlist or {}).get("title", "")))
                  if now else None)
        self.refresh()

    def pinned(self):
        return bool(self.now)

    def _moved(self, position, length):
        if (position // 1000, length) != (self.position // 1000, self.length):  # un repintado por segundo basta
            self.position, self.length = position, length
            self.refresh()

    # ---------- lo que hace ----------

    def tip(self, key):
        kind, _, index = key.partition(":")
        if kind == "row" and self.mode == "songs" and self.songs:
            return self.songs[int(index)]["title"]
        return {"send": "Enviar esta canción", "lists": "Ver tus listas", "page": "Abrir la ventana de Música",
                "prev": "Anterior", "toggle": "Reproducir o pausar", "next": "Siguiente", "back": "Volver"}.get(kind, "")

    def show_mode(self, mode):
        self.mode, self.offset = mode, 0.0
        self.refresh()

    def use(self, key):
        kind, _, index = key.partition(":")
        if kind == "row":
            self._use_row(int(index))
        elif kind == "send":
            self.asking = self.songs[int(index)]
            self.people = None
            self._invoke("music.recipients")
            self.show_mode("people")
        elif kind == "lists":
            self._invoke("music.playlists")
            self.show_mode("lists")
        elif kind == "back":
            self.asking = None
            self.show_mode("songs" if self.playlist else "lists")
        elif kind == "page":
            self._act("open:music")
        elif kind == "prev":
            self.player.previous_track()
        elif kind == "next":
            self.player.next_track()
        elif kind == "toggle":
            self.player.toggle_playback()

    def _use_row(self, index):
        if self.mode == "lists":
            chosen = self.playlists[index]
            self.playlist, self.songs = {"id": chosen["id"], "title": chosen["title"]}, None
            self.note = ""
            self._remember(self.playlist)
            self._invoke("music.songs", playlist=chosen["id"])
            self.show_mode("songs")
        elif self.mode == "people":
            person, song = self.people[index], self.asking
            self.asking = None
            self.player.send(self.playlist["id"], [song["id"]], person)
            self.note, self.warn = f"Enviando «{song['title']}» a {'tu móvil' if person.get('me') else person['name']}…", False
            self.show_mode("songs")
        else:
            self.player.play_queue(self.playlist["id"], self.songs, index)

    # ---------- pintura ----------

    def draw(self, kit):
        k = kit.k
        room = kit.frame(QRectF(self.rect()), "Música", "YouTube")
        foot = 58 * k if self.now else 0.0
        if self.now:
            self._draw_player(kit, QRectF(room.x(), room.bottom() - foot + 4 * k, room.width(), foot - 4 * k))
        note = 18 * k if self.note else 0.0
        if self.note:
            kit.text(QRectF(room.x(), room.bottom() - foot - note, room.width(), note), self.note, 11,
                     "warn" if self.warn else "accent_text")
        head = QRectF(room.x(), room.y(), room.width(), 26 * k)
        area = QRectF(room.x(), head.bottom() + 6 * k, room.width(), room.height() - head.height() - 6 * k - foot - note)
        {"lists": self._draw_lists, "songs": self._draw_songs, "people": self._draw_people}[self.mode](kit, head, area)

    def _head(self, kit, head, title, key, label, glyph=None):
        k = kit.k
        wide = kit.width(label, 11.5) + (38 if glyph else 20) * k
        box = QRectF(head.right() - wide, head.y(), wide, head.height())
        kit.button(box, label, self.hit(box, key), glyph)
        kit.text(QRectF(head.x(), head.y(), head.width() - wide - 8 * k, head.height()), title, 13.5, "blue_pale", bold=True)

    def _empty(self, kit, area, text):
        kit.paragraph(QRectF(area.x(), area.y() + 12 * kit.k, area.width(), area.height()), text, 12.5, "dim",
                      Qt.AlignHCenter | Qt.AlignTop)

    def _draw_lists(self, kit, head, area):
        k = kit.k
        if self.playlist:
            self._head(kit, head, "Tus listas", "back", "Volver")
        else:
            self._head(kit, head, "Tus listas", "page", "Abrir")
        if not self.playlists:
            self._empty(kit, area, "Cargando tus listas de YouTube…" if self.playlists is None else
                        "No hay listas a la vista. Pulsa Abrir para entrar en tu cuenta.")
            return

        def paint(i, rect, state):
            entry = self.playlists[i]
            kit.row(rect, "on" if self.playlist and entry["id"] == self.playlist["id"] else state)
            count = f"{entry['count']}" if entry.get("count") else ""
            kit.text(QRectF(rect.x() + 10 * k, rect.y(), rect.width() - 56 * k, rect.height()), entry["title"], 13, "ink")
            kit.text(rect.adjusted(0, 0, -6 * k, 0), count, 11.5, "accent_text", Qt.AlignRight | Qt.AlignVCenter)

        self.draw_rows(kit, area, len(self.playlists), LIST_H * k, paint)

    def _draw_songs(self, kit, head, area):
        k = kit.k
        self._head(kit, head, self.playlist.get("title") or "Lista", "lists", "Listas", glyphs.rows)
        if not self.songs:
            self._empty(kit, area, "Cargando canciones…" if self.songs is None else "Esta lista no tiene canciones a la vista")
            return
        sounding = (self.now or {}).get("id")
        self.draw_rows(kit, area, len(self.songs), ROW_H * k, lambda i, rect, state: self._draw_song(kit, i, rect, state, sounding))

    def _draw_song(self, kit, i, rect, state, sounding):
        k, song = kit.k, self.songs[i]
        on = song["id"] == sounding
        side = 13 * k
        send = QRectF(rect.right() - 27 * k, rect.y() + 1 * k, 25 * k, rect.height() - 2 * k)
        sending = self.hit(send, f"send:{i}")
        over = state or sending
        kit.row(rect, "on" if on else ("hover" if over else ""))
        spot = QRectF(rect.x() + 9 * k, rect.center().y() - side / 2, side, side)
        if on or over:
            playing = on and self.now["playing"]
            kit.glyph(glyphs.pause if playing else glyphs.play, spot, "gold")
        else:
            kit.text(QRectF(rect.x() + 2 * k, rect.y(), 24 * k, rect.height()), str(i + 1), 11, "accent_text", Qt.AlignCenter)
        mark = SEND_STATES.get(song.get("state"), "")
        if song.get("state") == "doing" and song.get("percent"):
            mark = f"{round(song['percent'])} %"
        extra = mark or time_text(song.get("duration"))
        room = kit.width(extra, 11) + 6 * k
        kit.text(QRectF(send.x() - room, rect.y(), room, rect.height()), extra, 11,
                 "warn" if song.get("state") == "error" else "accent_text", Qt.AlignRight | Qt.AlignVCenter)
        left = rect.x() + 30 * k
        kit.text(QRectF(left, rect.y(), send.x() - room - 6 * k - left, rect.height()), song["title"], 12.5, "ink", bold=on)
        kit.glyph(plane, QRectF(send.center().x() - side / 2, send.center().y() - side / 2, side, side),
                  "ink" if sending else "gold", 255 if over else 150)

    def _draw_people(self, kit, head, area):
        k = kit.k
        self._head(kit, head, "¿A quién se la mando?", "back", "Volver")
        kit.text(QRectF(area.x(), area.y() - 2 * k, area.width(), 18 * k), (self.asking or {}).get("title", ""), 11.5, "accent_text")
        area = area.adjusted(0, 20 * k, 0, 0)
        if self.people is None:
            self._empty(kit, area, "Buscando personas…")
            return

        def paint(i, rect, state):
            person = self.people[i]
            kit.row(rect, state)
            kit.glyph(plane, QRectF(rect.x() + 10 * k, rect.center().y() - 7 * k, 14 * k, 14 * k), "gold")
            kit.text(QRectF(rect.x() + 34 * k, rect.y(), rect.width() - 40 * k, rect.height()),
                     "Yo (mi móvil)" if person.get("me") else person["name"], 13, "ink")

        self.draw_rows(kit, area, len(self.people), LIST_H * k, paint)

    def _draw_player(self, kit, rect):
        k, now = kit.k, self.now
        kit.pen("blue_mid", 1.0, 160)
        kit.p.drawLine(QPointF(rect.x(), rect.y()), QPointF(rect.right(), rect.y()))
        side = 25 * k
        x = rect.right() - 3 * side - 8 * k
        for key, glyph in (("prev", previous), ("toggle", glyphs.pause if now["playing"] else glyphs.play),
                           ("next", glyphs.skip_next)):
            box = QRectF(x, rect.y() + 7 * k, side, side)
            state = self.hit(box, key)
            kit.fill("gold", 80 if state else (40 if key == "toggle" else 0))
            kit.p.drawEllipse(box)
            if key == "toggle":
                kit.pen("gold", 1.2)
                kit.p.drawEllipse(box)
            off = key == "next" and not now.get("next")
            kit.glyph(glyph, box.adjusted(7 * k, 7 * k, -7 * k, -7 * k), "dim" if off else "ink")
            x += side + 4 * k
        wide = rect.width() - 3 * side - 18 * k
        kit.text(QRectF(rect.x(), rect.y() + 5 * k, wide, 17 * k), now["title"], 13, "ink", bold=True)
        times = f"{time_text(self.position / 1000) or '0:00'} / {time_text(self.length / 1000)}" if self.length else "Cargando…"
        kit.text(QRectF(rect.x(), rect.y() + 21 * k, wide, 15 * k), times, 11, "accent_text")
        kit.bar(QRectF(rect.x(), rect.bottom() - 11 * k, rect.width(), 6 * k), 100 * self.position / self.length if self.length else 0)
