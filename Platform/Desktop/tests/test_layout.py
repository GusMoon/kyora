"""La geometría del gestor: el rectángulo, la ventana vecina hacia un lado y el desplazamiento al cambiar de
escritorio."""
from kyora.core.layout import Rect, neighbor, slide_offset


def test_rect_measures_and_contains():
    r = Rect(10, 20, 110, 70)
    assert (r.width, r.height, r.center) == (100, 50, (60.0, 45.0))
    assert r.contains(10, 20) and not r.contains(110, 20)


def test_neighbor_directions_in_three_windows():
    # la principal a la izquierda y dos apiladas a la derecha
    slots = [Rect(0, 0, 960, 1080), Rect(960, 0, 1920, 540), Rect(960, 540, 1920, 1080)]
    assert neighbor(slots, 0, "right") in (1, 2)
    assert neighbor(slots, 1, "left") == 0
    assert neighbor(slots, 2, "left") == 0
    assert neighbor(slots, 1, "down") == 2
    assert neighbor(slots, 2, "up") == 1
    assert neighbor(slots, 0, "left") is None
    assert neighbor(slots, 0, "up") is None


def test_slide_offset_moves_everything_one_screen_height():
    area = Rect(0, 0, 1920, 1080)
    assert slide_offset(1, area) == (0, -1080)
    assert slide_offset(-1, area) == (0, 1080)
