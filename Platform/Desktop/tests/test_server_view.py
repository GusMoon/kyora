"""El Server en el escritorio: parte del fondo (no es una ventana), el modelo quieto, la lista al elegir un módulo, el
contenido al elegir un archivo, sus acciones, Limpiar, soltar y pegar para enviar, y mostrarlo u ocultarlo (Qt fuera de
pantalla)."""
from datetime import date
from pathlib import Path

import pytest
from PySide6.QtCore import QEvent, QMimeData, QPointF, QRect, QRectF, Qt, QTimer, QUrl
from PySide6.QtGui import (
    QDragEnterEvent,
    QDragMoveEvent,
    QDropEvent,
    QImage,
    QKeyEvent,
    QMouseEvent,
)
from PySide6.QtWidgets import QApplication

from kyora import app as core_app
from kyora import config
from kyora.chat import categories
from kyora.ui import desk_info, desk_models, hudscreen, server_model, server_view
from kyora.ui.explorer import preview
from kyora.ui.theme import HOLO_GRAY, THEME, contrast, hologram_tone

app = QApplication.instance() or QApplication([])
SIZE = (1536, 864)


class Screen:
    geometry = QRect(0, 0, *SIZE)
    dpr = 1.0


def att(n, name="foto.png", mime="image/png", size=1234, **extra):
    return {"id": f"a{n}", "file_name": name, "mime_type": mime, "size_bytes": size, "storage_path": f"u/c/m/{name}",
            "local_path": None, "kept": 0, **extra}


def msg(n, attachment=None, device="pc", status="sent", error=None, cloud=1):
    stamp = f"2026-10-30T14:{n:02d}:00Z"
    return {"id": f"m{n}", "device": device, "status": status, "sent_at": stamp, "created_at": stamp, "error": error,
            "cloud": cloud, "attachments": [attachment or att(n, f"f{n}.zip", "application/zip")]}


class Core:
    """El núcleo falso: apunta lo que se le pide."""

    def __init__(self, messages=(), state="online", detail=""):
        self.calls, self.messages, self.state, self.detail, self.fail = [], list(messages), state, detail, None

    def __call__(self, action, **payload):
        self.calls.append((action, payload))
        if action == "chat.history":
            return {"ok": True, "data": {"messages": self.messages, "state": self.state, "detail": self.detail,
                                         "device": "pc", "usage": 120_000_000, "limit": 1_000_000_000,
                                         "folder": "C:/Kyora Server"}}
        if self.fail:
            return {"ok": False, "error": {"code": "too_big", "message": self.fail}}
        if action == "chat.clean":
            return {"ok": True, "data": {"count": 2, "bytes": 3_000_000}}
        return {"ok": True, "data": None}

    def sent(self, action):
        return [p for a, p in self.calls if a == action]


def view(messages=(), state="online", shown=True, detail="", front=False):
    """Un escritorio con su Server, como lo arma la interfaz."""
    core = Core(messages, state, detail)
    desk = hudscreen.HudScreen(THEME, Screen(), lambda action, **k: core.calls.append((action, k)),
                               wallpaper_path=lambda: "")
    sight = {"front": front}
    server = server_view.ServerView(THEME, desk, core, shown=shown, in_sight=lambda: sight["front"],
                                    step_back=lambda: core.calls.append(("step_back", {})))
    server._run = lambda job: job()  # sin hilos
    desk.attach_server(server)
    desk.resize(*SIZE)
    server.resize(SIZE[0], SIZE[1] - THEME.band_height)
    server._arrange()
    app.processEvents()
    return server, core, desk, sight


def key(widget, k, mods=Qt.NoModifier, text=""):
    widget.keyPressEvent(QKeyEvent(QEvent.KeyPress, k, mods, text))


def mouse(widget, point, kind=QEvent.MouseButtonRelease):
    event = QMouseEvent(kind, QPointF(point), QPointF(point), Qt.LeftButton, Qt.LeftButton, Qt.NoModifier)
    QApplication.sendEvent(widget, event)


def click(widget, point):
    mouse(widget, point, QEvent.MouseButtonPress)
    mouse(widget, point)


def module(server, name):
    """Un clic en el rótulo de un módulo."""
    click(server.model, server.model.plan().labels[name].center())


def urls(*paths):
    mime = QMimeData()
    mime.setUrls([QUrl.fromLocalFile(str(p)) for p in paths])
    return mime


def drag(server, point, mime):
    enter = QDragEnterEvent(point.toPoint(), Qt.CopyAction, mime, Qt.LeftButton, Qt.NoModifier)
    server.dragEnterEvent(enter)
    move = QDragMoveEvent(point.toPoint(), Qt.CopyAction, mime, Qt.LeftButton, Qt.NoModifier)
    server.dragMoveEvent(move)
    marked = server._dragging
    server.dropEvent(QDropEvent(point, Qt.CopyAction, mime, Qt.LeftButton, Qt.NoModifier))
    return marked


# ---------- utilidades y cuentas ----------

def test_categories_split_by_mime_and_count_sizes():
    messages = [msg(1, att(1, "a.png", "image/png", 100)), msg(2, att(2, "b.mp3", "audio/mpeg", 300)),
                msg(3, att(3, "c.mp4", "video/mp4", 600)), msg(4, att(4, "d.zip", "application/zip", 0))]
    stats = categories.summary(messages)
    assert [stats[k]["count"] for k, _ in categories.CATEGORIES] == [1, 1, 1, 1]
    assert stats["video"]["share"] == pytest.approx(0.6) and stats["docs"]["bytes"] == 0
    assert categories.category_of("") == "docs" and categories.category_of("IMAGE/JPEG") == "images"
    assert [a["id"] for _m, a in categories.items(messages)] == ["a4", "a3", "a2", "a1"]  # lo más nuevo primero


def test_only_what_is_saved_here_can_leave_the_cloud(tmp_path):
    saved = tmp_path / "a.png"
    saved.write_bytes(b"x")
    here = msg(1, att(1, "a.png", size=10, local_path=str(saved), kept=1))
    gone = msg(2, att(2, "b.png", size=20, local_path=str(tmp_path / "no"), kept=1))
    pending = msg(3, att(3, "c.png", size=30, local_path=str(saved), kept=1), status="pending")
    off = msg(4, att(4, "d.png", size=40, local_path=str(saved), kept=1), cloud=0)
    video = msg(5, att(5, "v.mp4", "video/mp4", size=50, local_path=str(saved), kept=1))
    chosen, size = categories.clean_plan([here, gone, pending, off, video], "images")
    assert [m["id"] for m in chosen] == ["m1"] and size == 10
    assert categories.clean_plan([here, gone, pending, off, video])[1] == 60


def test_texts_of_place_time_usage_and_device():
    assert server_view.when_text("2026-10-30T10:00:00Z", today=date(2027, 1, 2)).endswith("2026")
    assert server_view.usage_text(None, 1) == "" and "/" in server_view.usage_text(312_000_000, 1_000_000_000)
    assert server_view.device_name("movil") == "Móvil" and server_view.device_name("pc") == "PC"
    sent = msg(1)
    assert server_view.place_text(sent, sent["attachments"][0], None) == "SOLO NUBE"
    assert server_view.place_text(sent, sent["attachments"][0], "C:/x") == "NUBE + PC"
    assert server_view.place_text(msg(2, cloud=0), msg(2)["attachments"][0], "C:/x") == "SOLO PC"
    assert server_view.place_text(msg(3, status="pending"), msg(3)["attachments"][0], None) == "EN ESPERA"
    assert server_view.place_text(msg(4, status="pending", error="x"), msg(4)["attachments"][0], None) == "ERROR"


def test_the_tag_says_where_a_file_came_from_when_another_device_sent_it():
    mine, phone = msg(1), msg(2, device="movil")
    assert server_view.place_tag(mine, mine["attachments"][0], "C:/x") == "NUBE + PC"
    assert server_view.place_tag(phone, phone["attachments"][0], "C:/x") == "NUBE + PC · DESDE MÓVIL"
    assert server_view.place_tag(phone, phone["attachments"][0], None) == "SOLO NUBE · DESDE MÓVIL"
    waiting = msg(3, device="movil", status="pending")
    assert server_view.place_tag(waiting, waiting["attachments"][0], None) == "EN ESPERA"


def test_the_hologram_takes_the_wallpaper_hue_and_always_shows_on_the_dark_background():
    for accent in ("#c78b6a", "#1f3a93", "#5a0f0f", "#35d4ff"):
        tone = hologram_tone(accent)
        assert contrast(tone, THEME.frame) >= 7.0
        assert THEME.with_accent(accent).holo == tone
    red, green, blue = (int(hologram_tone("#c78b6a")[i:i + 2], 16) for i in (1, 3, 5))
    assert red > green > blue  # el mismo matiz cálido del fondo
    assert hologram_tone("#9a9a9c") == HOLO_GRAY  # un fondo sin color: blanco frío


# ---------- parte del fondo ----------

def test_it_is_part_of_the_desktop_never_a_window_and_starts_with_only_the_model():
    server, core, desk, _ = view([msg(1, att(1, "a.zip", "application/zip")), msg(2, att(2, "b.png"))])
    assert server.parentWidget() is desk and not server.isWindow() and server.shown
    assert server.geometry().bottom() < desk.height() - THEME.band_height + 1  # la banda de abajo queda libre
    assert server.category == "" and server.selected == ""
    assert server.list.isHidden() and server.preview.isHidden() and core.sent("chat.fetch_attachment") == []
    assert server.model.stats["docs"]["count"] == 1 and server.usage == 120_000_000
    assert not desk.grab().isNull()


def test_the_zones_leave_the_clock_and_the_band_alone_and_do_not_overlap():
    for width, height in ((1366, 768), (1536, 864), (1920, 1080), (2560, 1440)):
        r = server_view.zones(width, height, THEME)
        floor = desk_info.band_rect(width, height, THEME).top()
        screen = QRect(0, 0, width, height)
        for name, rect in r.items():
            assert screen.contains(rect.toAlignedRect()) and rect.bottom() <= floor, (width, name)
        clock = desk_info.clock_rect(width, height, THEME)
        desk = desk_models.desk_layout(width, height - THEME.band_height, THEME)
        assert r["model"].left() == THEME.desk_margin and r["model"].top() > clock.bottom()  # bajo la hora
        assert r["model"].right() < r["frame"].left() and r["model"].right() < r["title"].left()  # a la izquierda
        assert r["head"].bottom() < r["files"].top() and r["files"].right() < r["preview"].left()
        assert r["head"].bottom() < r["preview"].top() and r["preview"].bottom() < r["actions"].top()
        right = max(rect.right() for rect in r.values())
        assert right < desk.pc.left() and right < desk.server.left()  # la PC y el servidor quedan libres
        assert all(rect.bottom() < desk.status.top() for rect in r.values() if rect.right() > desk.status.left())


# ---------- el modelo ----------

def test_the_model_has_a_labelled_module_per_category_top_to_bottom():
    plan = server_model.layout(824, 610)
    keys = [k for k, _ in categories.CATEGORIES]
    assert list(plan.shapes) == keys
    centers = [plan.shapes[k].boundingRect().center() for k in keys]
    assert [c.y() for c in centers] == sorted(c.y() for c in centers)
    for name, center in zip(keys, centers):
        assert server_model.pick(plan, center) == name
        assert server_model.pick(plan, plan.labels[name].center()) == name
        assert QRect(0, 0, 824, 610).contains(plan.labels[name].toAlignedRect())
    assert set(plan.right.values()) == {True, False}  # rótulos a los dos lados
    assert server_model.pick(plan, QPointF(-50, -50)) == ""


def test_the_model_never_moves():
    server, _core, _desk, _ = view([msg(1, att(1, "a.png"))])
    model = server.model
    before = (model.geometry(), model.plan().origin, model.plan().scale)
    assert model.findChildren(QTimer) == []  # sin animaciones
    mouse(model, model.plan().shapes["audio"].boundingRect().center(), QEvent.MouseButtonPress)
    mouse(model, QPointF(5, 5), QEvent.MouseMove)  # arrastrarlo no lo gira
    mouse(model, QPointF(5, 5))
    assert server.category == ""
    module(server, "images")
    assert (model.geometry(), model.plan().origin, model.plan().scale) == before
    assert not model.grab().isNull()


# ---------- elegir ----------

def test_choosing_a_module_lists_its_names_below_and_a_second_click_hides_them():
    server, _core, _desk, _ = view([msg(1, att(1, "a.zip", "application/zip")), msg(2, att(2, "b.zip", "application/zip")),
                                    msg(3, att(3, "c.png"))])
    module(server, "docs")
    assert server.category == "docs" and not server.list.isHidden()
    assert [a["file_name"] for _m, a in server.list.rows] == ["b.zip", "a.zip"]
    assert server.list.geometry().left() > server.model.geometry().right()  # a la derecha del modelo
    assert server.selected == "" and server.preview.isHidden()  # el contenido, solo al elegir un archivo
    module(server, "docs")
    assert server.category == "" and server.list.isHidden()


def test_choosing_a_name_shows_its_content_on_the_right(tmp_path):
    path = tmp_path / "nota.txt"
    path.write_text("hola", encoding="utf-8")
    server, _core, _desk, _ = view([msg(1, att(1, "nota.txt", "text/plain", local_path=str(path), kept=1))])
    module(server, "docs")
    click(server.list, QPointF(40, 10))
    assert server.selected == "a1" and not server.preview.isHidden() and server.preview.path == str(path)
    assert server.preview.geometry().left() > server.list.geometry().right()


def test_a_click_on_nothing_belongs_to_the_desktop():
    server, _core, desk, _ = view([msg(1)])
    cleared = []
    desk.empty_clicked.connect(lambda: cleared.append(True))
    module(server, "docs")
    click(server, server.rects()["head"].center())  # sobre el Server: no es el escritorio
    assert cleared == []
    click(server, QPointF(10, 400))
    assert cleared == [True]
    click(server.model, QPointF(2, 2))
    assert cleared == [True, True]
    assert server.clear_selection() and server.category == "" and not server.clear_selection()


def test_the_keys_work_with_the_desktop_in_front_and_escape_first_lets_go_of_the_choice():
    server, _core, desk, _ = view([msg(1, att(1, "a.png")), msg(2, att(2, "b.mp3", "audio/mpeg"))])
    desk.bring_front()
    key(desk, Qt.Key_Right)
    assert server.category == "images"
    key(desk, Qt.Key_Right)
    assert server.category == "audio"
    key(desk, Qt.Key_Down)
    assert server.selected == "a2"
    key(desk, Qt.Key_4)
    assert server.category == "docs" and server.list.rows == []
    key(desk, Qt.Key_Left)
    assert server.category == "video"
    closed = []
    server.back.connect(lambda: closed.append(True))
    key(desk, Qt.Key_Escape)
    assert server.category == "" and desk.front and closed == []
    key(desk, Qt.Key_Escape)  # sin nada elegido, Esc lo cierra (lo cierra quien lo abrió: el escritorio)
    assert closed == [True] and desk.front
    desk.hide()


# ---------- lo que llega ----------

def test_events_add_replace_and_remove_files_and_update_usage_and_connection():
    server, core, _desk, _ = view([msg(1, att(1, "a.png"))])
    module(server, "images")
    server.on_event({"kind": "message", "message": msg(2, att(2, "b.png")), "incoming": True})
    assert [a["id"] for _m, a in server.list.rows] == ["a2", "a1"]
    server.on_event({"kind": "status", "id": "m2", "message": msg(2, att(2, "c.png"))})
    assert server.list.rows[0][1]["file_name"] == "c.png"
    server.on_event({"kind": "deleted", "id": "m1"})
    assert [a["id"] for _m, a in server.list.rows] == ["a2"]
    server.on_event({"kind": "usage", "bytes": 5, "limit": 10})
    server.on_event({"kind": "connection", "state": "offline"})
    assert server.usage == 5 and server.status()[0].startswith("Sin conexión")
    asked = len(core.sent("chat.history"))
    server.on_event({"kind": "connection", "state": "online"})  # al conectar se lee todo lo guardado
    assert len(core.sent("chat.history")) == asked + 1


def test_incoming_files_notify_unless_the_desktop_is_in_front():
    server, _core, _desk, sight = view(front=True)
    said = []
    server.notify.connect(said.append)
    server.on_event({"kind": "message", "message": msg(1, device="movil"), "incoming": True})
    assert said == []
    sight["front"] = False  # puede haber ventanas encima
    server.on_event({"kind": "message", "message": msg(2, device="movil"), "incoming": True})
    assert said and "Móvil" in said[0]


def test_a_file_in_the_cloud_is_fetched_when_chosen_and_previewed_when_it_arrives(tmp_path):
    server, core, _desk, _ = view([msg(1, att(1, "a.txt", "text/plain"))])
    module(server, "docs")
    assert core.sent("chat.fetch_attachment") == []
    server.choose("a1")
    assert core.sent("chat.fetch_attachment")[-1] == {"message_id": "m1", "attachment_id": "a1"}
    path = tmp_path / "a.txt"
    path.write_text("hola", encoding="utf-8")
    server.on_event({"kind": "attachment", "message_id": "m1", "attachment_id": "a1", "path": str(path), "open": False})
    assert server.preview.path == str(path)


# ---------- acciones ----------

def test_actions_open_reveal_copy_and_the_dangerous_ones_need_a_second_press(tmp_path):
    path = tmp_path / "a.png"
    QImage(4, 4, QImage.Format_RGB32).save(str(path))
    server, core, _desk, _ = view([msg(1, att(1, "a.png", local_path=str(path), kept=1))])
    module(server, "images")
    server.choose("a1")

    def press(name):
        click(server, server.action_rects()[name].center())

    press("open")
    assert core.sent("chat.fetch_attachment")[-1]["open"] is True
    press("reveal")
    assert core.sent("chat.reveal") == [{"message_id": "m1", "attachment_id": "a1"}]
    press("copy")
    assert QApplication.clipboard().mimeData().urls()[0].toLocalFile() == str(path).replace("\\", "/")
    press("cloud")
    assert core.sent("chat.remove_cloud") == [] and server._armed == ("cloud", "a1")
    press("cloud")
    assert core.sent("chat.remove_cloud") == [{"id": "m1"}]
    key(server, Qt.Key_Delete)
    assert core.sent("chat.delete") == []
    key(server, Qt.Key_Delete)
    assert core.sent("chat.delete") == [{"id": "m1"}]


def test_the_buttons_under_the_content_fit_their_zone():
    server, _core, _desk, _ = view()
    area = server.rects()["actions"]
    rects = server.action_rects()
    assert list(rects) == [k for k, _ in server_view.ACTIONS]
    assert all(area.adjusted(-1, -1, 1, 1).contains(r) for r in rects.values())
    head = server.rects()["head"]
    assert all(head.adjusted(-1, -1, 1, 1).contains(r) for r in server.tool_rects().values())


def test_clean_says_how_much_first_and_frees_it_on_the_second_press(tmp_path):
    path = tmp_path / "a.png"
    path.write_bytes(b"x")
    server, core, _desk, _ = view([msg(1, att(1, "a.png", size=10, local_path=str(path), kept=1)), msg(2)])

    def press():
        click(server, server.tool_rects()["clean"].center())

    press()
    assert core.sent("chat.clean") == [] and "1 archivo " in server._note and server._warn
    press()
    assert core.sent("chat.clean") == [{"category": None}] and "2 archivos" in server._note
    module(server, "docs")
    press()
    assert core.sent("chat.clean") == [{"category": None}] and "nada que limpiar" in server._note


def test_dropping_on_the_model_sends_at_once_and_dropping_elsewhere_does_not(tmp_path):
    server, core, _desk, _ = view()
    video = tmp_path / "clip.mp4"
    video.write_bytes(b"v")
    folder = tmp_path / "fotos"
    folder.mkdir()
    mime = urls(video, folder, tmp_path / "no-existe")
    assert not drag(server, QPointF(20, 500), mime) and core.sent("chat.send") == []  # en cualquier otra parte, no
    assert drag(server, server.rects()["model"].center(), mime) and not server._dragging
    assert [Path(p) for p in core.sent("chat.send")[-1]["paths"]] == [video, folder]


def test_paste_sends_copied_files_and_screenshots_but_never_text(tmp_path):
    server, core, _desk, _ = view()
    doc = tmp_path / "a.pdf"
    doc.write_bytes(b"%PDF")
    QApplication.clipboard().setText("un texto")
    click(server, server.tool_rects()["paste"].center())
    assert core.sent("chat.send") == [] and "solo se envían archivos" in server._note
    QApplication.clipboard().setMimeData(urls(doc))
    key(server, Qt.Key_V, Qt.ControlModifier)
    assert [Path(p) for p in core.sent("chat.send")[-1]["paths"]] == [doc]
    image = QImage(8, 8, QImage.Format_RGB32)
    image.fill(Qt.red)
    QApplication.clipboard().setImage(image)
    click(server, server.tool_rects()["paste"].center())
    shot = Path(core.sent("chat.send")[-1]["paths"][0])
    assert shot.suffix == ".png" and shot.is_file()


def test_the_file_dialog_opens_after_the_desktop_steps_back(monkeypatch, tmp_path):
    server, core, _desk, _ = view()
    chosen = tmp_path / "a.zip"
    chosen.write_bytes(b"z")

    def dialog(parent, *_args):
        assert parent is None and core.calls[-1][0] == "step_back"
        return [str(chosen)], ""

    monkeypatch.setattr(server_view.QFileDialog, "getOpenFileNames", dialog)
    click(server, server.tool_rects()["send"].center())
    assert core.sent("chat.send") == [{"paths": [str(chosen)]}]


def test_a_refused_file_says_why():
    server, core, _desk, _ = view()
    core.fail = "«x» pesa 80 MB; el máximo es 50 MB"
    server.send(["C:/x"])
    assert server._warn and "50 MB" in server._note


# ---------- mostrar y ocultar ----------

def test_it_hides_and_shows_without_remembering_it():
    server, core, desk, _sight = view([msg(1)])
    changes = []
    server.shown_changed.connect(changes.append)
    module(server, "docs")
    server.toggle()
    assert not server.shown and server.isHidden() and server.category == ""
    assert core.sent("config.set_option") == []  # el escritorio arranca siempre con sus modelos
    assert not desk.grab().isNull()
    server.toggle()
    assert server.shown and not server.isHidden() and changes == [False, True]


def test_it_unfolds_out_of_the_small_server_and_folds_back_into_it():
    server, _core, _desk, _ = view([msg(1)], shown=False)
    source = QRectF(1300, 560, 160, 150)
    server.set_source(source)
    server.set_shown(True)
    assert server.unfold == 0.0 and server.model.spread == 0.0  # sale del servidor pequeño...
    assert QRectF(server.model.geometry()).intersects(source)
    server._unfolding.stop()
    server._set_unfold(1.0)  # ...y acaba desplegado a la izquierda
    assert server.model.spread == 1.0 and QRectF(server.model.geometry()) == server.rects()["model"].toAlignedRect()
    server.set_shown(False)
    assert not server.isHidden() and server._unfolding.running()  # se recoge antes de irse
    server._unfolding.stop()
    server._set_unfold(0.0)
    server._unfolded()
    assert server.isHidden()


def test_hidden_from_the_start_it_asks_for_nothing_and_still_notifies():
    server, core, _desk, _ = view(shown=False, front=True)
    said = []
    server.notify.connect(said.append)
    assert not server.shown and core.sent("chat.history") == []
    server.on_event({"kind": "message", "message": msg(1, device="movil"), "incoming": True})
    assert said


def test_there_is_no_setting_to_keep_it_open():
    assert "server_desktop" not in config.DEFAULTS and "server_desktop" not in core_app.OPTIONS


def test_the_status_says_why_and_showing_it_again_retries_a_wrong_password():
    server, core, _desk, _ = view(state="auth_error")
    assert ("chat.reload", {}) in core.calls
    text, tone = server.status()
    assert text.startswith("No se pudo entrar") and "contraseña" in text and tone == "warn"
    server.on_event({"kind": "connection", "state": "offline", "detail": "Falta crear la base de datos"})
    assert server.status()[0] == "Sin conexión · Falta crear la base de datos"
    server.on_event({"kind": "connection", "state": "offline", "detail": server_view.NO_NETWORK})
    assert server.status()[0] == "Sin conexión · los archivos saldrán al volver"
    _online, calls, _d, _s = view()
    assert ("chat.reload", {}) not in calls.calls
    starting, calls, _d, _s = view(state="unconfigured")  # el servicio aún no leyó el .env
    assert starting.state == "connecting" and ("chat.reload", {}) not in calls.calls
    missing, calls, _d, _s = view(state="unconfigured", detail="Faltan: CHAT_EMAIL")
    assert "CHAT_EMAIL" in missing.status()[0] and ("chat.reload", {}) in calls.calls


def test_it_paints_in_every_state(tmp_path):
    path = tmp_path / "a.png"
    QImage(4, 4, QImage.Format_RGB32).save(str(path))
    messages = [msg(1, att(1, "a.png", local_path=str(path), kept=1)), msg(2, att(2, "b.png"), status="pending"),
                msg(3, att(3, "c.png", kept=2), cloud=0)]
    for state in ("online", "offline", "unconfigured", "auth_error", "connecting"):
        server, _core, desk, _ = view(messages, state)
        module(server, "images")
        server.choose("a1")
        server.model.hover = "video"
        server._dragging = state == "offline"
        assert not desk.grab().isNull()
        module(server, "video")  # una categoría vacía
        assert not desk.grab().isNull()


def test_video_on_the_desktop_is_painted_without_its_own_window():
    pane = preview.PreviewPane(THEME, native_video=False)
    media = pane.media()
    assert isinstance(media.video, preview._FrameVideo) and media.player.videoSink() is media.video.sink
    media.video.image = QImage(16, 9, QImage.Format_RGB32)
    media.video.resize(160, 90)
    assert not media.video.grab().isNull()
    pane.stop()
    assert media.video.image.isNull()
