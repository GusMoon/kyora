"""El panel de Familia y el mapa del escritorio (Qt fuera de pantalla y un núcleo falso: no se manda nada a nadie)."""
import datetime

import pytest
from PySide6.QtCore import QBuffer, QEvent, QPointF, QRect, Qt
from PySide6.QtGui import QImage, QKeyEvent, QMouseEvent
from PySide6.QtWidgets import QApplication

from kyora.family import tiles
from kyora.ui import familyMap, familyPanel, hudscreen
from kyora.ui.theme import THEME

app = QApplication.instance() or QApplication([])
NOW = datetime.datetime.now(datetime.UTC)
SIZES = ((1366, 768), (1536, 864), (1920, 1080), (2560, 1440))


class Screen:
    geometry = QRect(0, 0, 1536, 864)
    dpr = 1.0


def ago(seconds):
    return (NOW - datetime.timedelta(seconds=seconds)).isoformat()


def place(lat=20.97, lng=-89.62, old=10, **extra):
    return {"sharing": True, "lat": lat, "lng": lng, "accuracy": 12.4, "battery": 80, "recorded_at": ago(old), "updated_at": ago(old),
            **extra}


THREADS = [{"member_id": "u0", "username": "Ana", "unread": 2, "last": {"body": "¿ya vienes?", "sender_id": "u0", "created_at": ago(60)}},
           {"member_id": "u1", "username": "Luis", "unread": 0, "last": {"body": "ok", "sender_id": "yo", "created_at": ago(9000)}},
           {"member_id": "u2", "username": "Abuela", "unread": 0, "last": None}]
PLACES = {"u0": place(), "u1": place(20.99, -89.60, old=4000)}


def text(ident, body="hola", sender="u0", **extra):
    return {"id": ident, "member_id": "u0", "sender_id": sender, "body": body, "created_at": ago(30), **extra}


class Core:
    def __init__(self):
        self.calls, self.refuse, self.n = [], "", 0

    def __call__(self, action, **data):
        self.calls.append((action, data))
        if self.refuse:
            return {"ok": False, "error": {"message": self.refuse}}
        if action == "family.send":
            self.n += 1
            return {"ok": True, "data": {"id": f"n{self.n}", "member_id": data["member"], "sender_id": "yo", "pending": True,
                                         "body": data.get("body", ""), "local": data.get("path", ""),
                                         "file_name": "foto.png" if data.get("path") else None}}
        return {"ok": True, "data": None}

    def sent(self, action):
        return [data for name, data in self.calls if name == action]


def panel(front=True):
    core, seen = Core(), {"front": front, "maps": [], "opened": [], "said": [], "looks": []}
    desk = hudscreen.HudScreen(THEME, Screen(), lambda *a, **k: None, wallpaper_path=lambda: "")
    family = familyPanel.FamilyPanel(THEME, desk, core, seen["maps"].append, seen["opened"].append, lambda: seen["front"])
    family.notify.connect(seen["said"].append)
    family.looked.connect(lambda focus, pinned: seen["looks"].append(focus))
    desk.attach_side(family)
    desk.resize(1536, 864)
    family.on_event({"kind": "threads", "threads": THREADS, "locations": PLACES})
    return family, core, seen, desk


def click(widget, point):
    for kind in (QEvent.MouseButtonPress, QEvent.MouseButtonRelease):
        QApplication.sendEvent(widget, QMouseEvent(kind, QPointF(point), QPointF(point), Qt.LeftButton, Qt.LeftButton, Qt.NoModifier))


def press(widget, key):
    widget.pixmap()
    click(widget, next(rect for rect, name in reversed(widget.hits) if name == key).center())


# ---------- la conversación ----------

def test_opening_a_person_shows_the_chat_and_where_they_are():
    family, core, seen, _desk = panel()
    assert family.unread() == 2
    press(family, "row:0")
    assert core.sent("family.open") == [{"member": "u0"}] and not family.field.isHidden()
    assert seen["looks"][-1].kind == "family" and seen["looks"][-1].title == "Ana"
    family.on_event({"kind": "messages", "member": "u0", "messages": [text("m1")], "unread": True})
    assert core.sent("family.read") == [{"member": "u0"}] and not family.grab().isNull()
    press(family, "back")
    assert family.member == "" and family.field.isHidden() and core.sent("family.close") and seen["looks"][-1] is None


def test_what_arrives_with_the_desktop_behind_is_not_marked_as_read_and_warns():
    family, core, seen, _desk = panel(front=False)
    family.open_thread("u0")
    family.on_event({"kind": "messages", "member": "u0", "messages": [text("m1")], "unread": True})
    assert core.sent("family.read") == []
    family.on_event({"kind": "incoming", "member": "u0", "username": "Ana", "text": "hola"})
    assert seen["said"] == ["Ana: hola"]
    seen["front"] = True
    family.on_event({"kind": "incoming", "member": "u0", "username": "Ana", "text": "otra"})  # se está viendo: no hace falta
    family.on_event({"kind": "incoming", "member": "u1", "username": "Luis", "text": "ey"})
    assert seen["said"] == ["Ana: hola", "Luis: ey"]


def test_a_message_is_seen_at_once_and_never_twice():
    family, core, _seen, _desk = panel()
    family.open_thread("u0")
    family.on_event({"kind": "messages", "member": "u0", "messages": [text("m1")]})
    family.field.setText("  voy  ")
    family.send_text()
    assert core.sent("family.send") == [{"member": "u0", "body": "voy"}] and family.field.text() == ""
    assert [m["id"] for m in family.shown_messages()] == ["m1", "n1"]
    family.on_event({"kind": "sent", "id": "n1", "message": text("n1", "voy", "yo")})
    family.on_event({"kind": "messages", "member": "u0", "messages": [text("m1"), text("n1", "voy", "yo")]})
    assert [m["id"] for m in family.shown_messages()] == ["m1", "n1"] and family.pending == []
    family.field.setText("   ")
    family.send_text()
    assert len(core.sent("family.send")) == 1


def test_a_failed_message_is_tried_again_with_a_click():
    family, core, _seen, _desk = panel()
    family.open_thread("u0")
    family.field.setText("hola")
    family.send_text()
    family.on_event({"kind": "failed", "id": "n1", "error": "Sin conexión con Supabase"})
    assert family.note == "Sin conexión con Supabase" and not family.grab().isNull()
    press(family, "message:n1")
    assert core.sent("family.retry") == [{"id": "n1"}] and family.pending[0]["pending"]


def test_a_refused_message_stays_in_the_field():
    family, core, _seen, _desk = panel()
    family.open_thread("u0")
    core.refuse = "El archivo pesa más de 25 MB"
    family.field.setText("hola")
    family.send_text()
    assert family.field.text() == "hola" and family.note == core.refuse and family.pending == []


def test_photos_come_alone_and_a_click_opens_the_file(tmp_path):
    family, core, seen, _desk = panel()
    family.open_thread("u0")
    photo = {"file_path": "u0/x/foto.png", "file_name": "foto.png", "mime_type": "image/png", "size_bytes": 10, "body": None}
    doc = {**photo, "file_path": "u0/y/a.pdf", "file_name": "a.pdf", "mime_type": "application/pdf"}
    family.on_event({"kind": "messages", "member": "u0", "messages": [{**text("p"), **photo}, {**text("d"), **doc}]})
    assert [d["id"] for d in core.sent("family.file")] == ["p"]  # el documento, solo si se pide
    path = tmp_path / "foto.png"
    QImage(40, 30, QImage.Format_RGB32).save(str(path))
    family.on_event({"kind": "file", "id": "p", "path": str(path)})
    assert seen["opened"] == [] and not family.grab().isNull()
    press(family, "message:p")
    press(family, "message:d")
    assert seen["opened"] == [str(path)] and core.sent("family.file")[-1]["open"] is True
    family.on_event({"kind": "file", "id": "d", "path": "C:/a.pdf"})
    assert seen["opened"][-1] == "C:/a.pdf"


def test_escape_closes_the_conversation_first():
    family, _core, _seen, desk = panel()
    desk.show_desktop()
    desk.bring_front()
    family.open_thread("u0")
    escape = QKeyEvent(QEvent.KeyPress, Qt.Key_Escape, Qt.NoModifier)
    desk.keyPressEvent(escape)
    assert family.member == "" and desk.front
    desk.keyPressEvent(escape)
    assert not desk.front
    desk.hide()


@pytest.mark.parametrize("size", SIZES)
def test_it_paints_at_every_size_in_every_state(size):
    family, _core, _seen, desk = panel()
    desk.resize(*size)
    many = [{**THREADS[i % 3], "member_id": f"x{i}", "username": "Un nombre muy largo que no cabe entero"} for i in range(14)]
    for event in ({"threads": many, "locations": {}}, {"threads": [], "locations": {}}, {"threads": None, "error": "Falta algo"}):
        family.on_event({"kind": "threads", **event})
        assert not family.grab().isNull()
        assert all(family.rect().adjusted(-1, -1, 1, 1).contains(r.toAlignedRect()) for r, _k in family.hits)
    family.open_thread("u0")
    family.on_event({"kind": "messages", "member": "u0", "messages": [
        text(f"m{i}", "una frase bastante larga " * (i % 7 + 1), "yo" if i % 2 else "u0") for i in range(40)]})
    assert not family.grab().isNull() and family.rect().contains(family.field.geometry())
    family.set_on(False)
    assert not family.grab().isNull() and family.member == "" and family.field.isHidden()


def test_the_words_for_where_somebody_is():
    assert familyPanel.place_text(None) == "no comparte su ubicación"
    assert familyPanel.place_text({"sharing": True, "lat": None, "lng": None}) == "esperando la primera posición"
    assert familyPanel.place_text(place(old=20), NOW) == "hace 20 s · ±12 m · batería 80 %"
    assert familyPanel.place_text(place(old=480), NOW).startswith("sin señal hace 8 min")


# ---------- el mapa ----------

def png(_url=""):
    image = QImage(256, 256, QImage.Format_RGB32)
    image.fill(Qt.white)
    out = QBuffer()
    out.open(QBuffer.WriteOnly)
    image.save(out, "PNG")
    return bytes(out.data())


def map_window(tmp_path):
    urls = []
    desk = hudscreen.HudScreen(THEME, Screen(), lambda *a, **k: None, wallpaper_path=lambda: "")
    window = familyMap.FamilyMap(THEME, desk, str(tmp_path), urls.append, fetch=png)
    window.store.ask = lambda z, x, y: None  # sin hilos: los cuadros se ponen a mano
    desk.attach_side(window)
    desk.resize(1536, 864)
    desk.show()
    window.set_people(THREADS, PLACES)
    return window, urls, desk


def test_the_map_opens_with_everybody_and_goes_to_whoever_you_choose(tmp_path):
    window, urls, desk = map_window(tmp_path)
    assert window.isHidden()
    window.toggle()
    assert window.isVisible() and [name for _i, name, _p in window.shown()] == ["Ana", "Luis"]
    assert all(window.map_rect().contains(window.spot(p)) for _i, _n, p in window.shown())
    assert not window.grab().isNull()
    window.open("u0")
    assert (window.lat, window.lng) == (20.97, -89.62) and window.zoom >= 16
    centre = window.map_rect().center()
    assert (window.spot(PLACES["u0"]) - centre).manhattanLength() < 2
    press(window, "google:u0")
    assert urls == [familyMap.google_url(PLACES["u0"])] and urls[0].startswith("https://")
    assert window.handle_key(QKeyEvent(QEvent.KeyPress, Qt.Key_Escape, Qt.NoModifier)) and window.isHidden()
    assert not window._pulse.isActive()
    desk.hide()


def test_the_wheel_zooms_where_the_cursor_is_and_dragging_moves_it(tmp_path):
    window, _urls, desk = map_window(tmp_path)
    window.open("u0")
    at = window.map_rect().center() + QPointF(120, -60)

    def under(point):
        x, y = tiles.project(window.lat, window.lng, window.zoom)
        off = point - window.map_rect().center()
        return tiles.unproject(x + off.x(), y + off.y(), window.zoom)

    before, zoom = under(at), window.zoom
    window.zoom_by(1, at)
    assert window.zoom == zoom + 1 and under(at) == pytest.approx(before, abs=1e-5)
    for _ in range(40):
        window.zoom_by(-1)
    assert window.zoom == tiles.MIN_ZOOM
    window.open("u0")
    spot = window.spot(PLACES["u0"])
    start = window.map_rect().center() + QPointF(-80, 90)
    window.pixmap()
    for kind, point in ((QEvent.MouseButtonPress, start), (QEvent.MouseMove, start + QPointF(50, 30)),
                        (QEvent.MouseButtonRelease, start + QPointF(50, 30))):
        QApplication.sendEvent(window, QMouseEvent(kind, point, point, Qt.LeftButton, Qt.LeftButton, Qt.NoModifier))
    moved = window.spot(PLACES["u0"]) - spot
    assert (moved - QPointF(50, 30)).manhattanLength() < 2
    desk.hide()


def test_the_map_is_dark_blue_and_a_broken_tile_is_ignored(tmp_path):
    window, _urls, desk = map_window(tmp_path)
    image = familyMap.night(png())
    assert image.pixelColor(5, 5).lightness() < 40 and image.pixelColor(5, 5).blue() > image.pixelColor(5, 5).red()
    assert familyMap.night(b"nada") is None
    window._tile(3, 1, 1, None)
    assert window.tiles == {}
    window._tile(3, 1, 1, image)
    assert (3, 1, 1) in window.tiles
    desk.hide()


def test_nobody_sharing_shows_the_country_and_does_not_break(tmp_path):
    window, _urls, desk = map_window(tmp_path)
    window.set_people(THREADS, {})
    window.open("u0")
    assert window.member == "" and window.zoom == 4
    for size in SIZES:
        desk.resize(*size)
        assert not window.grab().isNull()
    desk.hide()
