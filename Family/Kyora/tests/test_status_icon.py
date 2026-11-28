"""Los iconos de estado (Qt, fuera de pantalla): los usa la página de Música."""
from PySide6.QtWidgets import QApplication

from kyora.ui.status_icon import status_pixmap
from kyora.ui.theme import THEME

app = QApplication.instance() or QApplication([])


def test_status_icons_paint_for_the_four_states():
    images = [status_pixmap(THEME, status, 24).toImage() for status in ("pending", "doing", "review", "done")]
    assert all(not image.isNull() for image in images)
    assert all(images[i] != images[j] for i in range(4) for j in range(i + 1, 4))  # cada estado, su estilo
