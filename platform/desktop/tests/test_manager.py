"""El gestor de ventanas: ventanas libres en escritorios virtuales (con un sistema de ventanas simulado)."""
import pytest
from fakes import FakeSystem

from kyora.core.actions import ActionError
from kyora.core.layout import Rect
from kyora.wm.manager import WindowManager

CONFIG = {}
HOME = Rect(100, 200, 900, 800)


class Clock:
    def __init__(self):
        self.now = 1000.0

    def __call__(self):
        return self.now


@pytest.fixture
def env():
    system = FakeSystem()
    clock = Clock()
    events = []
    manager = WindowManager(system, dict(CONFIG), notify=lambda: events.append(1), clock=clock)
    return system, manager, clock, events


def open_windows(system, manager, *hwnds, rect=HOME):
    """Ventanas que se van abriendo, cada una con su sitio; la última queda con el foco."""
    for h in hwnds:
        system.open(h, rect)
        manager.sync()


def placed(system):
    return [h for kind, h in system.calls if kind == "place"]


# ---------- libres: Kyora no las toca ----------

def test_any_number_of_windows_stays_where_the_user_put_them(env):
    system, m, _, _ = env
    open_windows(system, m, 1, 2, 3, 4, 5)
    assert m.desktops[0].windows == [1, 2, 3, 4, 5]
    assert placed(system) == [] and system.shown == {1, 2, 3, 4, 5}
    assert [w["hwnd"] for w in m.snapshot()["visible"]] == [1, 2, 3, 4, 5]
    assert system.borders == [1, 2, 3, 4, 5]                              # sin el borde nativo: van las escuadras


def test_moving_or_maximizing_with_the_mouse_is_respected(env):
    system, m, _, _ = env
    open_windows(system, m, 1, 2)
    system.rects[1] = Rect(-50, 10, 400, 500)
    system.maximize(2)
    m.sync()
    assert system.rects[1] == Rect(-50, 10, 400, 500) and 2 in system.maximized and placed(system) == []


def test_minimized_windows_stay_listed_and_are_not_hidden(env):
    system, m, _, events = env
    open_windows(system, m, 1, 2)
    events.clear()
    system.minimize(1)
    m.sync()
    state = m.snapshot()
    assert [w["hwnd"] for w in state["visible"]] == [2] and [w["hwnd"] for w in state["minimized"]] == [1]
    assert 1 in system.shown and events                                   # se avisa a la interfaz


def test_closed_windows_and_those_that_hide_themselves_are_forgotten(env):
    system, m, clock, _ = env
    open_windows(system, m, 1, 2, 3)
    system.kill(1)
    system.shown.discard(2)                                               # se va a la bandeja
    clock.now += 5
    m.sync()
    assert m.desktops[0].windows == [3]


def test_sync_is_quiet_when_nothing_changes(env):
    system, m, _, events = env
    open_windows(system, m, 1)
    events.clear()
    m.sync()
    assert events == []


# ---------- maximizar, minimizar, cerrar ----------

def test_maximize_toggles_and_minimize_acts_on_the_focused_window(env):
    system, m, _, _ = env
    open_windows(system, m, 1, 2)
    m.maximize_toggle()
    assert system.maximized == {2}
    m.maximize_toggle()
    assert system.maximized == set()
    m.minimize_focused()
    assert system.minimized == {2} and m.thumbnail(2) is not None


def test_the_shortcuts_never_act_on_another_window(env):
    system, m, _, _ = env
    open_windows(system, m, 1, 2)
    system.fg = 999                                                       # el foco está en algo que Kyora no gestiona
    m.maximize_toggle()
    m.minimize_focused()
    m.close_focused()
    assert system.maximized == set() and system.minimized == set() and system.closed == [] and placed(system) == []


def test_close_focused_close_window_and_close_all(env):
    system, m, _, _ = env
    open_windows(system, m, 1, 2)
    m.desktop_create()
    open_windows(system, m, 3)
    m.close_focused()
    assert system.closed == [3]
    system.closed.clear()
    assert m.close_all() == 3 and set(system.closed) == {1, 2, 3}
    with pytest.raises(ActionError):
        m.close_window(42)


# ---------- foco ----------

def test_focus_next_cycles_through_the_visible_windows(env):
    system, m, _, _ = env
    open_windows(system, m, 1, 2, 3)
    system.minimize(2)
    m.focus_next()
    assert system.fg == 1
    m.focus_next()
    assert system.fg == 3


def test_refocus_returns_to_the_last_used_visible_window(env):
    system, m, _, _ = env
    open_windows(system, m, 1, 2)
    system.fg = 1
    m.sync()
    system.fg = 999
    m.refocus()
    assert system.fg == 1
    system.minimize(1)
    system.fg = 999
    m.refocus()
    assert system.fg == 2


def test_focus_dir_goes_to_the_window_on_that_side(env):
    system, m, _, _ = env
    open_windows(system, m, 1, rect=Rect(0, 0, 400, 400))
    open_windows(system, m, 2, rect=Rect(500, 0, 900, 400))
    m.focus_dir("left")
    assert system.fg == 1
    with pytest.raises(ActionError):
        m.focus_dir("north")


# ---------- traer ventanas ----------

def test_activate_switches_desktop_and_restores(env):
    system, m, _, _ = env
    open_windows(system, m, 1)
    m.desktop_create()
    open_windows(system, m, 2)
    system.minimize(1)
    m.activate(1)
    assert m.active == 0 and system.fg == 1 and 1 not in system.minimized
    with pytest.raises(ActionError):
        m.activate(42)


def test_the_window_panel_lists_the_others_with_the_minimized_last(env):
    system, m, _, _ = env
    open_windows(system, m, 1, 2, 3)
    system.minimize(2)
    others = m.other_windows()
    assert [w["hwnd"] for w in others] == [1, 2] and [w["minimized"] for w in others] == [False, True]
    rect = m.switcher_rect()
    assert rect.width == 960 and rect.contains(960, 600)


def test_visible_windows_follow_the_z_order_when_the_system_knows_it(env):
    system, m, _, _ = env
    open_windows(system, m, 1, 2, 3)
    system.z_order = lambda hwnds: sorted(hwnds, reverse=True)
    system.minimize(2)
    assert m.visible_windows() == [3, 1]
    assert m.focused_window() == 3


# ---------- escritorios ----------

def test_switching_desktops_shows_before_hiding_and_keeps_each_window_as_it_was(env):
    system, m, _, _ = env
    open_windows(system, m, 1, 2)
    system.maximize(1)
    system.minimize(2)
    m.desktop_create()
    assert system.shown == set()
    open_windows(system, m, 3)
    system.calls.clear()
    m.desktop_switch(0)
    kinds = [kind for kind, _ in system.calls]
    assert kinds.index("hide") > kinds.index("show") and placed(system) == []
    assert system.shown == {1, 2} and system.maximized == {1} and system.minimized == {2}


def test_switch_to_next_index_creates_desktop_and_step_stops_at_the_ends(env):
    _, m, _, _ = env
    m.desktop_switch(1)
    assert len(m.desktops) == 2 and m.active == 1
    m.desktop_step(1)
    assert m.active == 1
    m.desktop_step(-1)
    m.desktop_step(-1)
    assert m.active == 0
    with pytest.raises(ActionError):
        m.desktop_switch(7)


def test_send_to_desktop_and_close_desktop_move_the_windows(env):
    system, m, _, _ = env
    open_windows(system, m, 1, 2)
    m.send_to_desktop(1)
    assert m.desktops[1].windows == [2] and 2 not in system.shown
    m.desktop_close(1)
    assert m.desktops[0].windows == [1, 2] and 2 in system.shown
    with pytest.raises(ActionError):
        m.desktop_close(0)


def test_rename_and_window_list_and_release_all(env):
    system, m, _, _ = env
    open_windows(system, m, 1)
    m.desktop_rename(0, "  Trabajo ")
    assert m.desktops[0].name == "Trabajo"
    with pytest.raises(ActionError):
        m.desktop_rename(0, "  ")
    m.desktop_create()
    row = m.window_list()[0]
    assert row["hwnd"] == 1 and row["desktop"] == "Trabajo" and row["exe"] == "C:/fake/App1.exe"
    assert m.release_all() == 1 and system.shown == {1}


def test_switching_desktop_captures_the_windows_it_hides_for_the_slide(env):
    system, m, _, _ = env
    slid = []
    system.slide = lambda payload: slid.append(payload) or True
    m.cfg = dict(CONFIG, light_mode=False)
    open_windows(system, m, 1)
    m.desktop_create()
    assert [c["hwnd"] for c in slid[-1]["old"]] == [1] and slid[-1]["new"] == []
    assert m.thumbnail(1) is not None
