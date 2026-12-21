"""La escena del escritorio: el reactor es lo único que hay (los paneles van aparte). Sus piezas se encienden bajo el cursor y
abren lo suyo, el holograma sigue a lo que se mira, sigue la conexión y el móvil, y solo se mueve lo que alguien ve (Qt fuera de
pantalla)."""
import datetime

from PySide6.QtCore import QEvent, QPointF, QRect, QRectF, Qt
from PySide6.QtGui import QMouseEvent
from PySide6.QtWidgets import QApplication

from kyora.ui import deskCore, deskGrid, deskScene, hudscreen
from kyora.ui.theme import THEME

app = QApplication.instance() or QApplication([])
SIZE = (1536, 864)
NOW = datetime.datetime(2026, 11, 30, 18, 42)
APPS = [{"id": f"app{i}", "name": f"App {i}"} for i in range(3)]


class Screen:
    geometry = QRect(0, 0, *SIZE)
    dpr = 1.0


class Core:
    def __init__(self, devices=None, state="online"):
        self.calls, self.devices, self.state = [], devices, state

    def __call__(self, action, **payload):
        self.calls.append((action, payload))
        if action == "chat.devices":
            return self.devices or {"ok": True, "data": []}
        if action == "chat.history":
            return {"ok": True, "data": {"messages": [], "state": self.state, "usage": 0, "limit": 1_000_000_000}}
        return {"ok": True, "data": None}


def desk(devices=None, state="online", awake=True, apps=None):
    core = Core(devices, state)
    hud = hudscreen.HudScreen(THEME, Screen(), lambda action, **k: None, wallpaper_path=lambda: "", clock=lambda: NOW)
    sight = {"awake": awake, "acts": [], "now": 10.0}
    scene = deskScene.DeskScene(THEME, hud, core, act=sight["acts"].append, awake=lambda: sight["awake"], run=lambda job: job(),
                                clock=lambda: sight["now"], wall=lambda: NOW)
    scene.set_fact("apps", list(apps or []))
    hud.attach_layer(scene)
    hud.resize(*SIZE)
    scene.load_state()
    app.processEvents()
    return scene, core, hud, sight


def mouse(widget, point, kind):
    QApplication.sendEvent(widget, QMouseEvent(kind, QPointF(point), QPointF(point), Qt.LeftButton, Qt.LeftButton, Qt.NoModifier))


def click(widget, point):
    mouse(widget, point, QEvent.MouseButtonPress)
    mouse(widget, point, QEvent.MouseButtonRelease)


def move(widget, point):
    QApplication.sendEvent(widget, QMouseEvent(QEvent.MouseMove, QPointF(point), QPointF(point), Qt.NoButton, Qt.NoButton,
                                               Qt.NoModifier))


def spot(scene, x, y):
    """Un punto dado en las unidades del reactor, en la pantalla."""
    return deskCore.to_screen(scene.core_plan(), QRectF(x, y, 0, 0)).topLeft()


def app_spot(scene, slot):
    centre = deskCore.row_rect(slot).center()
    return spot(scene, centre.x(), centre.y())


def test_the_scene_is_the_whole_screen_and_does_not_keep_the_keys():
    scene, _core, hud, _ = desk()
    assert scene.parentWidget() is hud and scene.geometry() == hud.rect() and scene.shown
    assert not scene.handle_key(None) and not hud.grab().isNull()


def test_the_cursor_lights_a_featured_app_and_a_click_opens_it():
    scene, _core, _hud, sight = desk(apps=APPS)
    for slot, data in enumerate(APPS):
        point = app_spot(scene, slot)
        move(scene, point)
        assert scene.hover_zone == f"app:{slot}" and scene.cursor().shape() == Qt.PointingHandCursor
        assert not scene.grab().isNull()  # (con su icono)
        click(scene, point)
        assert sight["acts"][-1] == f"app:{data['id']}"


def test_each_piece_lights_up_and_opens_its_own_window():
    scene, _core, _hud, sight = desk(apps=APPS)
    for piece, opens, at in (("diagnosis", "action:tasks", (-200, 20)), ("disk", "action:drives", (-90, 129)),
                             ("devices", "action:bluetooth", (140, 80))):
        point = spot(scene, *at)
        move(scene, point)
        assert scene.hover_zone == f"piece:{piece}" and not scene.grab().isNull()
        click(scene, point)
        assert sight["acts"][-1] == opens


def test_releasing_somewhere_else_does_nothing():
    scene, _core, _hud, sight = desk(apps=APPS)
    mouse(scene, app_spot(scene, 0), QEvent.MouseButtonPress)
    mouse(scene, app_spot(scene, 1), QEvent.MouseButtonRelease)
    assert sight["acts"] == []


def test_the_empty_list_goes_to_the_settings_to_fill_it():
    scene, _core, _hud, sight = desk()
    click(scene, app_spot(scene, 0))
    assert sight["acts"] == ["action:desk"]


def test_an_empty_row_and_the_rest_of_the_reactor_belong_to_the_desktop():
    scene, _core, _hud, sight = desk(apps=APPS)
    for at in (app_spot(scene, 5), scene.core_plan().center, QPointF(60, 60)):
        move(scene, at)
        assert scene.hover_zone == ""
        event = QMouseEvent(QEvent.MouseButtonPress, at, at, Qt.LeftButton, Qt.LeftButton, Qt.NoModifier)
        scene.mousePressEvent(event)
        assert not event.isAccepted()
    assert sight["acts"] == []


def test_the_title_is_painted_in_the_right_column():
    scene, *_ = desk()
    assert scene.title_box() == deskGrid.grid(*SIZE).title
    image = scene.grab().toImage()
    box = scene.title_box().toAlignedRect()
    lit = [image.pixelColor(x, y).lightness() for x in range(box.left(), box.right(), 3) for y in range(box.top(), box.bottom(), 2)]
    assert max(lit) > 120


def test_the_hologram_follows_what_is_being_seen():
    scene, *_ = desk()
    assert scene.core_view().focus.kind == "pc"
    scene.set_focus(deskCore.Focus("music", "Iron Man", ("Suena ahora",)))
    assert scene.core_view().focus.title == "Iron Man"
    for now in (0.0, 0.2, 5.0):  # a mitad del cambio también se pinta
        scene.now = now
        assert not scene.grab().isNull()
    scene.set_focus(None)
    assert scene.core_view().focus.kind == "pc"


def test_the_scene_asks_for_the_phone_and_follows_the_connection():
    seen = {"ok": True, "data": [{"device": "movil", "online": True, "age_seconds": 3, "info": {}}]}
    scene, core, hud, _ = desk(devices=seen, state="offline")
    assert scene.facts["state"] == "offline" and scene.facts["usage"] == (0, 1_000_000_000)
    hud.show()
    app.processEvents()
    assert ("chat.devices", {}) in core.calls and scene.facts["presence"] == seen
    scene.on_event({"kind": "connection", "state": "online"})
    scene.on_event({"kind": "usage", "bytes": 5_000_000, "limit": 1_000_000_000})
    assert scene.facts["state"] == "online" and scene.facts["usage"] == (5_000_000, 1_000_000_000)
    hud.hide()


def test_the_reactor_follows_the_audio_smoothly_and_only_while_it_is_seen():
    class Source:
        peak = (0.0, 0.0)

        def levels(self):
            return self.peak

    source = Source()
    scene, _core, hud, sight = desk()
    hud.show()
    app.processEvents()
    scene._audio_source = source
    scene.pulse()
    assert scene.sound == [0.0, 0.0] and scene.watched
    source.peak = (0.2, 0.05)
    for _ in range(2):
        sight["now"] += 0.05
        scene.pulse()
    assert 0.3 < scene.sound[0] <= deskCore.shape(0.2) and scene.sound[1] > 0.0
    source.peak = (0.0, 0.0)
    sight["now"] += 0.05
    scene.pulse()
    assert scene.sound[0] > 0.0  # cae despacio
    sight["awake"] = False
    scene._awake_at = -10.0
    assert scene.pulse() is False and not scene.watched  # el medidor de audio se duerme cuando nadie ve el reactor
    hud.hide()
    assert scene.pulse() is False


def test_the_wave_only_repaints_its_band():
    scene, _core, hud, sight = desk()
    hud.show()
    app.processEvents()
    whole = scene.width() * scene.height()
    areas = []
    for _ in range(300):
        sight["now"] += 0.05
        scene._move_wave()
        scene.now = sight["now"] - 10
        if scene._wave_at is not None:
            areas.append(sum(r.width() * r.height() for r in scene._wave_at))
    assert areas and max(areas) < whole * 0.35
    hud.hide()
