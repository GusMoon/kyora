"""El Control del móvil: escribir, volumen, brillo, ventanas y apps por la red local."""
import json

import pytest
from fakes import FakeSystem
from websockets.exceptions import ConnectionClosed
from websockets.sync.client import connect

from kyora.control import protocol
from kyora.control.server import ControlServer, load_key, signature
from kyora.control.typing import (
    KEYEVENTF_EXTENDEDKEY,
    KEYEVENTF_KEYUP,
    KEYEVENTF_UNICODE,
    Typer,
    TypingError,
    key_events,
    text_events,
)
from kyora.core.actions import ActionError
from kyora.core.layout import Rect
from kyora.wm.manager import WindowManager

KEY = "0123456789abcdef0123456789abcdef"


# ---------- escribir ----------

def test_text_goes_as_unicode_presses_and_releases():
    events = text_events("añ")
    assert events == [(0, ord("a"), KEYEVENTF_UNICODE), (0, ord("a"), KEYEVENTF_UNICODE | KEYEVENTF_KEYUP),
                      (0, ord("ñ"), KEYEVENTF_UNICODE), (0, ord("ñ"), KEYEVENTF_UNICODE | KEYEVENTF_KEYUP)]


def test_emoji_goes_as_two_utf16_units_and_newline_is_enter():
    units = [scan for _, scan, flags in text_events("😀") if not flags & KEYEVENTF_KEYUP]
    assert units == [0xD83D, 0xDE00]
    assert text_events("\r\n") == [(0x0D, 0, 0), (0x0D, 0, KEYEVENTF_KEYUP)]


def test_a_combination_presses_the_modifiers_around_the_key():
    assert key_events("c", ["ctrl"]) == [(0x11, 0, 0), (ord("C"), 0, 0), (ord("C"), 0, KEYEVENTF_KEYUP),
                                         (0x11, 0, KEYEVENTF_KEYUP)]
    left = key_events("left", ["shift", "ctrl"])
    assert [vk for vk, _, flags in left if not flags & KEYEVENTF_KEYUP] == [0x10, 0x11, 0x25]
    assert left[2][2] == KEYEVENTF_EXTENDEDKEY


def test_the_windows_key_and_unknown_keys_are_refused():
    with pytest.raises(TypingError):
        key_events("c", ["win"])
    with pytest.raises(TypingError):
        key_events("f13")


def test_the_typer_sends_everything_in_one_batch():
    batches = []
    typer = Typer(send=batches.append)
    typer.text("hi")
    typer.text("")
    typer.key("enter")
    assert len(batches) == 2 and len(batches[0]) == 4


# ---------- el protocolo ----------

class FakeSource:
    def __init__(self):
        self.calls = []
        self.typed = []
        self.result = {"ok": True, "data": None}
        self.desktops = [{"index": 0, "name": "1", "active": True, "windows": []}]
        self.launched = []
        self.wheeled = []
        self.grids = []
        self.desks = []
        self.context = None
        self.typer = Typer(send=self.typed.append, send_wheel=self.wheeled.append)

    def invoke(self, name, payload):
        self.calls.append((name, payload))
        if name == "config.sections":
            return {"ok": True, "data": {"music": True, "control": True}}
        return self.result

    def levels(self):
        return {"items": [{"index": 0, "code": "CPU-04", "title": "Funciones básicas", "cards": []}], "quick": [],
                "settings": [], "sections": []}

    def windows(self):
        return self.desktops

    def devices(self):
        return {"volume": 40, "muted": False, "brightness": None}

    def apps(self):
        return [{"id": "x", "name": "Bloc de notas"}]

    def launch(self, id):
        if id != "x":
            raise ValueError("Esa aplicación ya no está en la PC")
        self.launched.append(id)


def source():
    fake = FakeSource()
    return fake, protocol.Source(fake.invoke, fake.typer, fake.windows, fake.devices, fake.apps, fake.launch,
                                 context=fake.context, grid=lambda step, data: fake.grids.append((step, data)),
                                 desk=lambda step, data: fake.desks.append((step, data)), levels=fake.levels)


def test_volume_and_brightness_use_the_existing_actions():
    fake, src = source()
    assert protocol.handle(src, {"t": "volume", "delta": 5}) == []
    protocol.handle(src, {"t": "volume", "mute": True})
    protocol.handle(src, {"t": "brightness", "delta": -500})
    assert fake.calls == [("audio.set", {"delta": 5}), ("audio.set", {"muted": True}),
                          ("display.set_brightness", {"delta": -100})]


def test_a_failed_action_comes_back_as_an_error():
    fake, src = source()
    fake.result = {"ok": False, "error": {"code": "no_brightness", "message": "Esta pantalla no deja cambiar el brillo"}}
    assert protocol.handle(src, {"t": "brightness", "delta": 10}) == [
        {"t": "error", "message": "Esta pantalla no deja cambiar el brillo"}]


def test_window_actions_answer_with_the_new_list():
    fake, src = source()
    replies = protocol.handle(src, {"t": "window", "hwnd": "7", "do": "move", "desktop": 1})
    assert fake.calls == [("wm.move_window", {"hwnd": 7, "index": 1})]
    assert replies == [{"t": "windows", "desktops": fake.desktops}]
    protocol.handle(src, {"t": "window", "hwnd": 7, "do": "place", "where": "left"})
    assert fake.calls[-1] == ("wm.place_window", {"hwnd": 7, "where": "left"})
    assert protocol.handle(src, {"t": "window", "hwnd": 7, "do": "explode"})[0]["t"] == "error"


def test_apps_text_keys_and_nonsense():
    fake, src = source()
    assert protocol.handle(src, {"t": "apps"}) == [{"t": "apps", "items": fake.apps()}]
    assert protocol.handle(src, {"t": "launch", "id": "x"}) == [] and fake.launched == ["x"]
    assert protocol.handle(src, {"t": "launch", "id": "y"})[0]["t"] == "error"
    protocol.handle(src, {"t": "text", "s": "a"})
    protocol.handle(src, {"t": "key", "k": "z", "mods": ["ctrl"]})
    assert len(fake.typed) == 2
    assert protocol.handle(src, {"t": "key", "k": "nope"})[0]["t"] == "error"
    assert protocol.handle(src, "hola")[0]["t"] == "error"
    assert protocol.handle(src, {"t": "dance"})[0]["t"] == "error"
    assert protocol.handle(src, {"t": "ping"}) == [{"t": "pong"}]


def test_the_wheel_turns_in_notches_and_never_too_far():
    fake, src = source()
    assert protocol.handle(src, {"t": "wheel", "dy": 2}) == []
    protocol.handle(src, {"t": "wheel", "dy": -0.5})
    protocol.handle(src, {"t": "wheel", "dy": 9999})
    protocol.handle(src, {"t": "wheel", "dy": 0})
    assert fake.wheeled == [240, -60, 4800]  # el cero no manda nada y lo enorme se recorta
    assert protocol.handle(src, {"t": "wheel", "dy": "mucho"})[0]["t"] == "error"


def test_cells_become_fractions_of_the_screen_in_any_order():
    assert protocol.cells_rect(4, 3, 0, 0, 0, 0) == (0, 0, 0.25, 1 / 3)
    assert protocol.cells_rect(4, 3, 3, 2, 1, 0) == (0.25, 0, 0.75, 1.0)  # arrastrado hacia atrás: el mismo rectángulo
    for bad in ((0, 3, 0, 0, 0, 0), (4, 3, 0, 0, 4, 0), (4, 3, -1, 0, 0, 0), (99, 3, 0, 0, 0, 0)):
        with pytest.raises(ValueError):
            protocol.cells_rect(*bad)


def test_the_grid_shows_follows_the_finger_and_drops_the_window_in_its_cells():
    fake, src = source()
    assert protocol.handle(src, {"t": "grid", "do": "open", "hwnd": "7", "cols": 4, "rows": 3}) == []
    protocol.handle(src, {"t": "grid", "do": "hover", "c0": 1, "r0": 0, "c1": 2, "r1": 1})
    replies = protocol.handle(src, {"t": "grid", "do": "drop", "hwnd": 7, "cols": 4, "rows": 3, "c0": 1, "r0": 0,
                                    "c1": 2, "r1": 1})
    assert fake.grids == [("open", {"cols": 4, "rows": 3, "hwnd": 7}), ("hover", {"c0": 1, "r0": 0, "c1": 2, "r1": 1}),
                          ("close", {})]
    assert fake.calls == [("wm.place_rect", {"hwnd": 7, "x": 0.25, "y": 0.0, "w": 0.5, "h": 2 / 3})]
    assert replies == [{"t": "windows", "desktops": fake.desktops}]
    protocol.handle(src, {"t": "grid", "do": "cancel"})
    assert fake.grids[-1] == ("close", {}) and len(fake.calls) == 1  # cancelar no coloca nada
    assert protocol.handle(src, {"t": "grid", "do": "open", "hwnd": 1, "cols": 99, "rows": 3})[0]["t"] == "error"
    assert protocol.handle(src, {"t": "grid", "do": "bailar"})[0]["t"] == "error"


def test_without_a_context_watcher_picking_is_an_error_and_there_is_no_context():
    _fake, src = source()
    assert protocol.context_of(src) is None
    assert protocol.handle(src, {"t": "ctx_pick", "id": "a"})[0]["t"] == "error"


class FakeWatcher:
    def __init__(self):
        self.picked, self.done = [], []
        self.now = {"app": "chrome", "kind": "browser", "items": []}

    def current(self):
        return dict(self.now)

    def pick(self, id):
        self.picked.append(id)
        self.now = {**self.now, "items": [{"id": "x", "label": "Nueva"}]}

    def action(self, id):
        self.done.append(id)


def test_picking_and_acting_on_the_context_answer_with_the_new_context():
    fake, src = source()
    src.context = FakeWatcher()
    assert protocol.handle(src, {"t": "ctx_pick", "id": "p1"}) == [
        {"t": "context", "app": "chrome", "kind": "browser", "items": [{"id": "x", "label": "Nueva"}]}]
    protocol.handle(src, {"t": "ctx_action", "id": "search"})
    assert src.context.picked == ["p1"] and src.context.done == ["search"] and fake.calls == []


def test_the_levels_come_from_the_desktop():
    _fake, src = source()
    reply = protocol.handle(src, {"t": "levels"})
    assert reply[0]["t"] == "levels" and reply[0]["items"][0]["code"] == "CPU-04"
    src.levels = None
    assert protocol.handle(src, {"t": "levels"}) == []


def test_kyora_describes_its_four_levels_for_the_phone():
    from kyora.app import Kyora

    data = Kyora._control_levels(None)
    assert [lv["code"] for lv in data["items"]] == ["CPU-04", "DOC-03", "MED-02", "GPU-01"]
    assert [c["key"] for c in data["items"][2]["cards"]] == ["images", "audio", "video", "docs", "folders"]
    assert [q["key"] for q in data["quick"]][:2] == ["wifi", "bluetooth"]
    assert "control" not in [x["key"] for x in data["sections"]] and len(data["sections"]) == 5
    json.dumps(data)  # viaja como JSON


def test_the_phone_opens_a_level_presses_its_buttons_and_closes_it():
    fake, src = source()
    assert protocol.handle(src, {"t": "desk", "do": "open", "level": "2", "card": "audio"}) == []
    assert protocol.handle(src, {"t": "desk", "do": "open", "level": 0}) == []
    assert protocol.handle(src, {"t": "desk", "do": "act", "key": "action:wifi"}) == []
    assert protocol.handle(src, {"t": "desk", "do": "close"}) == []
    assert fake.desks == [("open", {"level": 2, "card": "audio"}), ("open", {"level": 0, "card": ""}),
                          ("act", {"key": "action:wifi"}), ("close", {})]
    for bad in ({"do": "open", "level": 4}, {"do": "open", "level": -1}, {"do": "act", "key": "app.quit"},
                {"do": "act", "key": "action:../x"}, {"do": "bailar"}):
        assert protocol.handle(src, {"t": "desk", **bad})[0]["t"] == "error"
    assert len(fake.desks) == 4  # nada de lo no permitido llegó a la PC


def test_the_sections_are_read_and_switched_but_control_itself_stays_on():
    fake, src = source()
    assert protocol.handle(src, {"t": "sections"}) == [{"t": "sections", "on": {"music": True, "control": True}}]
    replies = protocol.handle(src, {"t": "section", "key": "music", "on": False})
    assert ("config.set_section", {"key": "music", "on": False}) in fake.calls
    assert replies[-1]["t"] == "sections"
    before = len(fake.calls)
    assert protocol.handle(src, {"t": "section", "key": "control", "on": False})[0]["t"] == "error"
    assert len(fake.calls) == before


def test_asking_for_the_context_answers_with_it():
    _fake, src = source()
    assert protocol.handle(src, {"t": "context"}) == []
    src.context = FakeWatcher()
    assert protocol.handle(src, {"t": "context"}) == [{"t": "context", "app": "chrome", "kind": "browser", "items": []}]


# ---------- el servidor de verdad, en 127.0.0.1 ----------

@pytest.fixture
def server():
    fake, src = source()
    srv = ControlServer(src, KEY, port=0, host="127.0.0.1", ip=lambda: "192.168.1.5", push_every=0.05)
    assert srv.start()
    yield fake, srv
    srv.stop()


def receive(ws, kind):
    while True:
        message = json.loads(ws.recv(timeout=3))
        if message["t"] == kind:
            return message


def test_a_phone_with_the_key_can_type(server):
    fake, srv = server
    assert srv.lan_info() == {"host": "192.168.1.5", "port": srv.port, "key": KEY, "v": 1}
    with connect(f"ws://127.0.0.1:{srv.port}") as ws:
        hello = json.loads(ws.recv(timeout=3))
        ws.send(json.dumps({"t": "auth", "mac": signature(KEY, hello["nonce"])}))
        receive(ws, "ready")
        assert receive(ws, "state")["volume"] == 40
        assert receive(ws, "windows")["desktops"] == fake.desktops
        ws.send(json.dumps({"t": "text", "s": "hola"}))
        ws.send(json.dumps({"t": "ping"}))
        receive(ws, "pong")
        assert len(fake.typed) == 1
        fake.desktops = [{"index": 0, "name": "1", "active": True, "windows": [{"hwnd": 3}]}]
        assert receive(ws, "windows")["desktops"] == fake.desktops  # los cambios llegan solos


def test_a_wrong_key_is_turned_away(server):
    fake, srv = server
    with connect(f"ws://127.0.0.1:{srv.port}") as ws:
        json.loads(ws.recv(timeout=3))
        ws.send(json.dumps({"t": "auth", "mac": "0" * 64}))
        with pytest.raises(ConnectionClosed):
            ws.recv(timeout=3)
    assert fake.typed == [] and not srv.connected


def test_a_stopped_server_does_not_say_where_it_is(server):
    _, srv = server
    srv.stop()
    assert srv.lan_info() is None


def test_the_key_is_created_once_and_kept(tmp_path):
    first = load_key(tmp_path)
    assert len(first) == 32 and load_key(tmp_path) == first


# ---------- ventanas concretas en el gestor ----------

@pytest.fixture
def wm():
    system = FakeSystem()
    manager = WindowManager(system, {}, notify=lambda: None)
    for hwnd in (1, 2):
        system.open(hwnd, Rect(100, 100, 500, 500))
        manager.sync()
    return system, manager


def test_moving_a_window_to_a_new_desktop_hides_it_here(wm):
    system, manager = wm
    manager.move_window(1, 1)
    assert len(manager.desktops) == 2 and manager.desktops[1].windows == [1]
    assert 1 not in system.shown
    listing = manager.desktop_windows()
    assert [d["active"] for d in listing] == [True, False]
    assert [w["hwnd"] for w in listing[1]["windows"]] == [1]
    with pytest.raises(ActionError):
        manager.move_window(99, 0)


def test_a_window_goes_to_a_rectangle_of_the_screen_and_never_off_it(wm):
    system, manager = wm
    manager.place_rect(1, 0.25, 0.0, 0.5, 0.5)
    assert system.rects[1] == Rect(480, 0, 1440, 600)
    manager.minimize_window(2)
    manager.place_rect(2, 0.5, 0.5, 0.5, 0.5)
    assert system.rects[2] == Rect(960, 600, 1920, 1200) and 2 not in system.minimized
    for bad in ((0.9, 0, 0.5, 1), (0, 0, 0, 1), (-0.1, 0, 0.5, 0.5), (0, 0, 1.5, 1)):
        with pytest.raises(ActionError):
            manager.place_rect(1, *bad)
    with pytest.raises(ActionError):
        manager.place_rect(99, 0, 0, 0.5, 0.5)


def test_minimize_and_place_a_concrete_window(wm):
    system, manager = wm
    manager.minimize_window(1)
    assert 1 in system.minimized
    assert manager.desktop_windows()[0]["windows"][0]["minimized"]
    manager.place_window(1, "left")
    assert system.rects[1] == Rect(0, 0, 960, 1200) and 1 not in system.minimized
    manager.place_window(2, "max")
    assert 2 in system.maximized
    with pytest.raises(ActionError):
        manager.place_window(2, "up")
