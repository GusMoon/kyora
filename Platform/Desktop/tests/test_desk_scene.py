"""El escritorio: la torre es lo único que se ve y con lo que se interactúa. El cursor enciende un nivel, un clic lo abre (la
pantalla se divide: el nivel pasa al panel grande, debajo sus tarjetas y a la derecha el detalle), la torre en miniatura y la ✕
vuelven o cambian de nivel, el Server y las carpetas se ponen en el detalle del nivel de almacenamiento, los interruptores de
Configuración encienden y apagan las secciones, y solo se mueve lo que alguien ve (Qt fuera de pantalla)."""
import datetime
from pathlib import Path

from PySide6.QtCore import QEvent, QMimeData, QPointF, QRect, Qt, QUrl
from PySide6.QtGui import QDragEnterEvent, QDropEvent, QKeyEvent, QMouseEvent
from PySide6.QtWidgets import QApplication

from kyora.ui import desk_levels_data as data
from kyora.ui import desk_model, desk_models, desk_scene, hudscreen
from kyora.ui.files_panel import FilesPanel
from kyora.ui.server_view import ServerView
from kyora.ui.theme import THEME

app = QApplication.instance() or QApplication([])
SIZE = (1536, 864)
SIZES = ((1366, 768), (1536, 864), (1920, 1080), (2560, 1440))
NOW = datetime.datetime(2026, 11, 30, 18, 42)


class Screen:
    geometry = QRect(0, 0, *SIZE)
    dpr = 1.0


class Core:
    def __init__(self, devices=None, state="online", roots=None, sections=None, refuse=False):
        self.calls, self.devices, self.state = [], devices, state
        self.roots = roots if roots is not None else []
        self.sections = dict(sections or {})
        self.refuse = refuse

    def __call__(self, action, **payload):
        self.calls.append((action, payload))
        if action == "chat.devices":
            return self.devices or {"ok": True, "data": []}
        if action == "chat.history":
            return {"ok": True, "data": {"messages": [], "state": self.state, "detail": "", "device": "pc",
                                         "usage": 0, "limit": 1_000_000_000, "folder": ""}}
        if action == "files.roots":
            return {"ok": True, "data": {"roots": self.roots, "expanded": []}}
        if action == "notes.list":
            return {"ok": True, "data": [{"id": 1}, {"id": 2}, {"id": 3}]}
        if action == "claude.projects":
            return {"ok": True, "data": {"projects": 3}}
        if action == "config.sections":
            return {"ok": True, "data": dict(self.sections)}
        if action == "config.set_section":
            if self.refuse:
                return {"ok": False, "error": {"code": "internal", "message": "No se pudo guardar"}}
            self.sections[payload["key"]] = payload["on"]
            return {"ok": True, "data": dict(self.sections)}
        return {"ok": True, "data": None}

    def sent(self, action):
        return [p for a, p in self.calls if a == action]


def desk(devices=None, state="online", awake=True, roots=None, sections=None, refuse=False):
    """Un escritorio como lo arma la interfaz: la escena con el panel de carpetas y el Server."""
    core = Core(devices, state, roots, sections, refuse)
    hud = hudscreen.HudScreen(THEME, Screen(), lambda action, **k: None, wallpaper_path=lambda: "", clock=lambda: NOW)
    sight = {"awake": awake, "acts": [], "now": 10.0}
    files = FilesPanel(THEME, hud, lambda: {"roots": [{"kind": "path", "id": "C:/Docs", "name": "Docs", "is_dir": True,
                                                       "detail": ""}], "expanded": []}, lambda path: [],
                       lambda row, ctrl: None)
    server = ServerView(THEME, hud, core, shown=False)
    server._run = lambda job: job()
    scene = desk_scene.DeskScene(THEME, hud, core, files=files, server=server, act=sight["acts"].append,
                                 awake=lambda: sight["awake"], run=lambda job: job(), clock=lambda: sight["now"])
    hud.attach_server(server)
    hud.attach_layer(files)
    hud.attach_layer(scene)
    hud.resize(*SIZE)
    scene.load_state()
    app.processEvents()
    return scene, core, hud, sight


def settle(scene):
    """Termina el viaje de abrir o cerrar un nivel sin esperar a la animación."""
    scene._fly.stop()
    scene._swap.stop()
    scene._set_progress(0.0 if scene._closing else (1.0 if scene.level >= 0 else 0.0))
    scene._flown()
    scene._set_swap(1.0)
    app.processEvents()


def open_level(scene, level, card=None):
    scene.open_level(level, card)
    settle(scene)
    scene.grab()  # (pinta: así se llenan las zonas del detalle)


def mouse(widget, point, kind):
    QApplication.sendEvent(widget, QMouseEvent(kind, QPointF(point), QPointF(point), Qt.LeftButton, Qt.LeftButton,
                                               Qt.NoModifier))


def click(widget, point):
    mouse(widget, point, QEvent.MouseButtonPress)
    mouse(widget, point, QEvent.MouseButtonRelease)


def move(widget, point):
    QApplication.sendEvent(widget, QMouseEvent(QEvent.MouseMove, QPointF(point), QPointF(point), Qt.NoButton,
                                               Qt.NoButton, Qt.NoModifier))


def key(hud, k):
    hud.keyPressEvent(QKeyEvent(QEvent.KeyPress, k, Qt.NoModifier))


def level_spot(scene, level):
    """Un punto de la torre que es del nivel `level`."""
    return desk_model.level_path(scene.tower_plan(), level).boundingRect().center()


# ---------- la torre ----------

def test_the_desk_starts_as_only_the_tower_and_the_panels_are_hidden():
    scene, core, hud, _ = desk()
    assert scene.level == -1 and scene.progress == 0.0 and scene.embedded() == ""
    assert scene.parentWidget() is hud and scene.geometry() == hud.rect()
    assert all(panel.isHidden() for panel in scene.panels.values())
    assert core.sent("config.sections") and not hud.grab().isNull()


def test_the_cursor_lights_the_level_under_it_and_a_click_opens_it():
    for level in range(4):
        scene, _core, _hud, _ = desk()
        opened = []
        scene.changed.connect(opened.append)
        point = level_spot(scene, level)
        assert desk_model.level_at(scene.tower_plan(), point) == level
        move(scene, point)
        assert scene.hover_level == level and scene.cursor().shape() == Qt.PointingHandCursor
        assert not scene.grab().isNull()  # (con su rótulo)
        click(scene, point)
        assert scene.level == level and opened == [level] and scene._fly.running()
        settle(scene)
        assert scene.progress == 1.0 and scene.hover_level == -1


def test_a_click_beside_the_tower_belongs_to_the_desktop():
    scene, _core, hud, _ = desk()
    cleared = []
    hud.empty_clicked.connect(lambda: cleared.append(True))
    far = QPointF(scene.width() * 0.7, scene.height() * 0.2)
    move(scene, far)
    assert scene.hover_level == -1
    event = QMouseEvent(QEvent.MouseButtonPress, far, far, Qt.LeftButton, Qt.LeftButton, Qt.NoModifier)
    scene.mousePressEvent(event)
    assert not event.isAccepted()


def test_the_numbers_open_a_level_from_the_tower():
    scene, _core, hud, _ = desk()
    key(hud, Qt.Key_3)
    assert scene.level == 2
    settle(scene)
    key(hud, Qt.Key_Escape)  # con uno abierto, Esc vuelve a la torre
    assert scene._closing
    settle(scene)
    assert scene.level == -1 and scene.progress == 0.0


# ---------- la pantalla dividida ----------

def test_an_open_level_splits_the_screen_and_gets_back_with_escape_the_cross_or_a_click_in_the_void():
    scene, _core, hud, _ = desk()
    open_level(scene, 1)
    layout = scene.layout()
    assert layout.hero.right() < layout.detail.left() and layout.cards.top() > layout.hero.bottom()
    assert not scene.grab().isNull()
    click(scene, layout.close.center())  # la ✕
    assert scene.level == 1 and scene._closing
    settle(scene)
    assert scene.level == -1
    open_level(scene, 3)
    key(hud, Qt.Key_Escape)
    settle(scene)
    assert scene.level == -1
    open_level(scene, 0)
    assert scene.clear_selection() and scene._closing  # el clic en vacío del escritorio
    settle(scene)


def test_the_mini_tower_changes_level_and_the_cards_change_the_detail():
    scene, _core, hud, _ = desk()
    open_level(scene, 0)
    layout = scene.layout()
    mini = scene.mini_plan()
    spot = desk_model.level_path(mini, 3).boundingRect().center()
    assert layout.tower.contains(spot)
    move(scene, spot)
    assert scene.hover == "tower:3"
    click(scene, spot)
    assert scene.level == 3
    settle(scene)
    scene.grab()
    assert scene.card_key() == "sections"
    click(scene, scene.card_rects()[1].center())
    assert scene.cards[3] == 1 and scene.card_key() == "clock"
    key(hud, Qt.Key_Down)
    assert scene.card_key() == "system"
    key(hud, Qt.Key_Up)
    key(hud, Qt.Key_Up)
    key(hud, Qt.Key_Up)
    assert scene.card_key() == "sections"  # no pasa del principio


def test_every_level_and_card_paints_at_every_size():
    scene, _core, hud, _ = desk()
    scene.set_fact("devices", {"cpu": 40, "ram": 55, "ram_used": 8 * 1024 ** 3, "ram_total": 16 * 1024 ** 3,
                               "disk": 70, "battery": 12, "plugged": False, "volume": 40, "brightness": 70})
    scene.set_fact("now", NOW)
    scene.set_fact("weather", {"temp": 18, "text": "Despejado", "place": "Lima"})
    for width, height in SIZES:
        hud.resize(width, height)  # (la escena sigue a la pantalla)
        for level in range(4):
            for card in range(len(data.CARDS[level])):
                scene.cards[level] = card
                open_level(scene, level, data.CARDS[level][card].key)
                assert not scene.grab().isNull(), (width, height, level, card)
                layout = scene.layout()
                for rect in (layout.hero, layout.cards, layout.detail, layout.foot, layout.tower):
                    assert QRect(0, 0, width, height).contains(rect.toAlignedRect()), (width, level, card)
        scene.close_level()
        settle(scene)


def test_no_buttons_are_drawn_on_the_borders_of_the_screen():
    for width, height in SIZES:
        layout = desk_models.split_layout(width, height)
        assert layout.area.left() >= 24 and layout.area.top() > 16 and width - layout.area.right() >= 24
        assert layout.head.bottom() < layout.hero.top() < layout.foot.top()


# ---------- el nivel de almacenamiento: el Server y las carpetas en el detalle ----------

def test_the_server_and_the_folders_go_in_the_detail_panel_of_the_storage_level():
    scene, core, _hud, _ = desk(roots=[{"name": "Docs"}])
    server, files = scene.panels["server"], scene.panels["files"]
    open_level(scene, 2)
    assert scene.card_key() == "images" and scene.embedded() == "server" and server.shown and not files.shown
    layout = scene.layout()
    assert server.geometry() == layout.detail.united(layout.cards).toAlignedRect() and server.category == "images"
    assert layout.hero.bottom() <= server.mapToParent(server.list.geometry().topLeft()).y()  # la lista, bajo el panel grande
    assert server.mapToParent(server.preview.geometry().topLeft()).x() >= layout.detail.left()  # el contenido, a la derecha
    assert core.sent("chat.history")
    scene.select_card(data.card_index(2, "docs"))
    assert server.category == "docs" and server.shown
    scene.select_card(data.card_index(2, "folders"))
    assert scene.embedded() == "files" and files.shown and not server.shown
    assert files.geometry() == scene.layout().detail.toAlignedRect()
    scene.close_level()
    settle(scene)
    assert not files.shown and not server.shown and scene.embedded() == ""


def test_escape_first_lets_go_of_the_file_chosen_in_the_server_and_then_goes_back_to_the_tower():
    scene, _core, hud, _ = desk()
    server = scene.panels["server"]
    server.on_event({"kind": "message", "incoming": False, "message": {
        "id": "m1", "device": "pc", "status": "sent", "sent_at": "2026-10-30T14:01:00Z", "created_at": "", "error": None,
        "cloud": 1, "attachments": [{"id": "a1", "file_name": "f.png", "mime_type": "image/png", "size_bytes": 10,
                                     "storage_path": "u/f.png", "local_path": None, "kept": 0}]}})
    open_level(scene, 2, "images")
    server.choose("a1")
    key(hud, Qt.Key_Escape)
    assert server.selected == "" and scene.level == 2 and not scene._closing
    key(hud, Qt.Key_Escape)
    assert scene._closing
    settle(scene)


def test_a_file_dropped_on_the_level_is_sent():
    scene, core, _hud, _ = desk()
    open_level(scene, 2, "docs")
    mime = QMimeData()
    mime.setUrls([QUrl.fromLocalFile(__file__)])
    inside = scene.layout().hero.center()
    outside = scene.layout().cards.center()
    scene.dragEnterEvent(QDragEnterEvent(outside.toPoint(), Qt.CopyAction, mime, Qt.LeftButton, Qt.NoModifier))
    assert not scene._dropping
    scene.dragEnterEvent(QDragEnterEvent(inside.toPoint(), Qt.CopyAction, mime, Qt.LeftButton, Qt.NoModifier))
    assert scene._dropping and not scene.grab().isNull()
    scene.dropEvent(QDropEvent(inside, Qt.CopyAction, mime, Qt.LeftButton, Qt.NoModifier))
    assert not scene._dropping and [Path(p) for p in core.sent("chat.send")[-1]["paths"]] == [Path(__file__)]


def test_the_server_follows_the_category_of_what_was_just_sent():
    scene, _core, _hud, _ = desk()
    open_level(scene, 2, "docs")
    scene.panels["server"].category_changed.emit("images")
    assert scene.card_key() == "images"
    scene.panels["server"].category_changed.emit("nada")
    assert scene.card_key() == "images"


# ---------- Configuración: encender y apagar las secciones ----------

def test_the_switches_of_the_settings_level_turn_the_sections_on_and_off_for_real():
    scene, core, _hud, _ = desk()
    changes = []
    scene.section_changed.connect(lambda name, on: changes.append((name, on)))
    open_level(scene, 3)
    assert scene.card_key() == "sections"
    keys = [h.key for h in scene._hits]
    assert "toggle:music" in keys and "toggle:control" in keys  # un interruptor por sección
    hit = next(h for h in scene._hits if h.key == "toggle:music")
    click(scene, hit.rect.center())
    assert core.sent("config.set_section") == [{"key": "music", "on": False}]
    assert changes == [("music", False)] and scene.sections["music"] is False
    assert "Música" in scene.status and "apagada" in scene.status
    scene.grab()
    assert data.card_view(0, "music", scene.facts_view(), scene.sections)[1:] == ("Apagada", None, False)
    click(scene, next(h for h in scene._hits if h.key == "toggle:music").rect.center())
    assert changes[-1] == ("music", True) and scene.sections["music"] is True


def test_a_section_that_could_not_be_changed_says_so_and_stays_as_it_was():
    scene, _core, _hud, _ = desk(refuse=True)
    open_level(scene, 3)
    scene.activate("toggle:chat")
    assert scene.sections.get("chat", True) and scene.status == "No se pudo guardar"


def test_an_off_section_empties_its_card_and_hides_its_panel():
    scene, _core, _hud, _ = desk(sections={"server": False})
    scene.load_state()
    assert scene.sections["server"] is False
    open_level(scene, 2, "images")
    assert scene.embedded() == "" and not scene.panels["server"].shown  # el Server apagado no se enseña
    assert not scene.grab().isNull()
    assert any(h.key == "toggle:server" for h in scene._hits)  # y el detalle dice cómo encenderlo
    scene.set_section("server", True)
    assert scene.embedded() == "server" and scene.panels["server"].shown


def test_the_buttons_of_the_detail_ask_the_interface():
    scene, _core, _hud, sight = desk()
    open_level(scene, 0, "music")
    hit = next(h for h in scene._hits if h.key == "open:music")
    click(scene, hit.rect.center())
    assert sight["acts"] == ["open:music"]
    scene.select_card(data.card_index(0, "quick"))
    scene.grab()
    hit = next(h for h in scene._hits if h.key == "action:wifi")
    click(scene, hit.rect.center())
    assert sight["acts"][-1] == "action:wifi"


# ---------- los datos ----------

def test_the_scene_asks_for_the_phone_the_notes_and_the_folders_and_follows_the_connection():
    seen = {"ok": True, "data": [{"device": "movil", "online": True, "age_seconds": 3, "info": {}}]}
    roots = [{"name": "Documentos"}, {"name": "Descargas"}]
    scene, core, hud, _ = desk(devices=seen, state="offline", roots=roots)
    assert scene.facts["state"] == "offline" and scene.facts["usage"] == (0, 1_000_000_000)
    hud.show()
    app.processEvents()
    assert core.sent("chat.devices") and scene.facts["presence"] == seen
    assert scene.facts["notes"] == 3 and scene.facts["roots"] == 2
    assert scene.facts_view()["claude"] == {"projects": 3, "control": True}
    scene.set_sections({"control": False})
    assert scene.facts_view()["claude"]["control"] is False
    scene.on_event({"kind": "connection", "state": "online"})
    scene.on_event({"kind": "usage", "bytes": 5_000_000, "limit": 1_000_000_000})
    assert scene.facts["state"] == "online" and scene.facts["usage"] == (5_000_000, 1_000_000_000)
    for level in range(4):
        open_level(scene, level)
        assert not hud.grab().isNull()
    hud.hide()


def test_the_cards_say_what_they_hold():
    scene, _core, _hud, _ = desk()
    scene.set_fact("notes", 7)
    scene.set_fact("playing", "Una canción")
    assert data.card_view(0, "notes", scene.facts_view(), scene.sections)[:2] == ("Tus notas en .md", "7")
    assert data.card_view(0, "music", scene.facts_view(), scene.sections)[:2] == ("Una canción", "Suena")
    assert data.card_view(2, "docs", scene.facts_view(), scene.sections)[0] == "0 archivos"


# ---------- lo que se mueve ----------

def test_it_beats_only_while_someone_can_see_it():
    scene, _core, hud, sight = desk(awake=False)
    hud.show()
    app.processEvents()
    scene._awake_at = -10.0
    assert not scene.animating() and scene.pulse() is False
    sight["awake"], sight["now"] = True, 12.5
    scene._awake_at = -10.0
    assert scene.animating() and scene.pulse() is True and scene.now == 2.5
    assert scene._pulse.interval() == 1000 // THEME.model_fps
    hud.hide()
    assert scene.pulse() is False


def test_the_toggle_of_a_level_opens_it_and_a_second_time_closes_it():
    scene, _core, _hud, _ = desk()
    scene.toggle(2)  # Ctrl+Shift+C
    assert scene.level == 2
    settle(scene)
    scene.toggle(2)
    assert scene._closing
    settle(scene)
    assert scene.level == -1
    scene.toggle(2, "folders")
    assert scene.card_key() == "folders"
    settle(scene)
    scene.toggle(3)  # de un nivel a otro, sin pasar por la torre
    assert scene.level == 3 and scene._swap.running() and not scene._closing
