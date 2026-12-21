"""El efecto holograma (el de Mobile) en las ventanas de Kyora y en el cambio de escritorio (Qt fuera de pantalla)."""
from itertools import pairwise

from PySide6.QtCore import QPoint
from PySide6.QtWidgets import QApplication, QWidget

from kyora.ui import hologram, transition
from kyora.ui.theme import THEME

app = QApplication.instance() or QApplication([])


class Window(QWidget):
    theme = THEME


def test_it_flickers_and_jumps_while_appearing_and_ends_sharp_in_place():
    assert hologram.glitch_opacity(0, 3) == 0 and hologram.glitch_opacity(1, 3) == 1
    assert hologram.glitch_shift(1, 3).isNull()
    seen = [hologram.glitch_opacity(i / 20, 3) for i in range(1, 20)]
    assert any(b < a for a, b in pairwise(seen))                        # parpadea: no sube de forma continua
    assert hologram.noise(3, 4) == hologram.noise(3, 4) and 0 <= hologram.noise(3, 4) <= 1


def test_it_leaves_quietly():
    seen = [hologram.quiet_opacity(1 - i / 20) for i in range(21)]
    assert seen[0] == 1 and seen[-1] == 0 and all(b <= a for a, b in pairwise(seen))
    assert abs(hologram.quiet_shift(0.0, 5).x()) <= hologram.SHAKE


def test_a_window_materializes_with_its_veil_and_settles_where_it_belongs():
    window = Window()
    window.resize(200, 100)
    effect = hologram.Hologram(window)
    window.show()
    effect.enter(QPoint(40, 50))
    effect._tween.stop()
    effect._set(0.4)
    assert effect.veil.isVisible() and effect.veil.geometry() == window.rect()
    window.grab()
    effect.settle()
    assert not effect.veil.isVisible() and window.pos() == QPoint(40, 50) and effect.shown == 1
    done = []
    effect.leave(lambda: done.append(True))
    effect._tween.stop()
    effect._set(0.0)
    effect._finished()
    assert done == [True]
    window.hide()


def test_the_change_of_desktop_fades_the_old_and_brings_the_new_one_after_another():
    assert transition.desktop_phases(0.0) == (1.0, 0.0)
    left, _ = transition.desktop_phases(transition.OUT_MS / transition.DESKTOP_MS)
    assert left == 0.0
    assert transition.desktop_phases(1.0, order=0) == (0.0, 1.0) and transition.desktop_phases(1.0, order=5)[1] == 1.0
    assert transition.desktop_phases(0.45, order=0)[1] > transition.desktop_phases(0.45, order=2)[1]
