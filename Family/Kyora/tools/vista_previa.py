"""Guarda en PNG cada pantalla de Kyora con datos de ejemplo, para revisar el diseño.

No arranca el núcleo, no toca Windows ni abre ventanas: arma cada pieza con un núcleo falso y la pinta en una imagen,
sobre un fondo de pantalla inventado.

    .venv\\Scripts\\python.exe tools\\vista_previa.py --out C:\\una\\carpeta [--scale 1.25] [--accent "#35d4ff"]
    [--size 1920x1080] [--only escritorio,ventanas,buscador]
"""
import argparse
import os
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))


def arguments():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", default=str(Path(tempfile.gettempdir()) / "kyora_vista"))
    parser.add_argument("--scale", type=float, default=1.0)
    parser.add_argument("--accent", default="#e3b25a")
    parser.add_argument("--only", default="", help="superficies separadas por comas")
    parser.add_argument("--size", default="1366x768", help="tamaño de la pantalla inventada")
    parser.add_argument("--hue", type=int, default=205, help="tono del fondo inventado (0 a 359)")
    return parser.parse_args()


ARGS = arguments()
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")  # ninguna ventana sale en la pantalla de verdad
os.environ["QT_ENABLE_HIGHDPI_SCALING"] = "0"
os.environ["QT_SCALE_FACTOR"] = str(ARGS.scale)

from PySide6.QtCore import QElapsedTimer, QPoint, QPointF, QRect, QRectF, Qt
from PySide6.QtGui import QColor, QImage, QLinearGradient, QPainter, QPixmap, QRegion
from PySide6.QtWidgets import QApplication, QWidget

app = QApplication.instance() or QApplication([])

from kyora.config import DEFAULTS
from kyora.core.commands import config_data
from kyora.ui import app as ui_app
from kyora.ui.explorer import file_icons
from kyora.ui.theme import THEME
from kyora.ui.win import ScreenMap

OUT = Path(ARGS.out)
THEMED = THEME.with_palette({"accent": ARGS.accent})


def settle(ms=500):
    """Deja que acaben las animaciones."""
    clock = QElapsedTimer()
    clock.start()
    while clock.elapsed() < ms:
        app.processEvents()


def wallpaper_image(width, height, hue=215):
    """Un fondo inventado, con zonas claras y oscuras para juzgar los bordes de las piezas."""
    image = QImage(width, height, QImage.Format_RGB32)
    p = QPainter(image)
    sky = QLinearGradient(0, 0, 0, height)
    sky.setColorAt(0, QColor.fromHsv(hue, 60, 190))
    sky.setColorAt(1, QColor.fromHsv(hue, 90, 70))
    p.fillRect(image.rect(), sky)
    p.setPen(Qt.NoPen)
    p.setBrush(QColor(255, 255, 255, 34))
    for i in range(7):
        side = min(width, height) * (0.2 + 0.09 * i)
        p.drawEllipse(QPointF(width * (i / 6), height * (0.75 - 0.08 * (i % 3))), side / 2, side / 2)
    p.end()
    return image


def save(widget, name):
    app.processEvents()
    dpr = widget.devicePixelRatioF()
    image = QImage(widget.size() * dpr, QImage.Format_ARGB32_Premultiplied)
    image.setDevicePixelRatio(dpr)
    p = QPainter(image)
    p.drawImage(QRectF(0, 0, widget.width(), widget.height()), wallpaper_image(widget.width(), widget.height()))
    p.end()
    widget.render(image, QPoint(), QRegion(), QWidget.DrawChildren)
    path = OUT / f"{name}.png"
    image.save(str(path))
    print(path)


# ---------------------------------------------------------------- datos de ejemplo

DEVICES = {"cpu": 34, "ram": 62, "ram_used": 10_100_000_000, "ram_total": 16_900_000_000, "disk": 93, "battery": 83,
           "plugged": False, "volume": 45, "muted": False, "brightness": 70,
           "history": {"cpu": [20, 31, 25, 48, 40, 34], "ram": [58, 59, 61, 60, 62, 62]}}
WEATHER = {"icon": "sun", "temp": 28, "text": "Despejado", "place": "Mérida",
           "hours": [{"hour": f"{h:02d}", "temp": 27 + h % 4, "icon": "sun" if h < 19 else "cloud"}
                     for h in range(15, 23)]}
WIFI = {"available": True, "connected": True, "ssid": "Casa 5G", "signal": 78}
NETWORKS = [{"ssid": n, "signal": s, "secured": sec, "has_profile": known, "connected": on, "supported": True}
            for n, s, sec, known, on in (("Casa 5G", 78, True, True, True), ("Casa", 61, True, True, False),
                                         ("Vecino_2G", 40, True, False, False), ("Cafetería", 22, False, False, False))]
BLUETOOTH = {"on": True, "available": True,
             "devices": [{"name": "Audífonos", "connected": True}, {"name": "Mouse inalámbrico", "connected": False}]}


def task(i, name, status, **extra):
    return {"id": i, "name": name, "status": status, "due": None, "description": "", "subtasks": 0,
            "subtasks_done": 0, "tags": [], **extra}


TAGS = [{"id": 1, "name": "Kyora", "color": "#5b8def"}, {"id": 2, "name": "Casa", "color": "#58c47e"}]
TASKS = {
    "pending": [task(1, "Rediseñar la interfaz de Kyora", "pending", subtasks=5, subtasks_done=2, tags=TAGS[:1],
                     due="2026-12-01 18:00"), task(2, "Revisar la limpieza de Supabase", "pending")],
    "doing": [task(3, "Probar el panel rápido", "doing", subtasks=3, subtasks_done=1, tags=TAGS)],
    "review": [task(4, "Capturas para revisar", "review")],
    "done": [task(5, "Crear el archivo .env", "done", subtasks=2, subtasks_done=2)],
}
DETAIL = {"id": 1, "name": "Rediseñar la interfaz de Kyora", "status": "doing", "due": "2026-12-01 18:00",
          "description": "Estilo sci-fi limpio, con cuadrícula y puntitos en el fondo.\nLos colores siguen al fondo.",
          "created": "2026-11-26T10:00", "tags": TAGS,
          "children": [{"id": 11, "name": "Fondo de cuadrícula", "status": "done", "description": "", "children": []},
                       {"id": 12, "name": "Medidores circulares", "status": "done", "description": "", "children": []},
                       {"id": 13, "name": "Letra nueva", "status": "pending", "description": "15 y 12 px",
                        "children": []}]}
NOTES = [{"id": "n1", "title": "Ideas para el panel", "markdown": True, "created": "2026-11-20 09:23",
          "text": "## Panel rápido\n\nReloj de esfera y **medidores**.\n\n- CPU\n- RAM\n- Disco\n\n> Solo datos reales."},
         {"id": "n2", "title": "Compras", "markdown": True, "created": "2026-11-19 19:00", "text": "Café y fruta."}]


def message(n, body, device, status="sent", attachments=()):
    stamp = f"2026-11-26T14:{n:02d}:00Z"
    return {"id": f"m{n}", "conversation_id": "c", "device": device, "kind": "text", "body": body, "status": status,
            "sent_at": stamp, "created_at": stamp, "deleted": False, "error": None, "attempts": 0,
            "attachments": list(attachments)}


MESSAGES = [message(1, "¿Ya quedó el archivo de configuración?", "movil"),
            message(2, "Sí, faltan las llaves. Te mando el documento.", "pc"),
            message(3, "", "pc", attachments=[{"id": "a1", "file_name": "informe.pdf", "mime_type": "application/pdf",
                                               "size_bytes": 482_133, "width": None, "height": None,
                                               "storage_path": "u/c/m/informe.pdf", "local_path": None}]),
            message(4, "Perfecto, lo reviso en la noche.", "movil"),
            message(5, "Sin conexión todavía", "pc", status="pending")]


def call(action, **payload):
    data = {
        "tasks.list": TASKS.get(payload.get("status"), []), "tasks.get": DETAIL, "tags.list": TAGS,
        "notes.list": [dict(n) for n in NOTES],
        "chat.history": {"messages": MESSAGES, "state": "online", "detail": "", "device": "pc", "missing": []},
    }.get(action)
    return {"ok": True, "data": data}


def nothing(*_, **__):
    return None


def sample_wallpapers():
    folder = OUT / "_fondos"
    folder.mkdir(parents=True, exist_ok=True)
    paths = []
    for i, hue in enumerate((215, 20, 120, 280, 45)):
        path = folder / f"fondo_{i}.png"
        wallpaper_image(640, 360, hue).save(str(path))
        paths.append(str(path))
    return paths


def page_data():
    data = config_data(DEFAULTS["hotkeys"])
    rows = [{"keys": Path(p).name, "text": p, "action": "wallpaper.set", "payload": {"path": p}, "current": i == 0}
            for i, p in enumerate(sample_wallpapers())]
    data["wallpapers"] = [{"title": "Imágenes\\wallpapers", "info": str(OUT / "_fondos"), "rows": rows}]
    data["options"] = [{"title": "Rendimiento", "info": "Para equipos con poca RAM; se aplica al momento.", "rows": [
        {"keys": "Modo ligero", "option": "light_mode", "value": True,
         "text": "Sin deslizamiento al cambiar de escritorio ni borde luminoso en las ventanas."}]}]
    data["web"] = {"shortcuts": [{"name": "Correo", "url": "https://correo.example"},
                                 {"name": "Repositorio", "url": "https://git.example/kyora"}],
                   "browser": sys.executable, "chosen": "", "default": sys.executable, "browsers": []}
    return data


# ---------------------------------------------------------------- las superficies

def desktop(screen, per_desktop=(4, 2, 3)):
    """El escritorio de Kyora con datos de ejemplo: `per_desktop` apps en cada escritorio."""
    from kyora.ui.hudscreen import HudScreen

    wall = OUT / "_fondos" / "escritorio.png"
    wall.parent.mkdir(parents=True, exist_ok=True)
    wallpaper_image(1920, 1080, ARGS.hue).save(str(wall))
    desk = HudScreen(THEMED, screen, nothing, wallpaper_path=lambda: str(wall))
    desk.resize(screen.geometry.size())
    desk.on_devices(dict(DEVICES))
    desk.on_weather(dict(WEATHER))
    names = ("Visual Studio Code", "Navegador", "Explorador", "Terminal", "Spotify", "Calculadora", "Correo")
    apps = [{"hwnd": 100 * d + i + 1, "app": names[(d * 4 + i) % len(names)], "title": "Ventana",
             "exe": sys.executable, "index": d} for d, count in enumerate(per_desktop) for i in range(count)]
    active = min(1, len(per_desktop) - 1)
    visible = [{"hwnd": a["hwnd"]} for a in apps if a["index"] == active][:2]
    desk.on_state({"desktops": [{}] * len(per_desktop), "active": active, "apps": apps, "visible": visible})
    return desk


def desktop_screen(screen):
    desk = desktop(screen)
    save(desk, "escritorio")
    desk._hover = "win:101"
    save(desk, "escritorio_cursor")
    desk._hover, desk.shown = None, 0.35
    save(desk, "escritorio_holograma")
    save(desktop(screen, (2, 0, 1, 3, 0, 1)), "escritorio_seis")
    empty = desktop(screen, (0,))
    empty.on_devices({})
    empty.on_weather({"error": "Sin conexión"})
    save(empty, "escritorio_sin_datos")


def scene(screen, popup, name, dim=True):
    """Una ventana emergente en su sitio, sobre el escritorio de Kyora oscurecido."""
    app.processEvents()
    desk = desktop(screen)
    dpr = desk.devicePixelRatioF()
    image = QImage(desk.size() * dpr, QImage.Format_ARGB32_Premultiplied)
    image.setDevicePixelRatio(dpr)
    desk.render(image, QPoint(), QRegion(), QWidget.DrawChildren)
    if dim:
        p = QPainter(image)
        p.fillRect(QRectF(0, 0, desk.width(), desk.height()), QColor(0, 0, 0, round(255 * THEMED.scrim_alpha)))
        p.end()
    popup.render(image, popup.pos() - screen.geometry.topLeft(), QRegion(), QWidget.DrawChildren)
    path = OUT / f"{name}.png"
    image.save(str(path))
    print(path)


def popups(screen):
    from kyora.ui.desknotice import DesktopNotice
    from kyora.ui.popcard import CardWindow

    card = CardWindow(THEMED, screen, nothing, page_data)

    def page(name, fill=None):
        card.show_page(name)
        if fill is not None:
            fill()
        settle(100)
        card.holo.settle()
        scene(screen, card, f"ventana_{name}")

    def wifi():
        card.wifi.on_state({"wifi": WIFI})
        card.wifi.on_result({"kind": "networks", "networks": NETWORKS})

    page("wifi", wifi)
    page("bluetooth", lambda: card.bluetooth.on_result(BLUETOOTH))
    page("clock")
    page("config")

    def music():
        card.music.on_result({"kind": "ffmpeg", "available": True})
        card.music.on_result({"kind": "playlists", "playlists": [
            {"id": "p1", "title": "Para trabajar", "count": 24}, {"id": "p2", "title": "Favoritas", "count": 112},
            {"id": "p3", "title": "Instrumental", "count": 8}]})

    page("music", music)
    notice = DesktopNotice(THEMED, screen)
    notice.peek([{"index": i, "active": i == 2} for i in range(4)])
    notice.follow(1.0)
    notice.holo.settle()
    scene(screen, notice, "aviso_escritorios", dim=False)


def search(screen):
    from kyora.ui import search as search_module

    roots = [{"kind": "path", "id": str(ROOT), "name": "Kyora", "is_dir": True, "detail": ""}]

    def children(path):
        entries = sorted(Path(path).iterdir(), key=lambda e: (e.is_file(), e.name.lower()))[:12]
        return [{"kind": "path", "id": str(e), "name": e.name, "is_dir": e.is_dir(), "detail": ""} for e in entries]

    popout = search_module.SearchPopout(THEMED, screen, query=lambda text, mode="": {"results": [], "indexing": False},
                                        launch=nothing, close=nothing, call=call, children=children)
    popout.opened = True
    popout._progress = 1.0
    popout._fade.setEnabled(False)  # con el efecto de opacidad, render() pinta el campo desplazado
    popout.edit.show()

    def show(mode, height, name):
        popout._show(mode, height)
        popout._apply_fade()
        settle(700)
        popout._layout()
        scene(screen, popout, name)

    def row(kind, name, detail="", **extra):
        return {"kind": kind, "id": name, "name": name, "detail": detail, "exe": "", "hwnd": 0, **extra}

    popout.list.set_results([row("window", "Visual Studio Code", "kyora — theme.py"), row("app", "Navegador", "Aplicación"),
                             row("app", "Calculadora", "Aplicación"),
                             row("path", "Documentos", "C:\\Usuarios\\yo", is_dir=True),
                             row("path", "informe.pdf", "C:\\Usuarios\\yo\\Documentos")])
    show("list", min(popout.list.wanted_height(), popout._max_list), "buscador_lista")
    popout.tree.set_roots(roots, expand=True)
    show("tree", popout.tree.wanted_height(), "buscador_arbol")
    popout._preview({"kind": "path", "id": str(ROOT / "pytest.ini"), "name": "pytest.ini"})
    settle(500)
    popout._layout()
    scene(screen, popout, "buscador_vista_previa")
    popout._hide_preview()
    popout.carousel.set_images(sample_wallpapers(), sample_wallpapers()[1])
    from kyora.ui.wallpapers import HEIGHT

    show("wallpapers", HEIGHT, "buscador_fondos")
    popout.carousel.stop()
    popout.kanban.reload()
    show("kanban", search_module.BOARD_H, "tareas_kanban")
    popout.detail.show_task(1)
    show("task", search_module.TASK_H, "tareas_detalle")
    popout._show("notes", search_module.BOARD_H)
    popout.notes.open()
    show("notes", search_module.BOARD_H, "notas")
    popout._show("chat", search_module.BOARD_H)
    popout.chat.open()
    show("chat", search_module.BOARD_H, "chat")


def switcher(screen):
    from kyora.ui.switcher import WaitingStack

    stack = WaitingStack(THEMED, screen, items=list, thumb=lambda hwnd: None, invoke=nothing)
    stack.resize(820, 560)
    stack.items = [{"hwnd": i, "name": f"Aplicación {i}", "title": "", "exe": sys.executable, "current": i == 0}
                   for i in range(4)]
    stack.selected, stack._pos, stack.opened = 1, 1.0, True
    save(stack, "selector_ventanas")


def drops(screen):
    from kyora.ui.dropzones import DropZones

    zones = DropZones(THEMED, screen)
    zones.resize(960, 560)
    quads = [(0, 0, 480, 560), (480, 0, 960, 560), (0, 0, 960, 280), (0, 280, 960, 560)]
    zones._zones = {"quads": [tuple(screen.to_physical(v) for v in q) for q in quads], "hover": 1,
                    "result": tuple(screen.to_physical(v) for v in quads[1])}
    save(zones, "zonas_arrastre")


def power(screen):
    from kyora.ui.powerscreen import TILES_H, TILES_W, PowerScreen

    screen_widget = PowerScreen(THEMED, screen, nothing)
    screen_widget.resize(960, 540)
    screen_widget.tiles.move((960 - TILES_W) // 2, (540 - TILES_H) // 2)
    save(screen_widget, "apagar")


def wallpapers(screen):
    from kyora.ui.wallpaper_mode import STRIP_BOTTOM, STRIP_H, WallpaperMode

    mode = WallpaperMode(THEMED, screen, nothing, nothing)
    mode.resize(1100, 620)
    paths = sample_wallpapers()
    mode.strip.set_images(paths, paths[1])
    mode.strip.setGeometry(0, 620 - STRIP_H - STRIP_BOTTOM, 1100, STRIP_H)
    mode._now = QPixmap.fromImage(wallpaper_image(1100, 620, 20))
    settle(900)
    save(mode, "modo_fondos")
    mode.strip.stop()


SURFACES = {"escritorio": desktop_screen, "ventanas": popups, "buscador": search, "selector": switcher,
            "zonas": drops, "apagar": power, "fondos": wallpapers}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    try:
        from kyora.ui import fonts
    except ImportError:
        pass
    else:
        fonts.ensure()
        app.setFont(fonts.text(THEMED))
    app.setStyleSheet(ui_app._app_style(THEMED))
    file_icons.shared().set_color(THEMED.second)
    screen = ScreenMap(app.primaryScreen())
    screen.geometry = QRect(0, 0, *(int(v) for v in ARGS.size.split("x")))
    wanted = [n for n in ARGS.only.split(",") if n] or list(SURFACES)
    for name in wanted:
        SURFACES[name](screen)


if __name__ == "__main__":
    main()
    sys.stdout.flush()
    os._exit(0)  # los hilos de miniaturas y vista previa no deben retener el proceso
