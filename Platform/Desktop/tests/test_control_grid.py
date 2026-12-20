"""La cuadrícula del Control del móvil en la PC: dónde caen las celdas y cómo sigue al dedo (Qt fuera de pantalla)."""
from PySide6.QtCore import QRectF
from PySide6.QtGui import QImage
from PySide6.QtWidgets import QApplication

from kyora.ui import control_grid
from kyora.ui.theme import THEME
from kyora.ui.win import ScreenMap

app = QApplication.instance() or QApplication([])
AREA = (0, 0, 800, 600)


def overlay():
    return control_grid.GridOverlay(THEME.for_desk(), ScreenMap(app.primaryScreen()), lambda: AREA)


def test_the_cells_are_a_rectangle_of_the_work_area_in_any_order():
    area = QRectF(100, 50, 800, 600)
    assert control_grid.cell_rect(area, 4, 3, 0, 0, 0, 0) == QRectF(100, 50, 200, 200)
    assert control_grid.cell_rect(area, 4, 3, 3, 2, 1, 1) == QRectF(300, 250, 600, 400)


def test_the_grid_opens_follows_the_finger_and_closes():
    grid = overlay()
    assert not grid.shown
    grid.on_step("hover", {"c0": 0, "r0": 0, "c1": 1, "r1": 1})  # sin abrir, no hace nada
    assert grid.cells is None
    grid.on_step("open", {"cols": 4, "rows": 3, "hwnd": 7})
    assert grid.shown and (grid.cols, grid.rows) == (4, 3) and grid.cells is None
    grid.on_step("hover", {"c0": 1, "r0": 0, "c1": 2, "r1": 1})
    assert grid.cells == (1, 0, 2, 1)
    image = QImage(grid.size(), QImage.Format_ARGB32)
    image.fill(0)
    grid.render(image)  # se pinta sin fallar
    assert image.pixelColor(10, 10).alpha() > 0  # oscurece el área de trabajo
    grid.on_step("close", {})
    assert not grid.shown and grid.cells is None and not grid.isVisible()
