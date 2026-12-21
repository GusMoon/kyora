"""El escritorio entero, armado como en `ui/app.py` con un núcleo falso: cada cosa que se pulsa pide lo suyo, lo que llega del
núcleo va a su panel, el móvil lleva a cada sitio y Configuración › Escritorio enciende y apaga las secciones."""
import copy
from types import SimpleNamespace

import pytest
from PySide6.QtCore import QEvent, QPointF, Qt
from PySide6.QtGui import QKeyEvent, QMouseEvent
from PySide6.QtWidgets import QApplication

from kyora import config
from kyora.control import protocol
from kyora.core import deskMenu, sections
from kyora.core.commands import config_data
from kyora.system import launch
from kyora.ui import app as ui_app
from kyora.ui import configpage
from kyora.ui.deskScene import DeskScene
from kyora.ui.deskSide import DeskSide
from kyora.ui.familyMap import FamilyMap
from kyora.ui.familyPanel import FamilyPanel
from kyora.ui.foldersPanel import FoldersPanel
from kyora.ui.musicPanel import MusicPanel
from kyora.ui.serverView import ServerView

app = QApplication.instance() or QApplication([])


class Meter:
    def __init__(self, active):
        self.active = active

    def start(self):
        pass

    def stop(self):
        pass

    def levels(self):
        return 0.0, 0.0


class FakeKyora:
    def __init__(self):
        self.cfg = copy.deepcopy(config.DEFAULTS)
        self.cfg["desk"] = {"style": "hud", "apps": [], "playlist": {"id": "p1", "title": "Rock"}}
        self.asked, self.async_calls, self.apps = [], [], []
        self.on = {key: True for key in sections.SECTIONS}
        self.registry = SimpleNamespace(invoke=self.invoke)
        self.taskbar = SimpleNamespace(keep_hidden=lambda: None)
        self.manager = SimpleNamespace(work_rect=lambda: (0, 0, 100, 100), thumbnail=lambda hwnd: None, visible_windows=lambda: [1])
        self.ui = None

    def invoke(self, action, payload):
        self.asked.append((action, payload))
        if action == "config.set_section":
            self.on[payload["key"]] = payload["on"]
            self.ui.sections_changed.emit(dict(self.on))
        if action == "apps.feature":
            self.apps.append({"id": payload["id"], "name": payload["id"]})
        if action == "apps.unfeature":
            self.apps = [a for a in self.apps if a["id"] != payload["id"]]
        if action == "family.open" and payload["member"] == "malo":
            return {"ok": False, "error": {"message": "Sin conexión"}}
        data = {"config.sections": dict(self.on), "apps.featured": list(self.apps), "apps.feature": list(self.apps),
                "apps.unfeature": list(self.apps), "config.set_section": dict(self.on),
                "apps.search": [{"id": "calc", "name": "Calculadora"}, {"id": "cmd", "name": "Consola"}],
                "directory.places": {"places": [("Documentos", "C:/no/Documentos")], "pinned": []},
                "chat.history": {"messages": [], "state": "online", "usage": 1, "limit": 10}}.get(action)
        return {"ok": True, "data": data}

    def invoke_async(self, action, **payload):
        self.async_calls.append((action, payload))

    def config_data(self):
        return config_data(self.cfg["hotkeys"])

    def search_query(self, text="", mode=""):
        return {"results": [], "indexing": False}

    def switcher_items(self):
        return []

    def last(self, count=1):
        return self.async_calls[-count:]


@pytest.fixture
def built(monkeypatch, tmp_path):
    monkeypatch.setattr(ui_app, "AudioMeter", Meter)
    monkeypatch.setattr(ui_app.config_module, "data_dir", lambda: tmp_path)
    monkeypatch.setattr(ui_app.QDesktopServices, "openUrl", staticmethod(lambda url: None))
    monkeypatch.setattr(ui_app.QToolTip, "showText", staticmethod(lambda *a: None))
    monkeypatch.setattr(ui_app, "MUSIC_AFTER_MS", 0)
    kyora = FakeKyora()
    bridge, _ring, hud, search, switcher, panels = ui_app.build_ui(kyora, app)
    app.processEvents()
    card = next(p for p in panels if type(p).__name__ == "CardWindow")
    ui = SimpleNamespace(kyora=kyora, bridge=bridge, hud=hud, card=card)
    for name, kind in (("scene", DeskScene), ("side", DeskSide), ("server", ServerView), ("folders", FoldersPanel),
                       ("music", MusicPanel), ("family", FamilyPanel), ("map", FamilyMap)):
        setattr(ui, name, hud.findChild(kind))
        assert getattr(ui, name) is not None, name
    yield ui
    card.close_card(refocus=False)
    for widget in (hud, card, search, switcher, *panels):
        widget.hide()


def press(panel, key):
    panel.pixmap()
    point = next(rect for rect, name in reversed(panel.hits) if name == key).center()
    for kind in (QEvent.MouseButtonPress, QEvent.MouseButtonRelease):
        QApplication.sendEvent(panel, QMouseEvent(kind, QPointF(point), QPointF(point), Qt.LeftButton, Qt.LeftButton, Qt.NoModifier))


def test_the_whole_desktop_is_there_and_asks_for_its_data(built):
    ui = built
    assert not ui.hud.grab().isNull() and ui.map.isHidden()
    assert ("music.songs", {"playlist": "p1"}) in ui.kyora.async_calls  # la lista de la última vez
    assert ("bluetooth.status", {}) in ui.kyora.async_calls


def test_each_shortcut_opens_its_place(built):
    ui = built
    for key, page in (("wifi", "wifi"), ("bluetooth", "bluetooth"), ("config", "config"), ("calendar", "clock")):
        ui.hud.bring_front()
        press(ui.side, key)
        assert ui.card.opened and ui.card.name == page and not ui.hud.front
    press(ui.side, "photos")
    assert ui.kyora.last() == [("system.open", {"key": "photos"})]
    press(ui.side, "notes")
    assert ui.kyora.last() == [("search.open_mode", {"mode": "notes"})]
    press(ui.side, "power")
    assert ui.kyora.last() == [("power.menu", {})]
    for key, asks in (("action:tasks", "tasks"), ("action:drives", "drives")):
        ui.scene._act(key)
        assert ui.kyora.last() == [("system.open", {"key": asks})]


def test_what_the_core_says_reaches_its_panel(built):
    ui, b = built, built.bridge
    b.state_changed.emit({"wifi": {"connected": True, "ssid": "Casa"}})
    b.devices_changed.emit({"volume": 30, "muted": True})
    b.bluetooth_result.emit({"on": True, "available": True, "devices": []})
    assert ui.side.wifi == "Casa" and ui.side.volume == 30 and ui.side.muted and ui.side.bluetooth == (True, "")
    b.music_result.emit({"kind": "songs", "playlist": "p1", "songs": [{"id": "v", "title": "x", "duration": 1, "state": "done"}]})
    assert ui.music.songs[0]["id"] == "v"
    b.family_event.emit({"kind": "threads", "threads": [{"member_id": "u0", "username": "Ana", "unread": 0}],
                         "locations": {"u0": {"sharing": True, "lat": 1.0, "lng": 2.0}}})
    assert ui.family.threads[0]["username"] == "Ana" and [n for _i, n, _p in ui.map.shown()] == ["Ana"]
    b.chat_event.emit({"kind": "connection", "state": "offline"})
    assert ui.server.state == ui.scene.facts["state"] == "offline"


def test_the_hologram_follows_the_panels(built):
    ui = built
    ui.server.choose_category("docs")
    assert ui.scene.core_view().focus.kind == "docs"
    ui.server._stop_looking()
    assert ui.scene.core_view().focus.kind == "pc"


def test_ctrl_shift_c_brings_the_desktop_with_the_keys_on_the_server(built):
    ui = built
    ui.bridge.server_toggle.emit()
    assert ui.hud.front and ("chat.refresh", {}) in ui.kyora.asked
    ui.hud.keyPressEvent(QKeyEvent(QEvent.KeyPress, Qt.Key_Tab, Qt.NoModifier))
    assert ui.server.category == "audio"


def test_the_map_opens_in_the_centre_and_a_click_in_the_void_closes_it(built):
    ui = built
    ui.map.store.ask = lambda *tile: None  # nada de red
    press(ui.family, "map")
    assert ui.map.isVisible()
    ui.hud.empty_clicked.emit()
    assert ui.map.isHidden()


def test_the_phone_takes_you_to_each_place(built):
    ui = built
    ui.map.store.ask = lambda *tile: None
    for level, cards in enumerate(deskMenu.CARDS):
        for card in cards:
            ui.bridge.control_desk.emit("open", {"level": level, "card": card.key})
    ui.bridge.control_desk.emit("open", {"level": 2, "card": "docs"})
    assert ui.hud.front and ui.server.category == "docs"
    ui.bridge.control_desk.emit("open", {"level": 1, "card": "map"})
    ui.bridge.control_desk.emit("act", {"key": "action:wifi"})
    assert ui.card.name == "wifi"
    ui.bridge.control_desk.emit("open", {"level": 0, "card": ""})
    assert ui.hud.front
    ui.bridge.control_desk.emit("close", {})
    assert not ui.hud.front


def test_the_settings_turn_the_sections_on_and_off_and_choose_the_apps(built):
    ui = built
    ui.scene._act("action:desk")
    page = ui.card.config
    assert ui.card.name == "config" and page.area == configpage.ESCRITORIO and page.desk.isVisible()
    assert page.filter.isHidden() and not page.grab().isNull()
    page.desk.set_section("music", False)
    page.desk.set_section("chat", False)
    assert ("config.set_section", {"key": "music", "on": False}) in ui.kyora.asked
    assert not ui.music.on and not ui.family.on and ui.server.on
    page.desk.set_section("music", True)
    assert ui.music.on
    page.desk.edit.setText("c")
    assert [r["id"] for r in page.desk.results] == ["calc", "cmd"]
    page.desk.eventFilter(page.desk.edit, QKeyEvent(QEvent.KeyPress, Qt.Key_Down, Qt.NoModifier))
    page.desk.eventFilter(page.desk.edit, QKeyEvent(QEvent.KeyPress, Qt.Key_Return, Qt.NoModifier))
    assert [a.id for a in ui.scene.featured_apps()] == ["cmd"] and [r["id"] for r in page.desk.results] == ["calc"]
    assert not page.desk.grab().isNull()
    page.desk.remove(0)
    assert len(ui.scene.featured_apps()) == 0
    page.desk.eventFilter(page.desk.edit, QKeyEvent(QEvent.KeyPress, Qt.Key_Tab, Qt.NoModifier))
    assert page.area == configpage.ATAJOS and page.desk.isHidden()


def test_the_switches_and_the_apps_fit_even_when_the_list_is_full(built):
    page = built.card.config
    built.scene._act("action:desk")
    desk = page.desk
    desk.items = [{"id": str(i), "name": f"App {i}"} for i in range(12)]
    desk.results = [{"id": f"r{i}", "name": f"Otra {i}"} for i in range(9)]
    switches, rows, field, found = desk.layout_rows()
    everything = [*switches, *rows, field, *found]
    assert all(desk.rect().contains(rect.toAlignedRect()) for rect in everything)
    assert all(a.intersected(b).isEmpty() for i, a in enumerate(everything) for b in everything[i + 1:])
    assert len(switches) == len(sections.SECTIONS) and len(rows) == 12


# ---------- los datos del menú y las partes de Windows ----------

def test_the_phone_menu_only_offers_what_the_pc_accepts():
    data = deskMenu.for_phone()
    assert [len(item["cards"]) for item in data["items"]] == [3, 3, 5, 5] and len(data["items"]) == protocol.MAX_LEVEL + 1
    for entry in (*data["quick"], *data["settings"]):
        assert f"action:{entry['key']}" in protocol.DESK_KEYS
    keys = {card.key for cards in deskMenu.CARDS for card in cards}
    assert set(deskMenu.TARGETS) <= keys
    assert {key for key, _n, _d in deskMenu.SECTIONS} == set(sections.SECTIONS)
    assert deskMenu.target(2, "") == "server:" and deskMenu.target(0, "") == "" and deskMenu.target(1, "family") == ""


def test_windows_parts_are_a_closed_list(monkeypatch):
    opened = []
    monkeypatch.setattr(launch.os, "startfile", lambda target, **k: opened.append((target, k["arguments"])), raising=False)
    for key in launch.PARTS:
        launch.open_part(key)
    assert [target for target, _a in opened] == ["taskmgr.exe", "explorer.exe", "ms-photos:"]
    with pytest.raises(ValueError):
        launch.open_part("cmd.exe")
