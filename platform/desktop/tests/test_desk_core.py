"""El reactor del centro del escritorio: dónde va cada pieza, qué dice (hora, clima, equipo, disco, dispositivos, apps), qué abre,
cómo se suaviza el audio y que se pinta a todos los tamaños y escalas (Qt fuera de pantalla)."""
import datetime
import math

from PySide6.QtCore import QPointF, Qt
from PySide6.QtGui import QImage, QPainter, QPolygonF
from PySide6.QtWidgets import QApplication

from kyora.ui import deskCore, deskCorePaint, deskGrid
from kyora.ui.theme import THEME

app = QApplication.instance() or QApplication([])
WALL = datetime.datetime(2026, 12, 21, 9, 5, 7)
DEVICES = {"cpu": 34, "ram": 62, "disk": 93, "battery": 83, "plugged": False, "disk_used": 470 * 1024 ** 3,
           "disk_total": 500 * 1024 ** 3, "down": 1_240_000, "up": 86_000}
FACTS = {"state": "online", "usage": (250, 1000), "wifi": "Casa 5G", "devices": DEVICES, "playing": "Iron Man",
         "weather": {"temp": 28, "text": "Despejado", "place": "Mérida"},
         "presence": {"ok": True, "data": [{"device": "movil", "online": True, "info": {"battery": 71}}]},
         "apps": [{"id": "a", "name": "Alfa"}, {"id": "b"}, {"nada": 1}, "raro"]}


def plan(width=1920, height=1080):
    return deskCore.core_plan(width, height, THEME)


# ---------- dónde va ----------

def spot(p, x, y):
    return QPointF(p.center.x() + x * p.unit, p.center.y() + y * p.unit)


def test_the_reactor_is_centred_and_fits_every_screen():
    for size in ((1366, 768), (1536, 864), (1920, 1080), (2560, 1440), (800, 600)):
        p = plan(*size)
        area = deskCore.area(p)
        assert abs(p.center.x() - size[0] / 2) < 1 and abs(p.center.y() - size[1] / 2) < 1
        assert area.left() >= 0 and area.right() <= size[0] and area.top() >= 0 and area.bottom() <= size[1], size
        assert area.contains(deskCore.live_area(p))


def test_the_title_sits_in_the_top_right_corner_clear_of_the_reactor():
    for size in ((1366, 768), (1536, 864), (1920, 1080), (2560, 1440)):
        box, p = deskCore.title_box(*size), plan(*size)
        assert box == deskGrid.grid(*size).title
        assert box.left() > deskCore.area(p).right() and box.bottom() < size[1] * 0.12


def test_the_base_of_every_piece_is_an_arc_concentric_with_the_core():
    for piece in deskCore.PIECES:
        radii = [math.hypot(pt.x(), pt.y()) for pt in piece.outline]
        base = [r for r in radii if abs(r - deskCore.WEDGE_IN) < 0.6]
        assert min(radii) >= deskCore.WEDGE_IN - 0.6 and len(base) >= 6, piece.key  # nada entra en el círculo y la base lo sigue
        assert piece.opens.startswith("action:")


def test_the_hologram_says_what_is_being_seen_and_the_pc_at_rest():
    rest = deskCore.focus_of({"devices": {"host": "MI-PC", "uptime": 3 * 3600 + 300, "processes": 312}})
    assert rest.kind == "pc" and rest.title == "MI-PC" and any("312" in line for line in rest.lines)
    photo = deskCore.Focus("images", "a.png", ("1 MB",), "C:/a.png")
    assert deskCore.focus_of({"focus": photo}) is photo


def test_every_row_of_the_list_is_hit_and_only_the_ones_with_an_app():
    p, count = plan(), 5
    for i in range(deskCore.SLOTS):
        centre = deskCore.to_screen(p, deskCore.row_rect(i)).center()
        assert deskCore.zone_at(p, centre, count) == (f"app:{i}" if i < count else "")
    first = deskCore.to_screen(p, deskCore.row_rect(0)).center()
    assert deskCore.zone_at(p, first, 0) == "add"
    for nothing in (p.center, QPointF(2, 2), spot(p, 0, -130), spot(p, 0, 150)):
        assert deskCore.zone_at(p, nothing, count) == ""


def test_every_piece_is_hit_inside_its_real_outline():
    p = plan()
    inside = {"diagnosis": ((-200, 0), (-126, -2), (-240, -90)), "disk": ((-90, 129), (-60, 75), (-160, 110)),
              "devices": ((140, 80), (84, 38))}
    for key, spots in inside.items():
        for x, y in spots:
            assert deskCore.zone_at(p, spot(p, x, y), 12) == f"piece:{key}", (key, x, y)
    assert deskCore.zone_at(p, spot(p, -150, 95), 12) == "piece:disk"
    assert deskCore.zone_at(p, spot(p, -200, 130), 12) == ""  # entre dos piezas, nada
    assert deskCore.piece_of("nada") is None


def test_the_pieces_and_the_list_do_not_overlap():
    outlines = [piece.outline for piece in deskCore.PIECES]
    assert all(a.intersected(b).isEmpty() for i, a in enumerate(outlines) for b in outlines[i + 1:])
    rows = [QPolygonF(deskCore.row_rect(i)) for i in range(deskCore.SLOTS)]
    assert all(row.intersected(outline).boundingRect().width() < 10 for row in rows for outline in outlines)


# ---------- el audio ----------

def test_the_audio_shape_has_a_gate_and_makes_quiet_music_visible():
    assert deskCore.shape(0.0) == 0.0 and deskCore.shape(None) == 0.0 and deskCore.shape(deskCore.GATE / 2) == 0.0
    assert deskCore.shape(0.05) > 0.2  # una canción a poco volumen se ve
    assert deskCore.shape(0.5) < 0.8  # y una fuerte no se pega al máximo
    assert deskCore.shape(1.0) == 1.0 and deskCore.shape(0.01) < deskCore.shape(0.1) < deskCore.shape(0.5)


def test_the_audio_rises_fast_and_falls_slowly():
    up = deskCore.smooth(0.0, 1.0, 0.05)
    down = deskCore.smooth(1.0, 0.0, 0.05)
    assert up > 0.7 and down > 0.7
    assert deskCore.smooth(0.4, 0.4, 0.1) == 0.4 and deskCore.smooth(0.2, 1.0, 0.0) == 0.2


def test_the_bars_rest_low_and_follow_the_level_when_loud():
    count = len(deskCore.bar_angles())
    quiet = [deskCore.bar_level(i, 0.0, 3.0) for i in range(count)]
    loud = [deskCore.bar_level(i, 1.0, 3.0) for i in range(count)]
    assert all(0 < q < 0.35 for q in quiet) and max(loud) <= 1.0
    assert all(high > low for low, high in zip(quiet, loud)) and sum(loud) > 2.5 * sum(quiet)


def test_the_bars_leave_the_pieces_free():
    for degrees in deskCore.bar_angles():
        tip = deskCore.polar(100, degrees)
        assert not any(piece.outline.containsPoint(tip, Qt.OddEvenFill) for piece in deskCore.PIECES), degrees


# ---------- lo que dice ----------

def told(gauge):
    return gauge.label, gauge.value, gauge.percent, gauge.warn


def test_the_view_says_the_time_the_weather_the_gauges_and_the_devices():
    v = deskCore.view(FACTS, WALL, THEME)
    assert (v.time, v.date, v.weather, v.playing) == ("09:05", "lunes 21 de diciembre", "28° C · Despejado", "Iron Man")
    assert [told(g) for g in (v.cpu, v.ram, v.battery, v.disk, v.cloud)] == [
        ("CPU", "34 %", 34, False), ("RAM", "62 %", 62, False), ("BATERÍA", "83 %", 83, False), ("PC", "93 %", 93, True),
        ("NUBE", "25 %", 25, False)]
    assert v.free == "30 GB" and v.down.value == "1,2 MB/s" and v.up.value == "86 KB/s"
    assert [(c.label, c.value, c.tone, c.percent) for c in v.devices] == [
        ("PC", "Casa 5G", "holo", 100), ("MÓVIL", "En línea · 71 %", "holo", 71), ("SERVIDOR", "En línea", "holo", 100)]


def test_what_is_not_known_yet_says_a_dash_and_nothing_breaks():
    v = deskCore.view({}, WALL, THEME)
    unknown = (v.cpu, v.ram, v.battery, v.disk, v.cloud, v.down, v.up)
    assert all((g.value, g.percent) == ("—", -1) for g in unknown)
    assert v.weather == "" and v.free == "" and v.apps == () and v.devices[2].tone == "dim"


def test_the_network_bar_goes_by_powers_of_ten():
    shares = [deskCore.rate_gauge("BAJADA", rate).percent for rate in (0, 900, 10_000, 1_000_000, 100_000_000, 10 ** 12)]
    assert shares == [0, 0, 20, 60, 100, 100]
    assert [deskCore.rate_text(r) for r in (0, 340_000, 1_240_000, 25_000_000)] == [
        "0 KB/s", "340 KB/s", "1,2 MB/s", "25 MB/s"]


def test_a_pc_without_battery_and_a_low_battery_are_told_apart():
    assert deskCore.battery_gauge({"cpu": 1}).value == "AC"
    low = deskCore.battery_gauge({"battery": 12, "plugged": False})
    charging = deskCore.battery_gauge({"battery": 12, "plugged": True})
    assert low.warn and not charging.warn and charging.label == "CARGANDO"


def test_the_pc_chip_follows_the_wifi():
    assert deskCore.device_chips({"wifi": ""})[0].value == "Sin Wi-Fi"
    assert deskCore.device_chips({})[0].value == "En línea"


def test_featured_apps_ignore_junk_and_stop_at_the_slots():
    assert deskCore.apps_of(FACTS["apps"]) == (deskCore.App("a", "Alfa"), deskCore.App("b", "b"))
    many = [{"id": str(i), "name": str(i)} for i in range(20)]
    assert len(deskCore.apps_of(many)) == deskCore.SLOTS and deskCore.apps_of(None) == ()


def test_a_shortcut_icon_is_asked_by_its_path_and_a_store_app_by_its_id():
    assert deskCore.icon_source("C:\\Users\\yo\\Menú\\Notas.lnk") == "C:\\Users\\yo\\Menú\\Notas.lnk"
    assert deskCore.icon_source("Microsoft.WindowsCalculator_8wekyb3d8bbwe!App") == \
        "shell:AppsFolder\\Microsoft.WindowsCalculator_8wekyb3d8bbwe!App"


# ---------- pintura ----------

def paint(reactor, size, dpr, facts, audio, zone):
    image = QImage(round(size[0] * dpr), round(size[1] * dpr), QImage.Format_ARGB32_Premultiplied)
    image.setDevicePixelRatio(dpr)
    image.fill(0)
    p = QPainter(image)
    reactor.paint(p, plan(*size), THEME, deskCore.view(facts, WALL, THEME), 12.3, audio, zone, dpr)
    p.end()
    return image


def test_it_paints_at_every_size_and_scale_with_and_without_data():
    reactor = deskCorePaint.Reactor()
    for size, dpr in (((1366, 768), 1.0), ((1536, 864), 1.25), ((1920, 1080), 1.0), ((1280, 720), 2.0)):
        for facts, audio, zone in ((FACTS, (0.7, 0.4), "app:0"), ({}, (0.0, 0.0), "add"), (FACTS, (1, 1), "piece:disk")):
            image = paint(reactor, size, dpr, facts, audio, zone)
            for piece in deskCore.PIECES:  # el contorno de las tres piezas
                corner = piece.outline[0]
                at = (spot(plan(*size), corner.x(), corner.y()) * dpr).toPoint()
                around = [image.pixelColor(at.x() + dx, at.y() + dy).alpha() for dx in range(-3, 4) for dy in range(-3, 4)]
                assert max(around) > 100, (size, dpr, piece.key)


def test_nothing_black_is_painted_behind_the_pieces():
    image = paint(deskCorePaint.Reactor(), (1920, 1080), 1.0, {}, (0.0, 0.0), "")
    for x, y in ((-235, -60), (-120, 120), (165, 95), (0, -64)):  # huecos entre los trazos: se ve el fondo
        color = image.pixelColor(spot(plan(), x, y).toPoint())
        assert color.alpha() < 60 or color.blue() > 60, (x, y, color.getRgb())


def test_what_moves_stays_inside_its_own_area():
    reactor = deskCorePaint.Reactor()
    size = (1280, 720)
    still = paint(reactor, size, 1.0, FACTS, (0.0, 0.0), "")
    loud = paint(reactor, size, 1.0, FACTS, (1.0, 1.0), "")
    live = deskCore.live_area(plan(*size)).toAlignedRect()
    p = QPainter(still)  # con lo vivo tapado, los dos cuadros son el mismo
    p.fillRect(live, 0xFF000000)
    p.end()
    p = QPainter(loud)
    p.fillRect(live, 0xFF000000)
    p.end()
    assert still == loud


def test_the_still_layer_is_only_made_again_when_something_changes():
    reactor = deskCorePaint.Reactor()
    core = deskCore.view(FACTS, WALL, THEME)
    layer = reactor.layer(plan(), THEME, core, "", 1.0)
    assert reactor.layer(plan(), THEME, deskCore.view(FACTS, WALL, THEME), "", 1.0) is layer
    assert reactor.layer(plan(), THEME, core, "app:0", 1.0) is not layer
    assert reactor.layer(plan(1366, 768), THEME, core, "", 1.0).size() != layer.size()


def test_long_texts_shrink_and_then_are_cut_to_fit():
    image = QImage(10, 10, QImage.Format_ARGB32_Premultiplied)
    p = QPainter(image)
    ink = deskCorePaint.Ink(p, plan(), THEME)
    assert ink.fitted("Notas", 8.4, 88) == ("Notas", 8.4)
    text, size = ink.fitted("Administrador de tareas de Windows con un nombre larguísimo", 8.4, 88)
    assert text.endswith("…") and size < 8.4
    p.end()
