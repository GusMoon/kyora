"""El modelo del escritorio: cabe en la esquina de abajo a la izquierda a cualquier tamaño, es de un solo color (el del
Server), lo quieto se pinta una sola vez y lo que se mueve se mueve (ventilador, anillos, fichas que saltan…), su resplandor
cae en su sitio con cualquier escala de pantalla y, sin los paneles, el escritorio no enseña ni abre nada más (Qt fuera de
pantalla)."""

from PySide6.QtCore import QPointF, QRect, QRectF
from PySide6.QtGui import QImage, QPainter
from PySide6.QtWidgets import QApplication

from kyora.ui import desk_levels_data, desk_model, desk_models, iso_ink
from kyora.ui.theme import THEME

app = QApplication.instance() or QApplication([])
HOLO = THEME.for_desk().holo
SIZES = ((1366, 768), (1536, 864), (1920, 1080), (2560, 1440))


def plan_for(width=1536, height=864):
    return desk_model.model_plan(desk_models.model_area(width, height, THEME))


def test_the_model_lives_in_the_bottom_left_corner_at_every_size():
    for width, height in SIZES:
        plan = plan_for(width, height)
        body = plan.body
        assert QRect(0, 0, width, height).contains(body.toAlignedRect()), (width, height)
        assert body.center().x() < width * 0.35 and body.center().y() > height * 0.5
        assert height * 0.94 < body.bottom() < height  # casi tocando el borde de abajo
        assert desk_models.model_area(width, height, THEME).bottom() < height - 14  # sin pisar el marco del fondo
        assert body.height() > height * 0.5  # grande, para que se vean sus piezas


def frame(model, plan, now, opacity=1.0, dpr=1.0, lit=-1):
    image = QImage(round(1536 * dpr), round(864 * dpr), QImage.Format_RGB32)
    image.setDevicePixelRatio(dpr)
    image.fill(0)
    p = QPainter(image)
    model.paint(p, plan, HOLO, now, dpr, opacity, lit)
    p.end()
    return image


def test_what_stays_still_is_painted_once_per_size():
    plan, model = plan_for(), desk_model.DeskModel()
    layers, glow = model.images(plan, HOLO)
    assert len(layers) == len(desk_model.LAYERS) == len(desk_model.MOVING)
    assert model.images(plan, HOLO)[0] is layers and model.images(plan, HOLO)[1] is glow
    assert model.images(plan, "#ffffff")[0] is not layers  # otro color, otra imagen
    assert model.images(plan_for(1920, 1080), HOLO)[0][0].width() > layers[0].width()
    assert frame(model, plan, 0.0, 0.0) == frame(model, plan, 2.0, 0.0)  # con un panel abierto, apagado


def test_the_moving_pieces_are_kept_too_and_never_grow_without_end():
    plan, model = plan_for(), desk_model.DeskModel()
    for k in range(400):
        frame(model, plan, k * 0.05)
    made = len(model.stamps)
    assert made <= 360 / desk_model.BLADES / desk_model.FAN_STEP + 5 * desk_model.PHASES  # ventilador, 3 fichas, cubo y tapa
    for k in range(200):
        frame(model, plan, 1000 + k * 0.037)
    assert len(model.stamps) <= 360 / desk_model.BLADES / desk_model.FAN_STEP + 5 * desk_model.PHASES


def test_the_fan_the_rings_and_the_chips_move():
    for dpr in (1.0, 1.25):
        plan, model = plan_for(), desk_model.DeskModel()
        iso = iso_ink.Iso(None, plan.unit, plan.origin, HOLO)
        a, b, h, radius, _hub = desk_model.FAN
        base = desk_model.BASE + desk_model.FLOOR
        spots = {"ventilador": iso.around(iso_ink.ngon(a, b, radius * 0.6, 12), h, h, 0),
                 "anillo": iso.around(iso_ink.box(112, -38, 124, -26), 0, 0, 0),
                 "ficha": iso.around(iso_ink.box(74, 12, 90, 26), base + 12, base + 12, 0)}
        one, two = frame(model, plan, 4.0, dpr=dpr), frame(model, plan, 4.1, dpr=dpr)
        for name, spot in spots.items():
            where = QRectF(spot.x() * dpr, spot.y() * dpr, spot.width() * dpr, spot.height() * dpr).toAlignedRect()
            assert one.copy(where) != two.copy(where), (name, dpr)


def test_a_chip_hops_once_in_a_while_and_lands_where_it_was():
    heights = [desk_model.hop(k * 0.01) for k in range(round(desk_model.HOP_S * 100))]
    assert max(heights) > desk_model.HOP * 0.9
    assert sum(h > 1 for h in heights) < len(heights) * 0.2  # casi siempre flota, quieta
    assert min(heights) > -1 and all(abs(b - a) < 0.5 for a, b in zip(heights, heights[1:] + heights[:1]))  # sin tirones
    later = desk_model.HOP_S * 0.12  # y la siguiente salta después
    assert abs(desk_model.hop(later + 0.3, 0.12) - desk_model.hop(0.3)) < 1e-9


def test_each_level_answers_to_the_cursor_from_bottom_to_top():
    """Sobre la torre, en vertical por el centro: el nivel de abajo, luego el 1, el 2 y el 3 (y fuera, -1)."""
    for width, height in SIZES:
        plan = plan_for(width, height)
        x = plan.body.center().x()
        seen = []
        for k in range(int(plan.body.bottom()), int(plan.body.top()) - 40, -2):
            level = desk_model.level_at(plan, QPointF(x, k))
            if level >= 0 and (not seen or seen[-1] != level):
                seen.append(level)
        assert seen == [0, 1, 2, 3], (width, height, seen)
        assert desk_model.level_at(plan, QPointF(width - 5, 5)) == -1
        paths = desk_model.level_paths(plan)
        assert len(paths) == desk_model.LEVELS
        for k, path in enumerate(paths):  # ninguno invade a otro
            for other in paths[k + 1:]:
                assert path.intersected(other).boundingRect().width() * path.intersected(other).boundingRect().height() < 4


def test_a_lit_level_is_brighter_and_the_rest_dimmer():
    plan, model = plan_for(), desk_model.DeskModel()
    plain, lit = frame(model, plan, 1.0), frame(model, plan, 1.0, lit=3)
    assert plain != lit
    top = desk_model.level_paths(plan)[3].boundingRect().center().toPoint()
    bottom = desk_model.level_paths(plan)[0].boundingRect().center().toPoint()
    assert sum(lit.pixelColor(top).getRgb()[:3]) > sum(plain.pixelColor(top).getRgb()[:3])
    assert sum(lit.pixelColor(bottom).getRgb()[:3]) < sum(plain.pixelColor(bottom).getRgb()[:3])


def test_a_level_alone_fits_its_panel_at_every_size_and_is_one_colour():
    for k in range(desk_model.LEVELS):
        for area in (QRectF(40, 40, 700, 460), QRectF(0, 0, 900, 520), QRectF(10, 30, 420, 300)):
            plan = desk_model.level_plan(area, k)
            left, top, right, bottom = desk_model.level_extent(k)
            shown = QRectF(plan.origin.x() + left * plan.unit, plan.origin.y() + top * plan.unit,
                           (right - left) * plan.unit, (bottom - top) * plan.unit)
            assert area.adjusted(-1, -1, 1, 1).contains(shown), (k, area)  # entero y dentro
            assert abs(shown.center().x() - area.center().x()) < 2 and abs(shown.center().y() - area.center().y()) < 2
    model = desk_model.DeskModel()
    plan = desk_model.level_plan(QRectF(0, 0, 500, 330), 2)
    image = QImage(500, 330, QImage.Format_ARGB32_Premultiplied)
    image.fill(0)
    p = QPainter(image)
    model.paint_level(p, plan, 2, "#ff0000", 1.0)
    p.end()
    bright = [c for c in (image.pixelColor(x, y) for x in range(0, 500, 4) for y in range(0, 330, 4))
              if c.alpha() > 60 and c.lightness() > 40]
    assert len(bright) > 200 and all(c.red() > 4 * max(c.green(), c.blue()) for c in bright)


def test_every_level_has_its_own_motion_and_the_stills_are_cached():
    area = QRectF(0, 0, 640, 420)
    for k in range(desk_model.LEVELS):
        plan, model = desk_model.level_plan(area, k), desk_model.DeskModel()

        def at(now, moving=True, k=k, plan=plan, model=model):
            image = QImage(640, 420, QImage.Format_RGB32)
            image.fill(0)
            p = QPainter(image)
            model.paint_level(p, plan, k, HOLO, now, 1.0, 1.0, moving)
            p.end()
            return image

        assert at(2.0) != at(2.2), k  # se mueve algo en cada nivel
        assert at(2.0, False) == at(2.4, False), k  # sin moverse, solo lo quieto: igual siempre
        assert model._level(plan, k, HOLO, 1.0)[0] is model._level(plan, k, HOLO, 1.0)[0]
    blank = QImage(640, 420, QImage.Format_RGB32)
    blank.fill(0)
    p = QPainter(blank)
    desk_model.DeskModel().paint_level(p, desk_model.level_plan(area, 0), 0, HOLO, 0.0, 1.0, 0.0)  # apagado: no pinta nada
    p.end()
    assert all(blank.pixelColor(x, y).lightness() == 0 for x in range(0, 640, 8) for y in range(0, 420, 8))


def test_the_model_is_a_single_colour_like_the_one_of_the_server():
    plan = plan_for()
    images = [layer.toImage() for layer in desk_model.DeskModel().images(plan, "#ff0000")[0]]
    colours = [image.pixelColor(x, y) for image in images
               for x in range(0, image.width(), 5) for y in range(0, image.height(), 5)]
    bright = [c for c in colours if c.alpha() > 60 and c.lightness() > 40]
    assert len(bright) > 300
    assert all(c.red() > 4 * max(c.green(), c.blue()) for c in bright)  # solo `holo`, más o menos opaco


def test_the_glow_falls_where_the_light_is_at_any_screen_scale():
    for dpr in (1.0, 1.25, 2.0):
        image = QImage(round(400 * dpr), round(400 * dpr), QImage.Format_ARGB32_Premultiplied)
        image.setDevicePixelRatio(dpr)
        image.fill(0)
        p = QPainter(image)
        p.fillRect(QRectF(280, 280, 40, 40), "#ffffff")
        p.end()
        glow = desk_model.bloom(image)
        share = glow.width() / 400
        assert glow.pixelColor(round(300 * share), round(300 * share)).lightness() > 100, dpr
        assert glow.pixelColor(round(120 * share), round(120 * share)).lightness() < 10, dpr


def test_the_front_of_a_piece_advances_to_the_right_on_screen():
    """Lo que hace exacta la luz de las paredes: cada tramo de delante avanza siempre hacia la derecha."""
    notched = iso_ink.rounded([(0, 0), (10, 0), (10, 10), (6, 10), (6, 5), (4, 5), (4, 10), (0, 10)], 1)
    for outline in (iso_ink.box(0, 0, 20, 10, 4), iso_ink.ngon(0, 0, 5, 8), notched, notched[::-1]):
        chains = iso_ink.front_chains(outline)
        assert chains
        for points, normals in chains:
            xs = [iso_ink.flat(a, b)[0] for a, b in points]
            assert len(normals) == len(points) - 1 and xs == sorted(xs)
    assert iso_ink.light(0, -1) > iso_ink.light(1, 0)  # la cara izquierda recibe más luz que la derecha
    assert iso_ink.swoop(0, 1, 2, 5, 9) == 5 and iso_ink.swoop(3, 1, 2, 5, 9) == 9


def test_every_card_marks_a_piece_of_its_level_in_orange_and_the_mark_is_lit_only_on_that_piece():
    for level, cards in enumerate(desk_levels_data.CARDS):
        plan = desk_model.level_plan(QRectF(0, 0, 640, 420), level)
        for card in cards:
            assert desk_model.part_of(level, card.key), card.key  # cada tarjeta es una pieza del modelo
            assert desk_model.part_of((level + 1) % 4, card.key) is None  # y solo de su nivel
            assert plan.area.contains(desk_model.mark_anchor(plan, level, card.key)), card.key
    assert desk_model.mark_anchor(plan, 3, "nada") is None
    plan, model = desk_model.level_plan(QRectF(0, 0, 640, 420), 2), desk_model.DeskModel()

    def orange(mark, since=None):
        image = QImage(640, 420, QImage.Format_RGB32)
        image.fill(0)
        p = QPainter(image)
        model.paint_level(p, plan, 2, HOLO, 3.0, 1.0, 1.0, True, mark=mark, warm="#ff8a3d", since=since)
        p.end()
        return sum(1 for x in range(0, 640, 2) for y in range(0, 420, 2)
                   if image.pixelColor(x, y).red() > 150 and image.pixelColor(x, y).blue() < 110)

    assert orange("") == 0 and orange("nada") == 0  # sin tarjeta con pieza, todo es del color del holograma
    assert orange("images") > 80 and orange("audio") > 80
    assert orange("images", since=3.0) == 0 < orange("images", since=2.6) <= orange("images")  # se enciende poco a poco
