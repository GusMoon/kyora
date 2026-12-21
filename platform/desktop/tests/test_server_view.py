"""El panel del Server en el escritorio: una categoría siempre abierta, elegir un archivo (el holograma del reactor pasa a ser él),
sus acciones, Limpiar, soltar y pegar para enviar, y apagarlo con su sección (Qt fuera de pantalla)."""
from datetime import date
from pathlib import Path

import pytest
from PySide6.QtCore import QEvent, QMimeData, QPointF, QRect, Qt, QUrl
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
from kyora.ui import deskGrid, hudscreen, serverView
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


def view(messages=(), state="online", detail="", front=False):
    """Un escritorio con su panel del Server, como lo arma la interfaz."""
    core = Core(messages, state, detail)
    desk = hudscreen.HudScreen(THEME, Screen(), lambda action, **k: core.calls.append((action, k)),
                               wallpaper_path=lambda: "")
    sight = {"front": front, "looks": []}
    server = serverView.ServerView(THEME, desk, core, in_sight=lambda: sight["front"],
                                   step_back=lambda: core.calls.append(("step_back", {})))
    server._run = lambda job: job()  # sin hilos
    server.looked.connect(lambda focus, pinned: sight["looks"].append((focus, pinned)))
    desk.attach_side(server)
    desk.resize(*SIZE)
    server.refresh_data()
    server.pixmap()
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


def names(server):
    return [a["file_name"] for _m, a in server.rows()]


def press(server, name):
    """Un clic en lo que el panel apuntó como `name`."""
    server.pixmap()
    click(server, next(rect for rect, key in server.hits if key == name).center())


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
    assert serverView.when_text("2026-10-30T10:00:00Z", today=date(2027, 1, 2)).endswith("2026")
    assert serverView.usage_text(None, 1) == "" and "/" in serverView.usage_text(312_000_000, 1_000_000_000)
    assert serverView.device_name("movil") == "Móvil" and serverView.device_name("pc") == "PC"
    sent = msg(1)
    assert serverView.place_text(sent, sent["attachments"][0], None) == "SOLO NUBE"
    assert serverView.place_text(sent, sent["attachments"][0], "C:/x") == "NUBE + PC"
    assert serverView.place_text(msg(2, cloud=0), msg(2)["attachments"][0], "C:/x") == "SOLO PC"
    assert serverView.place_text(msg(3, status="pending"), msg(3)["attachments"][0], None) == "EN ESPERA"
    assert serverView.place_text(msg(4, status="pending", error="x"), msg(4)["attachments"][0], None) == "ERROR"


def test_the_hologram_takes_the_wallpaper_hue_and_always_shows_on_the_dark_background():
    for accent in ("#c78b6a", "#1f3a93", "#5a0f0f", "#35d4ff"):
        tone = hologram_tone(accent)
        assert contrast(tone, THEME.frame) >= 7.0
        assert THEME.with_accent(accent).holo == tone
    red, green, blue = (int(hologram_tone("#c78b6a")[i:i + 2], 16) for i in (1, 3, 5))
    assert red > green > blue  # el mismo matiz cálido del fondo
    assert hologram_tone("#9a9a9c") == HOLO_GRAY  # un fondo sin color: blanco frío


# ---------- parte del fondo ----------

def test_it_is_a_panel_of_the_left_column_never_a_window():
    server, core, desk, _ = view([msg(1, att(1, "a.zip", "application/zip")), msg(2, att(2, "b.png"))])
    assert server.parentWidget() is desk and not server.isWindow()
    assert server.geometry() == deskGrid.grid(*SIZE).server.toAlignedRect()
    assert server.category == "images" and names(server) == ["b.png"] and server.usage == 120_000_000
    assert core.sent("chat.fetch_attachment") == [] and not desk.grab().isNull()


def test_everything_it_draws_fits_inside_at_every_size():
    long = [msg(i, att(i, f"foto {i}.png")) for i in range(1, 30)]
    server, _core, desk, _ = view(long)
    for size in ((1366, 768), (1536, 864), (1920, 1080), (2560, 1440)):
        desk.resize(*size)
        for chosen in ("", "a29"):
            server.selected = chosen
            server.refresh()
            server.pixmap()
            full = server.rect().adjusted(-1, -1, 1, 1)
            assert all(full.contains(rect.toAlignedRect()) for rect, _key in server.hits), size
            buttons = [rect for rect, key in server.hits if key.startswith(("do:", "tool:"))]
            assert len(buttons) == (5 if chosen else 4)
            assert all(a.intersected(b).isEmpty() for i, a in enumerate(buttons) for b in buttons[i + 1:])


# ---------- elegir ----------

def test_a_category_lists_its_files_and_puts_its_hologram():
    server, _core, _desk, sight = view([msg(1, att(1, "a.zip", "application/zip")), msg(2, att(2, "b.zip", "application/zip")),
                                        msg(3, att(3, "c.png"))])
    press(server, "tab:docs")
    assert server.category == "docs" and names(server) == ["b.zip", "a.zip"] and server.selected == ""
    focus, pinned = sight["looks"][-1]
    assert focus.kind == "docs" and "2 archivos" in focus.lines[0] and not pinned
    press(server, "tab:docs")
    assert server.category == "docs"
    server.choose_category("nada")
    assert server.category == "docs"


def test_a_photo_that_is_here_becomes_the_hologram_and_a_double_click_opens_it(tmp_path):
    path = tmp_path / "a.png"
    QImage(4, 4, QImage.Format_RGB32).save(str(path))
    server, core, _desk, sight = view([msg(1, att(1, "a.png", local_path=str(path), kept=1))])
    press(server, "row:0")
    focus, pinned = sight["looks"][-1]
    assert server.selected == "a1" and pinned and focus.photo == str(path) and focus.title == "a.png"
    server.pixmap()
    spot = next(rect for rect, key in server.hits if key == "row:0").center()
    mouse(server, spot, QEvent.MouseButtonDblClick)
    assert core.sent("chat.fetch_attachment")[-1]["open"] is True


def test_a_click_on_a_file_is_not_the_desktops_and_one_in_the_void_lets_go_of_it():
    server, _core, desk, sight = view([msg(1, att(1, "a.png"))])
    cleared = []
    desk.empty_clicked.connect(lambda: cleared.append(True))
    press(server, "row:0")
    assert cleared == [] and server.selected == "a1"
    assert server.clear_selection() and server.selected == "" and sight["looks"][-1] == (None, False)
    assert not server.clear_selection()


def test_the_keys_work_with_the_desktop_in_front_and_escape_first_lets_go_of_the_file():
    server, core, desk, _ = view([msg(1, att(1, "a.png")), msg(2, att(2, "b.png"))])
    desk.show_desktop()
    desk.bring_front()
    key(desk, Qt.Key_Down)
    assert server.selected == "a2"  # (el más nuevo primero)
    key(desk, Qt.Key_Down)
    key(desk, Qt.Key_Up)
    assert server.selected == "a2"
    key(desk, Qt.Key_Escape)
    assert server.selected == "" and desk.front
    key(desk, Qt.Key_Tab)
    assert server.category == "audio"
    key(desk, Qt.Key_Escape)
    assert not desk.front
    server.set_on(False)  # apagado con su sección: sus teclas no hacen nada
    asked = len(core.calls)
    assert not server.handle_key(QKeyEvent(QEvent.KeyPress, Qt.Key_Tab, Qt.NoModifier)) and len(core.calls) == asked
    assert not server.acceptDrops() and not server.grab().isNull()
    desk.hide()


# ---------- lo que llega ----------

def test_events_add_replace_and_remove_files_and_update_usage_and_connection():
    server, core, _desk, _ = view([msg(1, att(1, "a.png"))])
    server.on_event({"kind": "message", "message": msg(2, att(2, "b.png")), "incoming": True})
    assert names(server) == ["b.png", "a.png"]
    server.on_event({"kind": "status", "id": "m2", "message": msg(2, att(2, "c.png"))})
    assert names(server)[0] == "c.png"
    server.on_event({"kind": "deleted", "id": "m1"})
    assert names(server) == ["c.png"]
    server.on_event({"kind": "usage", "bytes": 5, "limit": 10})
    server.on_event({"kind": "connection", "state": "offline"})
    assert server.usage == 5 and "al volver" in server.status()[0]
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


def test_a_photo_in_the_cloud_is_fetched_when_chosen_and_becomes_the_hologram_when_it_arrives(tmp_path):
    server, core, _desk, sight = view([msg(1, att(1, "a.png"))])
    assert core.sent("chat.fetch_attachment") == []
    server.choose("a1")
    assert core.sent("chat.fetch_attachment")[-1] == {"message_id": "m1", "attachment_id": "a1"}
    path = tmp_path / "a.png"
    QImage(4, 4, QImage.Format_RGB32).save(str(path))
    server.on_event({"kind": "attachment", "message_id": "m1", "attachment_id": "a1", "path": str(path), "open": False})
    assert sight["looks"][-1][0].photo == str(path)


# ---------- acciones ----------

def test_actions_open_reveal_copy_and_the_dangerous_ones_need_a_second_press(tmp_path):
    path = tmp_path / "a.png"
    QImage(4, 4, QImage.Format_RGB32).save(str(path))
    server, core, desk, _ = view([msg(1, att(1, "a.png", local_path=str(path), kept=1))])
    server.choose("a1")
    desk.show_desktop()

    press(server, "do:open")
    assert core.sent("chat.fetch_attachment")[-1]["open"] is True
    press(server, "do:reveal")
    assert core.sent("chat.reveal") == [{"message_id": "m1", "attachment_id": "a1"}]
    press(server, "do:copy")
    assert QApplication.clipboard().mimeData().urls()[0].toLocalFile() == str(path).replace("\\", "/")
    press(server, "do:cloud")
    assert core.sent("chat.remove_cloud") == [] and server._armed == ("cloud", "a1")
    press(server, "do:cloud")
    assert core.sent("chat.remove_cloud") == [{"id": "m1"}]
    key(desk, Qt.Key_Delete)
    assert core.sent("chat.delete") == []
    key(desk, Qt.Key_Delete)
    assert core.sent("chat.delete") == [{"id": "m1"}]
    server.act("delete")
    press(server, "do:cancel")
    assert server._armed is None and len(core.sent("chat.delete")) == 1
    desk.hide()


def test_clean_says_how_much_first_and_frees_it_on_the_second_press(tmp_path):
    path = tmp_path / "a.png"
    path.write_bytes(b"x")
    server, core, _desk, _ = view([msg(1, att(1, "a.png", size=10, local_path=str(path), kept=1)), msg(2)])

    press(server, "tool:clean")
    assert core.sent("chat.clean") == [] and "1 archivo " in server._note and server._warn
    press(server, "tool:clean")
    assert core.sent("chat.clean") == [{"category": "images"}] and "2 archivos" in server._note
    server.choose_category("docs")
    press(server, "tool:clean")
    assert len(core.sent("chat.clean")) == 1 and "nada que limpiar" in server._note


def test_dropping_on_the_panel_sends_at_once(tmp_path):
    server, core, _desk, _ = view()
    video = tmp_path / "clip.mp4"
    video.write_bytes(b"v")
    folder = tmp_path / "fotos"
    folder.mkdir()
    mime = urls(video, folder, tmp_path / "no-existe")
    assert drag(server, QPointF(40, 300), mime) and not server._dragging
    assert [Path(p) for p in core.sent("chat.send")[-1]["paths"]] == [video, folder]


def test_paste_sends_copied_files_and_screenshots_but_never_text(tmp_path):
    server, core, _desk, _ = view()
    doc = tmp_path / "a.pdf"
    doc.write_bytes(b"%PDF")
    QApplication.clipboard().setText("un texto")
    press(server, "tool:paste")
    assert core.sent("chat.send") == [] and "solo se envían archivos" in server._note
    QApplication.clipboard().setMimeData(urls(doc))
    server.handle_key(QKeyEvent(QEvent.KeyPress, Qt.Key_V, Qt.ControlModifier))
    assert [Path(p) for p in core.sent("chat.send")[-1]["paths"]] == [doc]
    image = QImage(8, 8, QImage.Format_RGB32)
    image.fill(Qt.red)
    QApplication.clipboard().setImage(image)
    press(server, "tool:paste")
    shot = Path(core.sent("chat.send")[-1]["paths"][0])
    assert shot.suffix == ".png" and shot.is_file()


def test_the_file_dialog_opens_after_the_desktop_steps_back(monkeypatch, tmp_path):
    server, core, _desk, _ = view()
    chosen = tmp_path / "a.zip"
    chosen.write_bytes(b"z")

    def dialog(parent, *_args):
        assert parent is None and core.calls[-1][0] == "step_back"
        return [str(chosen)], ""

    monkeypatch.setattr(serverView.QFileDialog, "getOpenFileNames", dialog)
    press(server, "tool:send")
    assert core.sent("chat.send") == [{"paths": [str(chosen)]}]


def test_a_refused_file_says_why():
    server, core, _desk, _ = view()
    core.fail = "«x» pesa 80 MB; el máximo es 50 MB"
    server.send(["C:/x"])
    assert server._warn and "50 MB" in server._note


# ---------- mostrar y ocultar ----------

def test_there_is_no_setting_to_keep_it_open():
    assert "server_desktop" not in config.DEFAULTS and "server_desktop" not in core_app.OPTIONS


def test_the_status_says_why_and_showing_it_again_retries_a_wrong_password():
    server, core, _desk, _ = view(state="auth_error")
    server.wake()  # Ctrl+Shift+C: quizá ya se corrigió la contraseña
    assert ("chat.reload", {}) in core.calls and core.sent("chat.refresh")
    text, tone = server.status()
    assert "CHAT_PASSWORD" in text and "Ctrl+Shift+C" in text and tone == "warn"
    server.on_event({"kind": "connection", "state": "offline", "detail": "Falta crear la base de datos"})
    assert server.status()[0] == "Falta crear la base de datos"
    server.on_event({"kind": "connection", "state": "offline", "detail": serverView.NO_NETWORK})
    assert server.status()[0] == "Los archivos saldrán al volver"
    online, calls, _d, _s = view()
    online.wake()
    assert ("chat.reload", {}) not in calls.calls
    starting, _calls, _d, _s = view(state="unconfigured")  # el servicio aún no leyó el .env
    assert starting.state == "connecting"
    missing, _calls, _d, _s = view(state="unconfigured", detail="Faltan: CHAT_EMAIL")
    assert "CHAT_EMAIL" in missing.status()[0]


def test_it_paints_in_every_state(tmp_path):
    path = tmp_path / "a.png"
    QImage(4, 4, QImage.Format_RGB32).save(str(path))
    messages = [msg(1, att(1, "a.png", local_path=str(path), kept=1)), msg(2, att(2, "b.png"), status="pending"),
                msg(3, att(3, "c.png", kept=2), cloud=0)]
    for state in ("online", "offline", "unconfigured", "auth_error", "connecting"):
        server, _core, desk, _ = view(messages, state)
        server.choose("a1")
        server._set_dragging(state == "offline")
        assert not desk.grab().isNull()
        server.choose_category("video")  # una categoría vacía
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
