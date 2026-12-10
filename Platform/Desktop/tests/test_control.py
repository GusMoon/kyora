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
        self.typer = Typer(send=self.typed.append)

    def invoke(self, name, payload):
        self.calls.append((name, payload))
        return self.result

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
    return fake, protocol.Source(fake.invoke, fake.typer, fake.windows, fake.devices, fake.apps, fake.launch)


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
