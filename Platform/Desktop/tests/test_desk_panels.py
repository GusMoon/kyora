"""Los paneles de las dos columnas del escritorio: el reparto de la pantalla, la base (lo que responde, las listas, quién manda en
el holograma), la fecha con sus accesos, las carpetas y la música (Qt fuera de pantalla)."""
import datetime

import pytest
from PySide6.QtCore import QEvent, QObject, QPoint, QPointF, QRectF, Qt, Signal
from PySide6.QtGui import QMouseEvent, QWheelEvent
from PySide6.QtWidgets import QApplication, QWidget

from kyora.ui import deskCore, deskGrid, holoModels
from kyora.ui.deskCore import Focus
from kyora.ui.deskSide import DeskSide
from kyora.ui.foldersPanel import FoldersPanel
from kyora.ui.hudPanel import FocusBoard, HudPanel
from kyora.ui.musicPanel import MusicPanel
from kyora.ui.theme import THEME

app = QApplication.instance() or QApplication([])
SIZES = ((1366, 768), (1536, 864), (1600, 900), (1920, 1080), (1920, 1200), (2560, 1440), (3440, 1440))
NOW = datetime.datetime(2026, 12, 21, 9, 5)


def root(size=(1536, 864)):
    widget = QWidget()
    widget.resize(*size)
    return widget


def mouse(panel, point, kind=QEvent.MouseButtonRelease, button=Qt.LeftButton):
    QApplication.sendEvent(panel, QMouseEvent(kind, QPointF(point), QPointF(point), button, button, Qt.NoModifier))


def where(panel, key):
    panel.pixmap()
    return next(rect for rect, name in reversed(panel.hits) if name == key).center()


def press(panel, key):
    point = where(panel, key)
    mouse(panel, point, QEvent.MouseButtonPress)
    mouse(panel, point)


def wheel(panel, point, steps):
    event = QWheelEvent(QPointF(point), QPointF(point), QPoint(), QPoint(0, int(120 * steps)), Qt.NoButton, Qt.NoModifier,
                        Qt.NoScrollPhase, False)
    panel.wheelEvent(event)


# ---------- el reparto ----------

def test_nothing_overlaps_and_the_reactor_stays_clear_at_every_size():
    for size in SIZES:
        g = deskGrid.grid(*size)
        boxes = [g.title, g.date, g.server, g.folders, g.music, g.family]
        screen = QRectF(0, 0, *size)
        assert all(screen.contains(box) and box.width() > 250 and box.height() > 20 for box in boxes), size
        assert all(not a.intersects(b) for i, a in enumerate(boxes) for b in boxes[i + 1:]), size
        reactor = deskCore.area(deskCore.core_plan(*size, THEME))
        assert all(not reactor.intersects(box) for box in boxes), size
        window = deskGrid.window(*size)
        assert screen.contains(window) and all(not window.intersects(box) for box in boxes), size
        assert window.width() > size[0] * 0.45


def test_the_letters_grow_with_the_screen_within_limits():
    assert deskGrid.scale(1536, 864) == 1.0
    assert deskGrid.scale(800, 600) == deskGrid.SMALL and deskGrid.scale(7680, 4320) == deskGrid.LARGE


# ---------- la base ----------

class Listing(HudPanel):
    BOX, TITLE = "server", "Lista"

    def __init__(self, parent, count=40):
        super().__init__(THEME, parent)
        self.count, self.used, self.drawn, self.sticky = count, [], 0, False

    def draw(self, kit):
        self.drawn += 1
        room = kit.frame(QRectF(self.rect()), self.TITLE)
        self.draw_rows(kit, room, self.count, 40, lambda i, rect, state: kit.text(rect, str(i), 12))

    def use(self, key):
        self.used.append(key)

    def use_twice(self, key):
        self.used.append(key + "!")

    def pinned(self):
        return self.sticky


def listing(count=40):
    host = root()
    panel = Listing(host, count)
    panel.place(1536, 864)
    return host, panel


def test_a_panel_is_painted_once_until_something_changes():
    _host, panel = listing()
    first = panel.pixmap()
    assert panel.pixmap() is first and panel.drawn == 1
    panel.refresh()
    panel.pixmap()
    assert panel.drawn == 2


def test_a_click_uses_the_row_and_one_in_the_void_is_the_desktops():
    _host, panel = listing(2)
    press(panel, "row:1")
    mouse(panel, where(panel, "row:0"), QEvent.MouseButtonDblClick)
    assert panel.used == ["row:1", "row:0!"]
    void = QPointF(panel.width() / 2, panel.height() - 40)
    event = QMouseEvent(QEvent.MouseButtonPress, void, void, Qt.LeftButton, Qt.LeftButton, Qt.NoModifier)
    panel.mousePressEvent(event)
    assert not event.isAccepted() and len(panel.used) == 2


def test_the_wheel_moves_a_long_list_and_never_past_its_ends():
    _host, panel = listing()
    centre = QPointF(panel.rect().center())
    panel.pixmap()
    wheel(panel, centre, 1)
    assert panel.offset == 0
    wheel(panel, centre, -3)
    assert panel.offset > 0
    for _ in range(60):
        wheel(panel, centre, -3)
    panel.pixmap()
    assert panel.offset == panel._rows_tall - panel._rows_area.height()
    assert any(key == "row:39" for _r, key in panel.hits) and not any(key == "row:0" for _r, key in panel.hits)
    panel.show_row(0, 40)
    panel.pixmap()
    assert any(key == "row:0" for _r, key in panel.hits)


def test_an_off_section_only_says_so():
    _host, panel = listing()
    assert panel.set_on(False) and not panel.set_on(False)
    drawn = panel.drawn
    panel.pixmap()
    assert panel.hits == [] and panel.drawn == drawn
    assert panel.set_on(True) and not panel.grab().isNull()


def test_the_hologram_goes_to_the_last_thing_seen_and_back_to_what_is_still_chosen():
    shown = []
    board = FocusBoard(lambda focus: shown.append(focus and focus.title))
    music, server = object(), object()
    board.look(music, Focus("music", "canción"), True)
    board.look(server, Focus("images", "fotos"), False)
    assert shown == ["canción", "fotos"]
    board.look(server, Focus("images", "una foto"), True)
    board.look(server, None, False)
    assert shown[-1] == "canción"  # sigue sonando
    board.look(music, None, False)
    assert shown[-1] is None  # nada: la PC


def test_what_was_looked_at_is_let_go_when_the_mouse_leaves_unless_it_is_chosen():
    _host, panel = listing()
    seen = []
    panel.looked.connect(lambda focus, pinned: seen.append((focus, pinned)))
    panel.look(Focus("docs", "x"))
    assert panel._idle.isActive()
    panel._stop_looking()
    assert seen[-1] == (None, False)
    panel.sticky = True
    panel.look(Focus("docs", "x"))
    panel._stop_looking()
    assert not panel._idle.isActive() and seen[-1][0].title == "x" and seen[-1][1]


# ---------- los hologramas ----------

def test_there_is_a_model_for_everything_the_panels_look_at_and_none_is_cut():
    assert set(holoModels.KINDS) == {"pc", "server", "images", "audio", "video", "docs", "folder", "music", "family", "map"}
    for kind in holoModels.KINDS:
        image = holoModels.model_image(kind, 160, 140, "#35d4ff")
        w, h = image.width(), image.height()
        edge = [image.pixelColor(x, y).alpha() for x in range(w) for y in (0, h - 1)]
        edge += [image.pixelColor(x, y).alpha() for x in (0, w - 1) for y in range(h)]
        assert max(edge) < 90, kind  # nada cortado contra el borde
        assert sum(image.pixelColor(x, y).alpha() > 60 for x in range(0, w, 4) for y in range(0, h, 4)) > 40, kind


def test_a_photo_that_cannot_be_read_does_not_break(tmp_path):
    bad = tmp_path / "x.png"
    bad.write_bytes(b"nada")
    image = holoModels.photo_image(str(bad), "#35d4ff")
    assert image is None or image.isNull()


# ---------- la fecha y los accesos ----------

def side():
    acts, volumes = [], []
    host = root()
    panel = DeskSide(THEME, host, acts.append, lambda level, muted: volumes.append((level, muted)), lambda: NOW)
    panel.place(1536, 864)
    return host, panel, acts, volumes


def test_every_shortcut_asks_for_its_own():
    _host, panel, acts, _ = side()
    for key in ("calendar", "wifi", "bluetooth", "photos", "notes", "search", "config", "power"):
        press(panel, key)
    assert acts == ["action:calendar", "action:wifi", "action:bluetooth", "action:photos", "open:notes", "action:search",
                    "action:config", "action:power"]


def test_the_volume_answers_the_wheel_and_a_click_mutes():
    _host, panel, acts, volumes = side()
    press(panel, "volume")
    assert volumes == []  # aún no se sabe cuánto hay
    panel.set_devices({"volume": 45, "muted": False})
    wheel(panel, where(panel, "volume"), 1)
    level = volumes[-1][0]
    assert 45 < level <= 55 and not volumes[-1][1]
    press(panel, "volume")
    assert volumes[-1] == (level, True) and panel.off("volume") and acts == []
    for _ in range(40):
        wheel(panel, where(panel, "volume"), 1)
    assert volumes[-1] == (100, False)


def test_wifi_and_bluetooth_say_their_state():
    _host, panel, *_ = side()
    assert not panel.off("wifi") and not panel.off("bluetooth")  # aún no se sabe: no se dan por apagados
    panel.set_wifi("Casa 5G")
    panel.set_bluetooth({"on": True, "devices": [{"name": "Mouse", "connected": False}, {"name": "Audífonos", "connected": True}]})
    assert "Casa 5G" in panel.tip("wifi") and "Audífonos" in panel.tip("bluetooth")
    panel.set_wifi("")
    panel.set_bluetooth({"on": False, "devices": []})
    assert panel.off("wifi") and panel.off("bluetooth") and "sin conexión" in panel.tip("wifi")
    assert not panel.grab().isNull()


# ---------- las carpetas ----------

GB = 1024 ** 3


def folders(places=6, disks=2):
    host, opened, looks = root(), [], []
    names = ("Escritorio", "Documentos", "Descargas", "Imágenes", "Música", "Vídeos", "a", "b", "c", "d")

    def call(action, **_):
        assert action == "directory.places"
        return {"ok": True, "data": {"places": [("Carpeta personal", "C:/yo"), *((n, f"C:/no/{n}") for n in names[:places])],
                                     "pinned": ["C:/no/proyectos"]}}

    panel = FoldersPanel(THEME, host, call, opened.append, run=lambda job: job(), disks=lambda: [
        {"name": f"{chr(67 + i)}:", "path": f"{chr(67 + i)}:/", "used": 95 * GB, "total": 100 * GB} for i in range(disks)])
    panel.looked.connect(lambda focus, pinned: looks.append(focus))
    panel.place(1366, 768)
    panel.load()
    return host, panel, opened, looks


def test_the_folders_and_the_drives_open_in_the_explorer():
    _host, panel, opened, _ = folders()
    assert [name for name, _p in panel.places][:2] == ["Escritorio", "Documentos"] and panel.places[-1][0] == "proyectos"
    press(panel, "place:1")
    press(panel, "drive:0")
    assert opened == ["C:/no/Documentos", "C:/"]


def test_the_usual_folders_and_the_pinned_one_all_fit():
    for size in SIZES:
        _host, panel, *_ = folders()
        panel.place(*size)
        panel.pixmap()
        rects = [rect for rect, key in panel.hits]
        assert len(rects) == 7 + 2, size
        assert all(panel.rect().contains(rect.toAlignedRect()) for rect in rects), size
        assert all(a.intersected(b).isEmpty() for i, a in enumerate(rects) for b in rects[i + 1:]), size


def test_the_mouse_over_a_folder_shows_it_in_the_reactor():
    _host, panel, _opened, looks = folders()
    panel._set_hover("place:3")
    assert looks[-1].kind == "images" and looks[-1].title == "Imágenes"
    panel._set_hover("place:0")
    assert looks[-1].kind == "folder"
    panel._set_hover("drive:0")
    assert looks[-1].kind == "server" and "5 GB libres" in looks[-1].lines[0]


# ---------- la música ----------

class Player(QObject):
    playing_changed = Signal(object)
    progress_changed = Signal(int, int)

    def __init__(self):
        super().__init__()
        self.calls = []

    def play_queue(self, playlist, songs, index):
        self.calls.append(("play", playlist, index))

    def send(self, playlist, ids, person):
        self.calls.append(("send", playlist, ids, person["name"]))

    def toggle_playback(self):
        self.calls.append("toggle")

    def next_track(self):
        self.calls.append("next")

    def previous_track(self):
        self.calls.append("prev")


SONGS = [{"id": f"v{i}", "title": f"Canción {i}", "duration": 200, "state": "pending"} for i in range(3)]


def music(playlist=None):
    host, asked, kept, acts, player = root(), [], [], [], Player()
    panel = MusicPanel(THEME, host, lambda action, **data: asked.append((action, data)), player, acts.append, kept.append, playlist)
    panel.host = host
    panel.place(1536, 864)
    return panel, player, asked, kept, acts


def test_a_list_is_chosen_once_and_remembered():
    panel, _player, asked, kept, _ = music()
    panel.load()
    assert asked == [("music.playlists", {})]
    panel.on_result({"kind": "playlists", "playlists": [{"id": "p1", "title": "Rock", "count": 3}]})
    press(panel, "row:0")
    assert kept == [{"id": "p1", "title": "Rock"}] and asked[-1] == ("music.songs", {"playlist": "p1"})
    again, _p, asked, *_ = music(kept[0])
    again.load()
    assert asked == [("music.songs", {"playlist": "p1"})] and again.mode == "songs"


def test_a_song_plays_with_a_click_and_is_sent_to_whoever_you_choose():
    panel, player, asked, _kept, acts = music({"id": "p1", "title": "Rock"})
    panel.on_result({"kind": "songs", "playlist": "otra", "songs": SONGS})
    assert panel.songs is None  # la respuesta de otra lista no vale
    panel.on_result({"kind": "songs", "playlist": "p1", "songs": SONGS})
    press(panel, "row:1")
    assert player.calls == [("play", "p1", 1)]
    press(panel, "send:2")
    assert asked[-1] == ("music.recipients", {}) and panel.mode == "people"
    panel.on_result({"kind": "recipients", "recipients": [{"id": None, "name": "Yo", "me": True}, {"id": "u1", "name": "Ana"}]})
    press(panel, "row:1")
    assert player.calls[-1] == ("send", "p1", ["v2"], "Ana") and panel.mode == "songs" and "Ana" in panel.note
    panel.on_result({"kind": "sync", "state": "synced", "title": "Canción 2", "to": "Ana"})
    assert "enviada a Ana" in panel.note and acts == []


def test_what_plays_is_seen_and_its_buttons_work():
    panel, player, *_ = music({"id": "p1", "title": "Rock"})
    looks = []
    panel.looked.connect(lambda focus, pinned: looks.append((focus, pinned)))
    panel.on_result({"kind": "songs", "playlist": "p1", "songs": SONGS})
    player.playing_changed.emit({"title": "Canción 0", "playing": True, "id": "v0", "next": True})
    player.progress_changed.emit(61_000, 200_000)
    assert looks[-1][0].kind == "music" and looks[-1][1]
    for key in ("prev", "toggle", "next"):
        press(panel, key)
    assert player.calls == ["prev", "toggle", "next"]
    player.playing_changed.emit(None)
    assert looks[-1] == (None, False) and panel.position == 0


@pytest.mark.parametrize("size", SIZES)
def test_the_music_paints_at_every_size_in_every_mode(size):
    panel, player, *_ = music({"id": "p1", "title": "Una lista con un nombre larguísimo para que se corte en su sitio"})
    panel.place(*size)
    assert not panel.grab().isNull()
    panel.on_result({"kind": "songs", "playlist": "p1", "songs": SONGS * 12})
    player.playing_changed.emit({"title": "Canción 0", "playing": False, "id": "v0", "next": True})
    panel.on_result({"kind": "error", "error": "Sin conexión con YouTube", "where": "songs"})
    assert not panel.grab().isNull() and panel.warn
    full = panel.rect().adjusted(-1, -1, 1, 1)
    assert all(full.contains(rect.toAlignedRect()) for rect, _key in panel.hits)
    for mode in ("lists", "people"):
        panel.show_mode(mode)
        assert not panel.grab().isNull()
    panel.on_result({"kind": "playlists", "playlists": []})
    panel.on_result({"kind": "recipients", "recipients": []})
    assert not panel.grab().isNull()
