"""El escritorio de Kyora: el fondo (casi negro sin cuadrícula, o el fondo de pantalla con su velo ligero), el aviso de
cada minuto para la hora y las capas y las ventanitas de los lados encima (Qt fuera de pantalla)."""
import datetime
from dataclasses import replace
from itertools import pairwise

from PySide6.QtCore import QEvent, QPointF, QRect, Qt, Signal
from PySide6.QtGui import QColor, QImage, QKeyEvent, QMouseEvent
from PySide6.QtWidgets import QApplication, QLineEdit, QWidget

from kyora.ui import deskInfo, dither, hudBackdrop, hudscreen
from kyora.ui.theme import THEME
from kyora.ui.win import ScreenMap

app = QApplication.instance() or QApplication([])

DEVICES = {"cpu": 34, "ram": 95, "ram_used": 15 * 1024 ** 3, "ram_total": 16 * 1024 ** 3, "disk": 40,
           "disk_used": 200 * 1024 ** 3, "disk_total": 500 * 1024 ** 3, "battery": 83}
WEATHER = {"icon": "sun", "temp": 28, "text": "Despejado", "place": "Mérida, México", "lat": 20.97, "lon": -89.62,
           "hours": []}
NOW = datetime.datetime(2026, 11, 30, 9, 5)
WALL = replace(THEME, desk_style="wallpaper")  # el escritorio con el fondo de pantalla en vez del fondo HUD


def make(width=1366, height=768):
    calls = []
    desk = hudscreen.HudScreen(THEME, ScreenMap(app.primaryScreen()), lambda action, **k: calls.append((action, k)),
                               wallpaper_path=lambda: "", clock=lambda: NOW)
    desk.resize(width, height)
    return desk, calls


def click(desk, at):
    for kind, handler in ((QEvent.MouseButtonPress, desk.mousePressEvent),
                          (QEvent.MouseButtonRelease, desk.mouseReleaseEvent)):
        handler(QMouseEvent(kind, at, at, Qt.LeftButton, Qt.LeftButton, Qt.NoModifier))


def test_the_clock_and_the_date_read_in_spanish():
    assert deskInfo.clock_text(NOW) == "09:05"
    assert deskInfo.date_text(NOW) == "lunes 30 de noviembre"
    assert deskInfo.coords_text(20.97, -89.62) == "20.9700° N   89.6200° O"
    assert deskInfo.coords_text(None, 1) == ""


def test_the_texts_of_location_weather_cpu_ram_and_storage_come_in_that_order():
    rows = deskInfo.columns(WEATHER, DEVICES)
    assert [r["label"] for r in rows] == ["UBICACIÓN", "CLIMA", "CPU", "RAM", "ALMACENAMIENTO"]
    assert rows[0]["value"] == "Mérida, México" and "N" in rows[0]["detail"]
    assert rows[1]["value"] == "28° C" and rows[1]["detail"] == "Despejado"
    assert rows[2]["value"] == "34 %" and not rows[2]["warn"]
    assert rows[3]["value"] == "95 %" and rows[3]["warn"] and rows[3]["detail"] == "15,0 / 16,0 GB"
    assert rows[4]["value"] == "40 %" and rows[4]["detail"] == "300,0 GB libres de 500,0"


def test_what_is_not_known_yet_shows_a_dash_and_a_weather_error_says_so():
    rows = deskInfo.columns(None, {})
    assert [r["value"] for r in rows] == ["—"] * 5 and all(r["percent"] is None for r in rows)
    rows = deskInfo.columns({"error": "Sin conexión"}, {"cpu": 5})
    assert rows[0]["value"] == "Sin ubicación" and rows[1]["detail"] == "Sin datos del clima"


def test_the_middle_of_the_desktop_has_no_text_only_the_dark_background():
    desk, _ = make(1366, 768)
    shot = desk.grab().toImage()
    for y in range(40, 140, 4):  # donde iba la hora: ahora nada (arriba solo está la muesca del marco)
        assert shot.pixelColor(683, y).lightness() < 40


def test_it_paints_the_background():
    desk, _ = make()
    assert not desk.grab().isNull()
    desk.retheme(THEME.for_desk())
    assert not desk.grab().isNull()


def test_the_wallpaper_is_only_lightly_veiled_and_even_all_the_way_down(tmp_path):
    wall = tmp_path / "fondo.png"
    image = QImage(320, 180, QImage.Format_RGB32)
    image.fill(QColor("#c0c0c0"))
    image.save(str(wall))
    desk = hudscreen.HudScreen(WALL, ScreenMap(app.primaryScreen()), lambda *a, **k: None,
                               wallpaper_path=lambda: str(wall), clock=lambda: NOW)
    desk.resize(800, 600)
    shot = desk._background().toImage()
    middle = shot.pixelColor(shot.width() // 2, shot.height() // 2)
    bottom = shot.pixelColor(shot.width() // 2, shot.height() - 3)
    assert middle.lightness() > 100  # el fondo se ve: el velo es ligero
    assert abs(bottom.lightness() - middle.lightness()) < 6  # ya no hay banda oscura abajo


def test_the_wallpaper_is_not_blurred(tmp_path):
    class Screen:
        geometry = QRect(0, 0, 800, 600)
        dpr = 1.0

    wall = tmp_path / "rayas.png"
    image = QImage(800, 600, QImage.Format_RGB32)
    for x in range(800):
        for y in range(600):
            image.setPixelColor(x, y, QColor("#ffffff" if (x // 20) % 2 == 0 else "#000000"))
    image.save(str(wall))
    desk = hudscreen.HudScreen(WALL, Screen(), lambda *a, **k: None, wallpaper_path=lambda: str(wall),
                               clock=lambda: NOW)
    desk.resize(800, 600)
    shot = desk._background().toImage()
    for row in (200, 580):
        assert shot.pixelColor(18, row).lightness() - shot.pixelColor(22, row).lightness() > 60  # nítido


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


def test_it_tells_the_clock_only_when_the_minute_changes():
    desk, _ = make()
    seen = []
    desk.minute_changed.connect(lambda: seen.append(desk.now()))
    desk._clock_tick()
    assert len(seen) == 1                                                # el primer minuto que ve
    desk._clock_tick()
    assert len(seen) == 1                                                # el mismo minuto: nada
    desk._clock = lambda: NOW + datetime.timedelta(minutes=1)
    desk._clock_tick()
    assert len(seen) == 2 and seen[-1] == NOW + datetime.timedelta(minutes=1)


def test_the_background_is_painted_once_per_wallpaper_and_theme():
    desk, _ = make()
    first = desk._background()
    assert desk._background() is first
    desk.retheme(THEME.with_accent("#35d4ff"))
    assert desk._background() is not first


def hud_shot(tmp_path, color):
    wall = tmp_path / "fondo.png"
    image = QImage(320, 180, QImage.Format_RGB32)
    image.fill(QColor(color))
    image.save(str(wall))
    desk = hudscreen.HudScreen(THEME.for_desk(), ScreenMap(app.primaryScreen()), lambda *a, **k: None,
                               wallpaper_path=lambda: str(wall), clock=lambda: NOW)
    desk.resize(960, 600)
    return desk, desk._background().toImage()


def test_the_hud_background_lets_the_wallpaper_through_dark_and_blue_even_if_it_is_white(tmp_path):
    desk, white = hud_shot(tmp_path, "#ffffff")
    _desk, black = hud_shot(tmp_path, "#000000")

    def mean(image):
        spots = [(x, y) for x in range(120, 840, 40) for y in range(100, 500, 40)]
        return sum(image.pixelColor(x, y).lightness() for x, y in spots) / len(spots)

    assert mean(black) + 4 < mean(white) < 75  # se nota, pero muy oscurecido: la letra se lee
    middle = white.pixelColor(487, 307)
    assert middle.blue() > middle.red()
    assert desk._background() is desk._background()  # se pinta una vez


def test_the_hud_background_has_a_grid_of_joined_dots():
    image = hudBackdrop.hud_backdrop_image(960, 600, THEME.for_desk(), 1.0)
    band = [[image.pixelColor(x, y).lightness() for x in range(200, 260)] for y in range(60, 100)]
    assert max(max(row) for row in band) - min(min(row) for row in band) >= 4


def test_the_wave_grows_from_the_core_and_fades_and_only_its_band_is_repainted():
    seen = [hudBackdrop.wave_ring(now / 10, 600) for now in range(400)]
    radii = [r for r, light in seen if light > 0.02]
    assert max(radii) > 400 and all(0 <= light <= 1 for _r, light in seen)
    assert any(light <= 0.02 for _r, light in seen)  # entre onda y onda, nada


def test_the_hud_background_gradient_has_no_steps(monkeypatch):
    """Un degradado casi negro con pocos niveles se veía a anillos de 50 px: pintado en 16 bits y tramado, el promedio de
    cada 16 píxeles cambia poco a poco (antes saltaba hasta 2 niveles de golpe)."""
    monkeypatch.setattr(hudBackdrop, "_paint_rings", lambda *_: None)  # aquí solo el degradado, sin círculos ni puntos
    monkeypatch.setattr(hudBackdrop, "_paint_grid", lambda *_: None)
    for scale in (1.0, 1.25):
        image = hudBackdrop.hud_backdrop_image(1366, 768, THEME.for_desk(), scale)
        assert image.devicePixelRatio() == scale and image.width() == round(1366 * scale)
        row = round(image.height() * 0.61)
        for channel in (1, 2):  # verde y azul
            means = []
            for x in range(round(340 * scale), round(660 * scale), 16):  # hacia el centro, donde brilla el reactor
                values = [image.pixelColor(xx, yy).getRgb()[channel] for xx in range(x, x + 16) for yy in range(row - 8, row + 8)]
                means.append(sum(values) / len(values))
            assert max(abs(b - a) for a, b in pairwise(means)) < 1.15, (scale, channel)
        assert len({image.pixel(x, row) for x in range(300, 340)}) > 3  # y con grano, no a escalones


def test_the_dither_is_the_same_every_time():
    assert dither.render(64, 48, 1.0, lambda p: None) == dither.render(64, 48, 1.0, lambda p: None)
    flat = dither.render(64, 48, 1.0, lambda p: p.fillRect(0, 0, 64, 48, QColor("#030a14")))
    values = {flat.pixelColor(x, y).blue() for x in range(64) for y in range(48)}
    assert values <= {20, 21} and len(values) == 2  # un nivel de grano, nada más


class Part(QWidget):
    """Una capa o un panel de mentira que apunta las teclas y usa la que se le diga."""
    shown_changed = Signal(bool)

    def __init__(self, parent, uses=None):
        super().__init__(parent)
        self.shown, self.keys, self.uses = True, [], uses

    def handle_key(self, event):
        self.keys.append(event.key())
        return event.key() == self.uses

    def paint_shade(self, p, screen):
        pass

    def place(self, width, height):
        self.setGeometry(10, 10, width // 4, height // 2)


def test_the_panels_stay_on_top_of_the_reactor_and_get_the_keys_first_the_last_one_before():
    desk, _ = make()
    layer, one, two = Part(desk, Qt.Key_Left), Part(desk), Part(desk, Qt.Key_Escape)
    desk.attach_layer(layer)
    desk.attach_side(one)
    desk.attach_side(two)
    assert layer.geometry() == QRect(0, 0, 1366, 768) and one.geometry() == QRect(10, 10, 341, 384)
    layer.raise_()
    desk.raise_sides()
    assert desk.children().index(layer) < desk.children().index(one) < desk.children().index(two)
    desk.show()
    desk.bring_front()
    desk.keyPressEvent(QKeyEvent(QEvent.KeyPress, Qt.Key_Left, Qt.NoModifier))
    assert two.keys == one.keys == layer.keys == [Qt.Key_Left]
    desk.keyPressEvent(QKeyEvent(QEvent.KeyPress, Qt.Key_Escape, Qt.NoModifier))
    assert one.keys == [Qt.Key_Left] and desk.front  # el de más arriba usó el Esc
    two.hide()
    desk.keyPressEvent(QKeyEvent(QEvent.KeyPress, Qt.Key_Escape, Qt.NoModifier))
    assert not desk.front
    desk.hide()


def test_writing_in_a_field_only_escape_reaches_the_panels(monkeypatch):
    desk, _ = make()
    part = Part(desk)
    desk.attach_side(part)
    desk.show()
    field = QLineEdit(part)
    monkeypatch.setattr(hudscreen.QApplication, "focusWidget", staticmethod(lambda: field))
    for key in (Qt.Key_Up, Qt.Key_Delete, Qt.Key_Escape):
        desk.keyPressEvent(QKeyEvent(QEvent.KeyPress, key, Qt.NoModifier))
    assert part.keys == [Qt.Key_Escape]
    desk.hide()
