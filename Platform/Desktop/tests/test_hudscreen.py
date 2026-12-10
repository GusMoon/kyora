"""El escritorio de Kyora: el fondo con su velo ligero, la hora arriba a la izquierda y la banda de abajo con la
ubicación, el clima y el equipo (Qt fuera de pantalla)."""
import datetime
from dataclasses import replace

from PySide6.QtCore import QEvent, QPointF, QRect, Qt, Signal
from PySide6.QtGui import QColor, QImage, QKeyEvent, QMouseEvent
from PySide6.QtWidgets import QApplication, QWidget

from kyora.ui import desk_info, hudscreen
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
    assert desk_info.clock_text(NOW) == "09:05"
    assert desk_info.date_text(NOW) == "lunes 30 de noviembre"
    assert desk_info.coords_text(20.97, -89.62) == "20.9700° N   89.6200° O"
    assert desk_info.coords_text(None, 1) == ""


def test_the_band_has_location_weather_cpu_ram_and_storage_in_that_order():
    rows = desk_info.columns(WEATHER, DEVICES)
    assert [r["label"] for r in rows] == ["UBICACIÓN", "CLIMA", "CPU", "RAM", "ALMACENAMIENTO"]
    assert rows[0]["value"] == "Mérida, México" and "N" in rows[0]["detail"]
    assert rows[1]["value"] == "28° C" and rows[1]["detail"] == "Despejado"
    assert rows[2]["value"] == "34 %" and not rows[2]["warn"]
    assert rows[3]["value"] == "95 %" and rows[3]["warn"] and rows[3]["detail"] == "15,0 / 16,0 GB"
    assert rows[4]["value"] == "40 %" and rows[4]["detail"] == "300,0 GB libres de 500,0"


def test_what_is_not_known_yet_shows_a_dash_and_a_weather_error_says_so():
    rows = desk_info.columns(None, {})
    assert [r["value"] for r in rows] == ["—"] * 5 and all(r["percent"] is None for r in rows)
    rows = desk_info.columns({"error": "Sin conexión"}, {"cpu": 5})
    assert rows[0]["value"] == "Sin ubicación" and rows[1]["detail"] == "Sin datos del clima"


def test_the_band_sits_at_the_bottom_and_its_columns_fit_inside_it():
    band = desk_info.band_rect(1366, 768, THEME)
    assert band.bottom() == 768 and band.height() == THEME.band_height
    cols = desk_info.column_rects(band, THEME)
    assert len(cols) == 5 and cols[0].left() >= THEME.desk_margin and cols[-1].right() <= 1366 - THEME.desk_margin + 1
    assert all(band.contains(c) for c in cols)
    clock = desk_info.clock_rect(1366, 768, THEME)
    assert clock.bottom() <= THEME.desk_top_room and not clock.intersects(band)


def test_it_paints_with_full_partial_and_missing_data():
    desk, _ = make()
    assert not desk.grab().isNull()
    desk.on_devices(DEVICES)
    desk.on_weather(WEATHER)
    assert not desk.grab().isNull()
    desk.on_devices({"ram": 50})
    desk.on_weather({"error": "Sin conexión"})
    assert not desk.grab().isNull()


def test_the_band_is_darker_than_the_rest_and_the_background_is_only_lightly_veiled(tmp_path):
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
    assert bottom.lightness() < middle.lightness() - 40  # abajo, la banda oscurece


def test_the_bottom_is_darkened_but_not_blurred(tmp_path):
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
    row = 600 - THEME.band_height + 6  # dentro de la banda, justo encima de las columnas
    white, black = shot.pixelColor(18, row).lightness(), shot.pixelColor(22, row).lightness()
    assert white - black > 60  # el borde entre rayas sigue nítido
    assert white < shot.pixelColor(18, 200).lightness() - 40  # y más oscuro que arriba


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


def test_the_clock_only_repaints_when_the_minute_changes(monkeypatch):
    desk, _ = make()
    desk.show()
    desk.grab()
    painted = []
    monkeypatch.setattr(desk, "update", lambda *args: painted.append(args))
    desk._clock_tick()
    assert painted == []                                                 # el mismo minuto
    desk._clock = lambda: NOW + datetime.timedelta(minutes=1)
    desk._clock_tick()
    assert painted and isinstance(painted[0][0], QRect)                  # solo la zona de la hora
    desk.hide()


def test_the_background_is_painted_once_per_wallpaper_and_theme():
    desk, _ = make()
    first = desk._background()
    assert desk._background() is first
    desk.retheme(THEME.with_accent("#35d4ff"))
    assert desk._background() is not first


def test_the_hud_background_is_dark_navy_and_ignores_the_wallpaper(tmp_path):
    wall = tmp_path / "fondo.png"
    image = QImage(320, 180, QImage.Format_RGB32)
    image.fill(QColor("#ffffff"))
    image.save(str(wall))
    desk = hudscreen.HudScreen(THEME.for_desk(), ScreenMap(app.primaryScreen()), lambda *a, **k: None,
                               wallpaper_path=lambda: str(wall), clock=lambda: NOW)
    desk.resize(800, 600)
    shot = desk._background().toImage()
    middle = shot.pixelColor(shot.width() // 2 + 7, shot.height() // 2 + 7)
    assert middle.lightness() < 70  # oscuro: el fondo blanco no se ve
    assert middle.blue() > middle.red()  # y azul marino
    assert desk._background() is desk._background()  # se pinta una vez


def test_the_desk_layers_are_placed_above_the_band_and_get_the_keys_first():
    desk, _ = make()

    class Layer(QWidget):
        shown_changed = Signal(bool)

        def __init__(self, parent):
            super().__init__(parent)
            self.shown, self.keys = True, []

        def handle_key(self, event):
            self.keys.append(event.key())
            return event.key() == Qt.Key_Left

        def paint_shade(self, p, screen):
            pass

    layer = Layer(desk)
    desk.attach_layer(layer)
    assert layer.geometry() == QRect(0, 0, 1366, 768 - THEME.band_height)
    desk.keyPressEvent(QKeyEvent(QEvent.KeyPress, Qt.Key_Left, Qt.NoModifier))
    assert layer.keys == [Qt.Key_Left]
