"""El escritorio con sus tres modelos: dónde va cada uno, el árbol que gira (y se para cuando nadie lo ve), qué abre
cada modelo, un solo panel a la vez y el estado de Supabase y del cel junto al servidor (Qt fuera de pantalla)."""
from PySide6.QtCore import QEvent, QPointF, QRect, Qt
from PySide6.QtGui import QKeyEvent, QMouseEvent
from PySide6.QtWidgets import QApplication

from kyora.ui import desk_info, desk_models, desk_scene, hudscreen, iso3d
from kyora.ui.files_panel import FilesPanel
from kyora.ui.server_view import ServerView
from kyora.ui.theme import THEME

app = QApplication.instance() or QApplication([])
SIZE = (1536, 864)
SIZES = ((1366, 768), (1536, 864), (1920, 1080), (2560, 1440))


class Screen:
    geometry = QRect(0, 0, *SIZE)
    dpr = 1.0


class Core:
    def __init__(self, devices=None, state="online"):
        self.calls, self.devices, self.state = [], devices, state

    def __call__(self, action, **payload):
        self.calls.append((action, payload))
        if action == "chat.devices":
            return self.devices or {"ok": True, "data": []}
        if action == "chat.history":
            return {"ok": True, "data": {"messages": [], "state": self.state, "detail": "", "device": "pc",
                                         "usage": 0, "limit": 1_000_000_000, "folder": ""}}
        if action == "files.roots":
            return {"ok": True, "data": {"roots": [], "expanded": []}}
        return {"ok": True, "data": None}

    def sent(self, action):
        return [p for a, p in self.calls if a == action]


def desk(devices=None, state="online", awake=True):
    """Un escritorio como lo arma la interfaz: la escena, el panel de carpetas y el Server."""
    core = Core(devices, state)
    hud = hudscreen.HudScreen(THEME, Screen(), lambda action, **k: None, wallpaper_path=lambda: "")
    sight = {"awake": awake, "calendar": 0}

    def calendar():
        sight["calendar"] += 1

    scene = desk_scene.DeskScene(THEME, hud, core, open_calendar=calendar, awake=lambda: sight["awake"],
                                 run=lambda job: job())
    files = FilesPanel(THEME, hud, lambda: {"roots": [], "expanded": []}, lambda path: [], lambda row, ctrl: None)
    server = ServerView(THEME, hud, core, shown=False)
    server._run = lambda job: job()
    scene.panels = {"files": files, "server": server}
    files.back.connect(lambda: scene._closed_by_panel("files"))
    server.back.connect(lambda: scene._closed_by_panel("server"))
    hud.attach_server(server)
    hud.attach_layer(files)
    hud.attach_layer(scene)
    hud.resize(*SIZE)
    scene.load_state()
    app.processEvents()
    return scene, core, hud, sight


def click(widget, point):
    for kind in (QEvent.MouseButtonPress, QEvent.MouseButtonRelease):
        QApplication.sendEvent(widget, QMouseEvent(kind, QPointF(point), QPointF(point), Qt.LeftButton,
                                                   Qt.LeftButton, Qt.NoModifier))


def escape(hud):
    hud.keyPressEvent(QKeyEvent(QEvent.KeyPress, Qt.Key_Escape, Qt.NoModifier))


def center(scene, key):
    return scene._hull(key).boundingRect().center()


# ---------- dónde va cada cosa ----------

def test_the_tree_goes_under_the_clock_the_pc_top_right_and_the_server_bottom_right():
    for width, height in SIZES:
        layer_h = height - THEME.band_height
        plan = desk_models.desk_layout(width, layer_h, THEME)
        clock = desk_info.clock_rect(width, height, THEME)
        screen = QRect(0, 0, width, layer_h)
        for name in ("left", "pc", "pc_caption", "server", "server_caption", "status", "info"):
            assert screen.contains(getattr(plan, name).toAlignedRect()), (width, name)
        assert plan.left.top() > clock.bottom() and plan.left.left() == THEME.desk_margin  # el árbol, bajo la hora
        assert plan.pc.left() > width * 0.75 and plan.pc.top() < 60  # la PC, arriba a la derecha
        assert plan.server.left() > width * 0.75 and plan.server.bottom() > layer_h - 220  # el servidor, abajo
        assert plan.status.right() < plan.server.left() and plan.status.bottom() > layer_h - 60  # el estado, a su lado
        for a, b in (("left", "info"), ("info", "pc"), ("info", "server"), ("pc", "server"), ("info", "status")):
            assert not getattr(plan, a).intersects(getattr(plan, b)), (width, a, b)


def test_the_pc_and_the_server_are_picked_where_they_are_drawn():
    scene, _core, _hud, _ = desk()
    plan = scene.plan()
    assert scene.pick(center(scene, "pc")) == "pc" and scene.pick(plan.pc_caption.center()) == "pc"
    assert scene.pick(center(scene, "server")) == "server" and scene.pick(plan.status.center()) == "server"
    assert scene.pick(scene._tree_box().center()) == "tree"
    assert scene.pick(plan.info.center()) == ""  # el centro está vacío: es del escritorio


# ---------- el árbol ----------

def test_the_tree_turns_on_its_axis_and_is_red_and_gold_on_green():
    a, b = desk_models.tree_segments(0.0), desk_models.tree_segments(90.0)
    assert len(a) == len(b) and {s[2] for s in a} == {"green", "red", "gold"}
    assert {front for *_rest, front in a} == {True, False}  # lo de delante y lo de atrás se distinguen
    assert [s[3] for s in a] != [s[3] for s in b]  # al girar, cambia lo que queda delante
    assert {color for _p, color in desk_models.tree_baubles()} == {"red", "gold"}
    for points, *_rest in desk_models.tree_strokes():
        for x, _y, z in points:
            assert x * x + z * z <= 1.75 ** 2  # cabe en el cilindro con que se encaja: no se sale al girar
    rect = QRect(0, 0, 500, 640)
    scale, origin = desk_models.tree_fit(rect)
    for yaw in (0, 45, 90, 200):
        for points, *_rest in desk_models.tree_strokes():
            for pt in points:
                assert rect.adjusted(-1, -1, 1, 1).contains(iso3d.project(pt, scale, origin, yaw,
                                                                         desk_models.TREE_PITCH).toPoint())


def test_the_tree_spins_only_while_someone_can_see_it():
    scene, _core, hud, sight = desk()
    hud.show()
    app.processEvents()
    before = scene.yaw
    assert scene.spin() and scene.yaw == before + desk_models.SPIN_STEP
    sight["awake"] = False  # ventanas encima: no gira
    scene._awake_at = -10
    assert not scene.spin() and scene.yaw == before + desk_models.SPIN_STEP
    sight["awake"] = True
    scene._awake_at = -10
    scene.open("files")
    scene._fade.stop()
    scene._set_tree_opacity(0.0)  # con un panel encima, el árbol se apaga y no gira
    assert not scene.spin()
    hud.hide()


def test_clicking_the_tree_opens_the_calendar():
    scene, _core, _hud, sight = desk()
    click(scene, scene._tree_box().center())
    assert sight["calendar"] == 1 and scene.current == ""


# ---------- los paneles ----------

def test_the_pc_opens_the_folders_and_the_server_opens_the_server_one_at_a_time():
    scene, _core, hud, _ = desk()
    files, server = scene.panels["files"], scene.panels["server"]
    click(scene, center(scene, "pc"))
    assert scene.current == "files" and files.shown and not server.shown
    click(scene, center(scene, "server"))
    assert scene.current == "server" and server.shown and not files.shown  # solo uno a la vez
    assert server.source == scene.plan().server  # los módulos salen del servidor pequeño
    click(scene, center(scene, "server"))  # otro clic lo cierra
    assert scene.current == "" and not server.shown
    hud.hide()


def test_escape_and_a_click_in_the_void_close_the_open_panel_and_the_tree_comes_back():
    scene, _core, hud, _ = desk()
    scene.open("files")
    escape(hud)
    assert scene.current == "" and not scene.panels["files"].shown
    scene.open("server")
    escape(hud)  # sin nada elegido en el Server, Esc lo cierra
    assert scene.current == "" and not scene.panels["server"].shown
    scene.open("files")
    assert scene.clear_selection() and scene.current == ""
    assert scene._fade.running()  # el árbol vuelve a encenderse
    hud.hide()


def test_ctrl_shift_c_opens_and_closes_the_server():
    scene, _core, _hud, _ = desk()
    scene.toggle("server")
    assert scene.current == "server"
    scene.toggle("server")
    assert scene.current == ""


# ---------- el estado ----------

def test_the_status_says_if_supabase_is_online_and_when_the_phone_was_seen():
    online = {"ok": True, "data": [{"device": "movil", "online": True, "age_seconds": 5, "info": {"battery": 80}}]}
    seen = {"ok": True, "data": [{"device": "movil", "online": False, "age_seconds": 720, "info": {}}]}
    assert desk_scene.phone_text(None) == ("Buscando…", "dim")
    assert desk_scene.phone_text(online) == ("En línea · 80 %", "holo")
    assert desk_scene.phone_text(seen) == ("Visto hace 12 min", "dim")
    assert desk_scene.phone_text({"ok": True, "data": [{"device": "pc", "online": True}]}) == ("Sin datos", "dim")
    assert desk_scene.phone_text({"ok": False, "error": {"code": "no_bridge", "message": ""}})[1] == "warn"
    assert desk_scene.phone_text({"ok": False, "error": {"code": "offline", "message": ""}}) == ("Sin datos", "dim")
    assert desk_scene.supabase_text("online") == ("En línea", "holo")
    assert desk_scene.supabase_text("offline")[1] == "warn" and desk_scene.supabase_text(None)[1] == "dim"
    assert desk_scene.server_online("online") is True and desk_scene.server_online("offline") is False
    assert desk_scene.server_online("connecting") is None


def test_the_scene_asks_for_the_phone_and_follows_the_connection():
    seen = {"ok": True, "data": [{"device": "movil", "online": True, "age_seconds": 3, "info": {}}]}
    scene, core, hud, _ = desk(devices=seen, state="offline")
    assert scene.state == "offline"  # lo que ya sabía el servicio
    hud.show()
    app.processEvents()
    assert core.sent("chat.devices") and desk_scene.phone_text(scene.presence)[0] == "En línea"
    scene.on_event({"kind": "connection", "state": "online"})
    assert scene.state == "online"
    assert not hud.grab().isNull()  # se pinta con todo
    hud.hide()
