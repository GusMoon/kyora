"""La barra de tareas mientras Kyora corre: «ocultar automáticamente» (Windows deja toda la pantalla y lo maximizado no
salta), escondida, y al salir todo como estaba. Sin tocar Windows: la barra es de mentira."""
import json

import pytest

from kyora.system import win32 as kw

TRAY = 111


class Bar:
    """La barra de Windows de mentira: su estado de «ocultar automáticamente», si se ve y el área de trabajo."""

    def __init__(self, autohide):
        self.state = kw.ABS_AUTOHIDE if autohide else 0
        self.visible = True
        self.sets = []
        self.areas = []

    def appbar(self, message, hwnd, state=0):
        if message == kw.ABM_SETSTATE:
            self.state = state
            self.sets.append(state)
        return self.state


@pytest.fixture
def make(tmp_path, monkeypatch):
    def build(autohide):
        bar = Bar(autohide)
        monkeypatch.setattr(kw, "data_dir", lambda: tmp_path)
        monkeypatch.setattr(kw, "_appbar", bar.appbar)
        monkeypatch.setattr(kw.win32gui, "FindWindow", lambda cls, title: TRAY)
        monkeypatch.setattr(kw.win32gui, "FindWindowEx",
                            lambda parent, after, cls, title: TRAY if cls == "Shell_TrayWnd" and not after else 0)
        monkeypatch.setattr(kw.win32gui, "IsWindowVisible", lambda hwnd: bar.visible)
        monkeypatch.setattr(kw.win32gui, "ShowWindow", lambda hwnd, how: setattr(bar, "visible", how != 0))
        monkeypatch.setattr(kw.Taskbar, "_set_work_area", staticmethod(bar.areas.append))
        return bar, kw.Taskbar()

    return build


def test_without_autohide_it_turns_it_on_and_puts_it_back_on_exit(make, tmp_path):
    bar, taskbar = make(autohide=False)
    taskbar.hide()
    assert bar.state & kw.ABS_AUTOHIDE and not bar.visible
    assert json.loads((tmp_path / "taskbar_autohide.json").read_text()) == {"autohide": False}
    bar.visible = True                                                   # Explorer la vuelve a enseñar
    taskbar.keep_hidden()
    assert not bar.visible and len(bar.sets) == 1                        # solo se esconde: no se vuelve a ajustar
    taskbar.restore()
    assert not bar.state & kw.ABS_AUTOHIDE and bar.visible
    assert not (tmp_path / "taskbar_autohide.json").exists() and bar.areas == []


def test_with_autohide_already_on_nothing_changes_and_the_work_area_is_never_set(make):
    bar, taskbar = make(autohide=True)
    taskbar.hide()
    taskbar.keep_hidden()
    taskbar.restore()
    assert bar.sets == [] and bar.areas == [] and bar.state & kw.ABS_AUTOHIDE and bar.visible


def test_after_a_crash_the_rescue_gives_back_what_you_had(make, tmp_path):
    bar, taskbar = make(autohide=False)
    taskbar.hide()                                                       # y Kyora se cierra mal
    again = kw.Taskbar()
    again.hide()                                                         # lo apuntado no se pisa con lo de ahora
    assert json.loads((tmp_path / "taskbar_autohide.json").read_text()) == {"autohide": False}
    kw.Taskbar().restore(force=True)
    assert not bar.state & kw.ABS_AUTOHIDE and bar.visible


@pytest.mark.parametrize(("autohide", "applied"), [(False, [[0, 0, 1920, 1032]]), (True, [])])
def test_a_work_area_left_by_an_older_version_is_cleaned_up(make, tmp_path, autohide, applied):
    bar, _ = make(autohide=autohide)
    (tmp_path / "workarea.json").write_text("[0, 0, 1920, 1032]")
    kw.Taskbar().restore(force=True)
    assert bar.areas == applied and not (tmp_path / "workarea.json").exists()
