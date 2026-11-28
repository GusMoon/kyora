"""El escritorio de Kyora: el reactor con la hora y el clima, las apps por escritorio, las pestañas de los escritorios
y los porcentajes del equipo (Qt fuera de pantalla)."""
import math
from itertools import combinations

from PySide6.QtCore import QEvent, QPoint, QPointF, Qt
from PySide6.QtGui import QKeyEvent, QMouseEvent
from PySide6.QtWidgets import QApplication

from kyora.ui import hudscreen, reactor, windrag
from kyora.ui.theme import THEME
from kyora.ui.win import ScreenMap

app = QApplication.instance() or QApplication([])

DEVICES = {"cpu": 34, "ram": 95, "disk": 40, "battery": 83, "plugged": False, "volume": 45, "muted": False,
           "brightness": 70}
WEATHER = {"icon": "sun", "temp": 28, "text": "Despejado", "place": "Mérida", "hours": []}


def apps(per_desktop):
    """`per_desktop` = cuántas apps en cada escritorio."""
    return [{"hwnd": 100 * (d + 1) + i, "app": f"App {i}", "title": "Ventana", "exe": "", "index": d}
            for d, count in enumerate(per_desktop) for i in range(count)]


def state(per_desktop=(2, 1), active=0, visible=(100,)):
    return {"desktops": [{}] * len(per_desktop), "active": active, "apps": apps(per_desktop),
            "visible": [{"hwnd": h} for h in visible]}


def make(width=1366, height=768):
    calls = []
    desk = hudscreen.HudScreen(THEME, ScreenMap(app.primaryScreen()), lambda action, **k: calls.append((action, k)),
                               wallpaper_path=lambda: "")
    desk.resize(width, height)
    return desk, calls


def click(desk, at):
    for kind, handler in ((QEvent.MouseButtonPress, desk.mousePressEvent),
                          (QEvent.MouseButtonRelease, desk.mouseReleaseEvent)):
        handler(QMouseEvent(kind, at, at, Qt.LeftButton, Qt.LeftButton, Qt.NoModifier))


def test_it_paints_with_full_partial_and_missing_data():
    desk, _ = make()
    assert not desk.grab().isNull() and desk.metrics() == []
    desk.on_devices(DEVICES)
    desk.on_weather(WEATHER)
    desk.on_state(state())
    assert not desk.grab().isNull()
    desk.on_devices({"ram": 50})
    desk.on_weather({"error": "Sin conexión"})
    desk.on_state({})
    assert not desk.grab().isNull() and desk.desktop == (0, 1)


def test_the_metrics_flag_high_use_and_a_muted_volume():
    desk, _ = make()
    desk.on_devices({**DEVICES, "muted": True, "plugged": True})
    rows = {key: (label, value, warn) for key, label, value, warn in desk.metrics()}
    assert rows["ram"][2] and not rows["cpu"][2]
    assert rows["volume"][:2] == ("Silencio", 0) and rows["battery"][0] == "Cargando"
    assert set(rows) == set(reactor.METRIC_SLOTS)


def test_the_desktop_ring_splits_into_as_many_parts_as_desktops():
    g = reactor.Geometry(1366, 768)
    for count in (1, 2, 3, 6):
        arcs = [g.desktop_arc(i, count) for i in range(count)]
        assert all(math.isclose(span, 360 / count - reactor.GAP) for _, span in arcs)
        for i, (start, span) in enumerate(arcs):
            middle = g.at((reactor.DESK_IN + reactor.DESK_OUT) / 2, start + span / 2)
            assert g.desktop_under(middle, count) == i


def test_each_app_sits_inside_its_desktop_arc_without_overlapping():
    for width, height in ((1366, 768), (1920, 1080)):
        g = reactor.Geometry(width, height)
        spots = g.spots(apps((4, 1, 3)), 3)
        assert len(spots) == 8
        for spot in spots:
            start, span = g.desktop_arc(spot.desktop, 3)
            assert (g.polar(spot.center)[1] - start) % 360 <= span
        for a, b in combinations(spots, 2):
            assert math.dist(a.center.toTuple(), b.center.toTuple()) >= a.size - 0.5


def test_apps_that_do_not_fit_are_counted():
    g = reactor.Geometry(1366, 768)
    spots = g.spots(apps((40, 1)), 2)
    more = [s for s in spots if s.kind == "more"]
    shown = [s for s in spots if s.kind == "win" and s.desktop == 0]
    assert len(more) == 1 and more[0].count == 40 - len(shown) and more[0].name == "desk:0"
    for a, b in combinations(spots, 2):
        assert math.dist(a.center.toTuple(), b.center.toTuple()) >= a.size - 0.5


def test_the_reactor_and_its_labels_fit_on_the_screen():
    for width, height in ((1366, 768), (1920, 1080), (1536, 864)):
        g = reactor.Geometry(width, height)
        assert g.bounds().top() >= 0 and g.bounds().bottom() <= height
        for degrees in reactor.METRIC_SLOTS.values():
            x = g.at(reactor.LABEL, degrees).x()
            assert 150 <= x <= width - 150


def test_clicking_an_app_a_desktop_or_the_core():
    desk, calls = make()
    pages = []
    desk.open_page.connect(pages.append)
    desk.on_state(state(per_desktop=(2, 1)))
    g = desk.layout_now()
    spot = next(s for s in desk.spots() if s.name == "win:200")          # una del otro escritorio
    click(desk, spot.center)
    assert calls[-1] == ("search.launch", {"kind": "window", "id": 200})
    start, span = g.desktop_arc(1, 2)
    click(desk, g.at((reactor.DESK_IN + reactor.DESK_OUT) / 2, start + span / 2))
    assert calls[-1] == ("desktop.switch", {"index": 1})
    click(desk, g.center)
    assert pages == ["clock"]


def test_it_stays_when_clicked_and_esc_sends_it_back():
    desk, calls = make()
    cleared = []
    desk.empty_clicked.connect(lambda: cleared.append(True))
    desk.show()
    click(desk, QPointF(5, 5))                                           # en vacío: cierra lo emergente y se queda
    assert cleared and desk.isVisible()
    desk.toggle()
    assert desk.front
    desk.keyPressEvent(QKeyEvent(QEvent.KeyPress, Qt.Key_Escape, Qt.NoModifier))
    assert not desk.front and desk.isVisible() and calls[-1] == ("wm.refocus", {})
    desk.hide()


def test_dragging_an_app_of_this_desktop_drops_it_where_it_is_released(monkeypatch):
    monkeypatch.setattr(windrag, "button_down", lambda: True)            # el botón sigue pulsado mientras se arrastra
    desk, calls = make()
    desk.on_state(state())
    desk.drag.start(desk.apps[0], QPoint(0, 0))
    desk.drag.drop(QPoint(600, 300))
    action, data = calls[-1]
    assert action == "wm.bring_to" and data["hwnd"] == 100 and data["x"] > 0
    calls.clear()
    desk.drag.start(desk.apps[0], QPoint(300, 300))
    desk.drag.drop(QPoint(310, 305))                                     # soltada donde se cogió: no pasa nada
    assert calls == []


def test_it_materializes_again_when_the_desktop_changes_or_no_window_is_left(monkeypatch):
    desk, _ = make()
    played = []
    monkeypatch.setattr(desk, "play", lambda: played.append(True))
    desk.on_state(state())                                               # el primero no cuenta
    desk.on_state(state())
    assert played == []
    desk.on_state(state(active=1, visible=(200,)))
    assert len(played) == 1
    desk.on_state(state(active=1, visible=()))
    assert len(played) == 2


def test_the_background_is_painted_once_per_wallpaper_and_theme():
    desk, _ = make()
    first = desk._background()
    assert desk._background() is first
    desk.retheme(THEME.with_accent("#35d4ff"))
    assert desk._background() is not first
