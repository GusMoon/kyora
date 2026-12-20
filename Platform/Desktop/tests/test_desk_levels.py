"""Los cuatro niveles de la torre y lo que hay en cada uno (datos puros) y la pintura de la pantalla dividida (Qt fuera de
pantalla): tarjetas, interruptores, zonas que responden al ratón y el reparto de la pantalla."""
import datetime
from itertools import pairwise

from PySide6.QtCore import QPointF, QRectF
from PySide6.QtGui import QImage, QPainter
from PySide6.QtWidgets import QApplication

from kyora.chat.categories import CATEGORIES
from kyora.core import sections
from kyora.ui import desk_levels, desk_models
from kyora.ui import desk_levels_data as data
from kyora.ui.theme import THEME

app = QApplication.instance() or QApplication([])
NOW = datetime.datetime(2026, 11, 30, 18, 42)
FACTS = {"devices": {"cpu": 40, "ram": 55, "ram_used": 8 * 1024 ** 3, "ram_total": 16 * 1024 ** 3, "disk": 70, "disk_used": 1,
                     "disk_total": 2 * 1024 ** 3, "battery": 12, "plugged": False, "volume": 40, "brightness": 70},
         "weather": {"temp": 18, "text": "Despejado", "place": "Lima"}, "now": NOW, "notes": 4, "roots": 3,
         "playing": "Una canción", "claude": {"projects": 2, "control": True}, "state": "online",
         "summary": {"images": {"count": 2, "bytes": 3_000_000, "share": 0.5}}}


def test_the_four_levels_are_the_four_functions_from_bottom_to_top():
    assert [lv.code for lv in data.LEVELS] == ["CPU-04", "DOC-03", "MED-02", "GPU-01"]  # las bandejas del modelo
    assert [lv.title for lv in data.LEVELS] == ["Funciones básicas", "Chat", "Almacenamiento", "Configuración"]
    assert [c.key for c in data.CARDS[0]] == ["music", "notes", "quick"]
    assert [c.key for c in data.CARDS[1]] == ["claude", "phone"]
    assert [c.key for c in data.CARDS[2]] == ["images", "audio", "video", "docs", "folders"]
    assert [c.key for c in data.CARDS[3]] == ["sections", "clock", "system", "settings"]


def test_the_server_cards_are_the_categories_of_the_server():
    assert [c.key for c in data.CARDS[2][:4]] == [key for key, _ in CATEGORIES]


def test_every_section_of_a_card_exists_and_the_switches_are_the_sections_of_kyora():
    assert [key for key, _n, _d in data.SECTIONS] == list(sections.SECTIONS)
    assert data.SECTION_NAMES == sections.NAMES
    for cards in data.CARDS:
        for card in cards:
            assert card.section == "" or card.section in sections.SECTIONS, card.key


def test_cards_are_found_by_key_and_never_out_of_range():
    assert data.card_index(2, "docs") == 3 and data.card_index(2, "nada") == 0
    assert data.card_key(3, 99) == "settings" and data.card_key(3, -4) == "sections"
    assert data.level_of_card("system") == (3, 2) and data.level_of_card("nada") is None


def test_an_off_section_makes_its_cards_say_so():
    off = {"music": False, "server": False}
    assert data.section_on(off, "notes") and not data.section_on(off, "music") and data.sections_count(off) == (4, 6)
    assert data.card_view(0, "music", FACTS, off) == ("Apagada en Configuración", "Apagada", None, False)
    assert data.card_view(2, "images", FACTS, off)[3] is False
    assert data.card_view(0, "notes", FACTS, off)[3] is True


def test_the_card_texts_follow_the_facts_and_say_dash_when_unknown():
    view = lambda level, key, facts=FACTS: data.card_view(level, key, facts, {})
    assert view(0, "notes")[:2] == ("Tus notas en .md", "4") and view(0, "music")[:2] == ("Una canción", "Suena")
    assert view(0, "notes", {})[1] == "" and view(3, "system", {})[1] == "CPU —"
    assert view(1, "claude")[1] == "2" and view(2, "images")[:3] == ("2 archivos", "2,9 MB", 50)
    assert view(2, "folders")[1] == "3" and view(3, "sections")[1] == "6 de 6"
    assert view(3, "clock")[1] == "18:42" and view(3, "system")[:3] == ("Procesador, memoria, disco y batería", "CPU 40 %", 40)


def test_the_split_layout_has_no_frame_on_the_borders_and_every_zone_fits_at_every_size():
    for width, height in ((1366, 768), (1536, 864), (1920, 1080), (2560, 1440), (1280, 720)):
        layout = desk_models.split_layout(width, height)
        screen = QRectF(0, 0, width, height)
        zones = (layout.head, layout.tower, layout.close, layout.hero, layout.stage, layout.caption, layout.cards,
                 layout.detail, layout.foot)
        for rect in zones:
            assert screen.contains(rect), (width, height)
            assert rect.left() >= 24 and rect.top() >= 16 and width - rect.right() >= 24, (width, height)  # aire con los bordes
        assert layout.hero.right() < layout.detail.left() and layout.hero.bottom() < layout.cards.top()
        assert layout.cards.bottom() <= layout.foot.top() and layout.detail.bottom() <= layout.foot.top()
        assert layout.tower.right() < layout.close.left() and layout.close.right() <= layout.head.right()
        assert layout.detail.width() >= desk_models.DETAIL_MIN - 1 or width < 1366
        assert layout.stage.contains(layout.stage.center()) and layout.hero.contains(layout.stage)


def test_the_category_texts_sit_in_the_corner_of_the_big_panel_without_covering_the_level():
    for width, height in ((1366, 768), (1920, 1080)):
        plain, tabbed = desk_models.split_layout(width, height), desk_models.split_layout(width, height, True)
        tabs = desk_models.tab_rects(tabbed.hero, 5)
        assert len(tabs) == 5 and all(a.bottom() <= b.top() for a, b in pairwise(tabs))
        assert all(tabbed.hero.contains(rect) for rect in tabs)
        assert tabbed.stage.left() >= tabs[0].left() + 80  # el nivel se pinta a la derecha de ellos
        assert tabbed.hero.width() > plain.hero.width() and tabbed.detail.width() >= desk_models.DETAIL_MIN


def test_the_cards_stack_and_shrink_to_fit():
    layout = desk_models.split_layout(1366, 768)
    for count in (2, 3, 4, 5):
        rects = desk_models.card_rects(layout.cards, count)
        assert len(rects) == count and all(a.bottom() < b.top() for a, b in pairwise(rects))
        assert rects[0].left() == layout.cards.left() and rects[0].width() == layout.cards.width()


def paint(draw, width=900, height=700):
    image = QImage(width, height, QImage.Format_ARGB32_Premultiplied)
    image.fill(0)
    p = QPainter(image)
    hits = draw(p)
    p.end()
    return image, hits


def test_the_detail_of_every_card_paints_and_gives_its_zones():
    rect = QRectF(20, 20, 560, 640)
    for level in range(4):
        for card in data.CARDS[level]:
            image, hits = paint(lambda p, level=level, card=card: desk_levels.paint_detail(
                p, rect, THEME, level, card.key, FACTS, {}, ""))
            assert any(image.pixelColor(x, y).alpha() for x in range(40, 560, 40) for y in range(40, 640, 40)), card.key
            assert all(rect.contains(h.rect) for h in hits), card.key
    _image, hits = paint(lambda p: desk_levels.paint_detail(p, rect, THEME, 3, "sections", FACTS, {}, ""))
    keys = [h.key for h in hits]
    assert {f"toggle:{k}" for k in sections.SECTIONS} <= set(keys)  # un interruptor por sección
    assert desk_levels.hit_at(hits, hits[-1].rect.center()) == hits[-1].key and desk_levels.hit_at(hits, QPointF(-5, -5)) == ""


def test_the_cards_of_an_off_section_show_the_switch_to_turn_it_on_and_nothing_else():
    rect = QRectF(20, 20, 560, 640)
    _image, hits = paint(lambda p: desk_levels.paint_detail(p, rect, THEME, 0, "music", FACTS, {"music": False}, ""))
    assert [h.key for h in hits] == ["toggle:music"]
    _image, hits = paint(lambda p: desk_levels.paint_detail(p, rect, THEME, 0, "music", FACTS, {}, ""))
    assert {h.key for h in hits} == {"toggle:music", "open:music"}


def test_the_buttons_of_the_basic_level_and_of_the_settings():
    rect = QRectF(20, 20, 560, 640)
    _image, hits = paint(lambda p: desk_levels.paint_detail(p, rect, THEME, 0, "quick", FACTS, {}, ""))
    assert [h.key for h in hits] == [f"action:{key}" for key, _ in data.QUICK]
    _image, hits = paint(lambda p: desk_levels.paint_detail(p, rect, THEME, 3, "settings", FACTS, {}, ""))
    assert [h.key for h in hits] == [f"action:{key}" for key, _ in data.SETTINGS]
    _image, hits = paint(lambda p: desk_levels.paint_detail(p, rect, THEME, 0, "notes", FACTS, {}, ""))
    assert "open:notes" in {h.key for h in hits}


def test_head_hero_cards_and_foot_paint_in_every_state():
    layout = desk_models.split_layout(1536, 864)
    for level in range(4):
        views = [data.card_view(level, c.key, FACTS, {"notes": False}) for c in data.CARDS[level]]

        def draw(p, level=level, views=views):
            desk_levels.paint_head(p, layout.head, THEME, level)
            desk_levels.paint_hero(p, layout.hero, THEME, "Toca una tarjeta", "Música · Suena")
            desk_levels.paint_cards(p, desk_models.card_rects(layout.cards, len(views)), THEME, level, views, 1, 0)
            desk_levels.paint_foot(p, layout.foot, THEME, "Server · En línea", "Esc · volver")
            desk_levels.paint_toggle(p, QRectF(10, 10, 46, 24), THEME, True, hover=True)
            desk_levels.paint_toggle(p, QRectF(10, 50, 46, 24), THEME, False)

        image, _ = paint(draw, 1536, 864)
        assert image.pixelColor(layout.head.left() + 20, layout.head.top() + 28).alpha() > 0  # el icono de la cabecera
