"""Las ventanas emergentes: centradas en la cuadrícula, del tamaño de su contenido y una a la vez (Qt fuera de
pantalla)."""
from PySide6.QtCore import QEvent, QRect, Qt
from PySide6.QtGui import QKeyEvent
from PySide6.QtWidgets import QApplication

from kyora.ui import hud, popcard
from kyora.ui.desknotice import DesktopNotice
from kyora.ui.theme import THEME
from kyora.ui.win import ScreenMap

app = QApplication.instance() or QApplication([])


def make():
    calls = []
    card = popcard.CardWindow(THEME, ScreenMap(app.primaryScreen()), lambda action, **k: calls.append((action, k)),
                              lambda: {"hotkeys": {}})
    return card, calls


def test_popup_rect_is_centered_with_its_sides_on_the_grid():
    for width, height in ((1366, 768), (1920, 1080), (2560, 1440)):
        screen = QRect(0, 0, width, height)
        rect = hud.popup_rect(screen, 396, 300, THEME)
        origin = hud.grid_origin(width, THEME).x()
        step = THEME.grid_step
        assert rect.width() >= 396 and rect.height() >= 300 and rect.width() % (2 * step) == 0
        assert (rect.x() - origin) % step == 0 and (rect.x() + rect.width() - origin) % step == 0
        assert rect.y() % step == 0 and abs(rect.x() + rect.width() / 2 - width // 2) < 1


def test_one_page_at_a_time_and_esc_closes_it():
    card, calls = make()
    seen = []
    card.visibility.connect(seen.append)
    card.show_page("wifi")
    assert card.opened and card.stack.currentWidget() is card.wifi
    card.show_page("config")                              # otra: la misma ventana cambia de página
    assert card.stack.currentWidget() is card.config and seen == [True]
    assert card.width() >= card.config.width() and card.height() >= card.config.height() + THEME.card_head
    card.keyPressEvent(QKeyEvent(QEvent.KeyPress, Qt.Key_Escape, Qt.NoModifier))
    assert not card.opened and seen == [True, False] and calls[-1] == ("wm.refocus", {})
    card.toggle("clock")
    assert card.opened and card.name == "clock"
    card.toggle("clock")
    assert not card.opened
    card.hide()


def test_it_grows_with_its_content():
    card, _ = make()
    card.show_page("wifi")
    empty = card.height()
    networks = [{"ssid": f"Red {i}", "signal": 80, "secured": True, "has_profile": False, "connected": False,
                 "supported": True} for i in range(7)]
    card.wifi.on_result({"kind": "networks", "networks": networks})
    assert card.height() > empty
    card.show_page("bluetooth")
    none = card.height()
    card.bluetooth.on_result({"available": True, "on": True,
                              "devices": [{"name": f"Equipo {i}", "connected": False} for i in range(8)]})
    assert card.height() > none
    card.close_card(refocus=False)
    card.hide()


def test_the_desktop_notice_follows_the_change_of_desktop():
    notice = DesktopNotice(THEME, ScreenMap(app.primaryScreen()))
    notice.peek([{"index": 0, "active": False}, {"index": 1, "active": False}, {"index": 2, "active": True}])
    assert notice.shown and notice.count == 3 and notice.active == 2 and notice._at == 0
    notice.follow(0.5)
    assert notice._at == 1.0
    notice.follow(1.0)
    assert notice._at == 2.0
    notice.grab()
    notice.dismiss()
    assert not notice.shown
    notice.hide()
