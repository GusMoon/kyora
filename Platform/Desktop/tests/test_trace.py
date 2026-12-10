"""El trazado de los componentes al aparecer y al irse (Qt fuera de pantalla)."""
from PySide6.QtCore import QPoint
from PySide6.QtWidgets import QApplication, QWidget

from kyora.ui.theme import THEME
from kyora.ui.trace import Trace

app = QApplication.instance() or QApplication([])


def test_it_traces_in_quickly_in_place_and_leaves_calling_back():
    window = QWidget()
    window.theme = THEME
    trace = Trace(window)
    assert trace.enter_ms <= 200 and trace.leave_ms <= 120               # rápido: sin latencia
    trace.enter(QPoint(256, 128))
    assert window.pos() == QPoint(256, 128) and trace.drawn < 1.0       # en su sitio desde el principio
    trace.settle()
    assert trace.drawn == 1.0 and window.windowOpacity() == 1.0
    done = []
    trace.leave(lambda: done.append(True))
    trace._tween._ms = 1                                               # pasó el tiempo de la salida
    trace._tween._clock.restart()
    while trace._tween._clock.elapsed() < 2:
        pass
    trace._tween._step()
    assert done == [True] and trace.drawn == 0.0
