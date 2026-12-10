"""Las piezas HUD: el marco de los componentes, los corchetes y los medidores (Qt fuera de pantalla)."""
from datetime import datetime

from PySide6.QtCore import QPointF, QRect, QRectF, Qt
from PySide6.QtGui import QColor, QImage, QPainter
from PySide6.QtWidgets import QApplication

from kyora.ui import hud
from kyora.ui.theme import THEME, contrast

app = QApplication.instance() or QApplication([])


def painted(fn, width=120, height=80):
    image = QImage(width, height, QImage.Format_ARGB32_Premultiplied)
    image.fill(QColor(Qt.transparent))
    p = QPainter(image)
    result = fn(p)
    p.end()
    return image if result is None else (image, result)


def light(image, x, y):
    return image.pixelColor(x, y).lightness()


def test_the_backdrop_is_plain_graphite_without_grid_or_dots():
    image = painted(lambda p: hud.paint_backdrop(p, QRectF(0, 0, 100, 40), THEME), width=100)
    colors = {image.pixelColor(x, y).name() for x in range(100) for y in range(40)}
    assert colors == {QColor(THEME.frame).name()}                      # liso: sin líneas ni puntitos
    assert image.pixelColor(10, 60).alpha() == 0                        # no se sale de la pieza


def test_the_panel_has_two_cut_corners_and_two_square_ones():
    points = hud.outline_points(QRectF(0, 0, 200, 100), 14)
    assert len(points) == 6                                              # arriba a la derecha y abajo a la izquierda
    assert len(hud.outline_points(QRectF(0, 0, 200, 100), 0)) == 4
    image = painted(lambda p: hud.paint_panel(p, QRectF(0, 0, 300, 160), THEME, "Buscar", "Algo", "SRCH-01"),
                    width=300, height=160)
    assert image.pixelColor(298, 1).alpha() == 0                        # la esquina cortada queda vacía
    assert image.pixelColor(1, 158).alpha() == 0
    assert image.pixelColor(2, 2).alpha() > 0 and image.pixelColor(297, 157).alpha() > 0


def test_popup_rect_goes_between_the_clock_and_the_band_and_never_leaves_the_screen():
    for width, height in ((1366, 768), (1920, 1080), (1536, 864)):
        screen = QRect(0, 0, width, height)
        top, bottom = hud.free_zone(screen, THEME)
        rect = hud.popup_rect(screen, 600, 300, THEME)
        assert abs(rect.center().x() - width / 2) <= 1 and rect.size().width() == 600
        assert rect.top() >= top and rect.bottom() <= bottom             # no tapa la hora ni la banda
        huge = hud.popup_rect(screen, 5000, 5000, THEME)
        assert screen.contains(huge)


def test_brackets_paint_only_the_corners_asked_for():
    image = painted(lambda p: hud.paint_brackets(p, QRectF(0, 0, 120, 80), "#ff0000", THEME, ("tl",), inset=0))
    assert image.pixelColor(3, 0).red() == 255 and image.pixelColor(0, 8).red() == 255
    assert image.pixelColor(116, 0).alpha() == 0 and image.pixelColor(116, 79).alpha() == 0


def test_the_wifi_page_follows_a_new_accent():
    from kyora.ui.wifi_panel import WifiPage

    page = WifiPage(THEME, lambda *a, **k: None)
    before = page.styleSheet()
    page.retheme(THEME.with_accent("#35d4ff"))
    assert page.styleSheet() != before and "53, 212, 255" in page.styleSheet()


def test_segments_light_in_proportion_and_survive_missing_data():
    assert [hud.lit_segments(v, 10) for v in (None, 0, 1, 50, 99, 100, 140)] == [0, 0, 1, 5, 10, 10, 10]
    image, lit = painted(lambda p: hud.paint_segments(p, QRectF(0, 0, 118, 6), 50, THEME), width=118, height=6)
    assert lit == 5 and image.pixelColor(2, 3).alpha() == 255 and image.pixelColor(115, 3).alpha() < 255


def test_gauges_and_dials_accept_the_extremes():
    def draw(p):
        for i, value in enumerate((None, 0, 100, 250)):
            hud.paint_gauge(p, QPointF(30 + 60 * i, 40), 28, value, THEME, text="1")
        hud.paint_clock_dial(p, QPointF(270, 40), 28, datetime(2026, 11, 26, 23, 59, 59), THEME, seconds=True)
        hud.paint_reticle(p, QPointF(330, 40), 20, THEME)

    image = painted(draw, width=360)
    assert image.pixelColor(270, 40).alpha() > 0


def test_switch_and_check_show_their_state():
    off = painted(lambda p: hud.paint_switch(p, QRectF(0, 0, 44, 22), False, THEME), width=44, height=22)
    on = painted(lambda p: hud.paint_switch(p, QRectF(0, 0, 44, 22), True, THEME), width=44, height=22)
    assert on.pixelColor(31, 11) == QColor(THEME.gold) and off.pixelColor(11, 11) == QColor(THEME.dim)
    checked = painted(lambda p: hud.paint_check(p, QRectF(0, 0, 18, 18), True, THEME), width=18, height=18)
    assert checked.pixelColor(3, 3) == QColor(THEME.gold)


def test_signal_bars_follow_the_percentage():
    lit = [painted(lambda p, v=v: hud.paint_signal(p, QRectF(0, 0, 18, 14), v, THEME))[1] for v in (0, 10, 60, 100)]
    assert lit == [0, 1, 3, 4]


def test_text_stays_readable_with_any_accent():
    for accent in ("#1e4fd0", "#c8102e", "#e3b25a", "#d1d1d1", "#3b0a8c"):
        theme = THEME.with_accent(accent)
        assert contrast(theme.accent_text, theme.card) >= 4.5
        assert contrast(theme.on_accent, theme.gold) >= 3
    assert contrast(THEME.ink, THEME.card) >= 7 and contrast(THEME.dim, THEME.card) >= 4.5
