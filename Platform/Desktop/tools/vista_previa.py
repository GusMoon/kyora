"""Guarda en PNG cada pantalla de Kyora con datos de ejemplo, para revisar el diseño.

No arranca el núcleo, no toca Windows ni abre ventanas: arma cada pieza con un núcleo falso y la pinta en una imagen,
sobre un fondo de pantalla inventado.

    .venv\\Scripts\\python.exe tools\\vista_previa.py --out C:\\una\\carpeta [--scale 1.25] [--accent "#35d4ff"]
    [--size 1920x1080] [--style hud|wallpaper] [--level 0..3] [--only escritorio,niveles,carpetas,server,ventanas,buscador]
"""
import argparse
import os
import sys
import tempfile
from dataclasses import replace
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
    parser.add_argument("--style", default="hud", help="fondo del escritorio: hud o wallpaper")
    parser.add_argument("--level", type=int, default=-1, help="solo ese nivel de la torre (0 el de abajo); sin él, los cuatro")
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
THEMED = replace(THEME, desk_style=ARGS.style).for_desk({"accent": ARGS.accent})  # con «hud», el acento es fijo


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

DEVICES = {"cpu": 34, "ram": 62, "ram_used": 10_100_000_000, "ram_total": 16_900_000_000, "disk": 93,
           "disk_used": 443_000_000_000, "disk_total": 476_000_000_000, "battery": 83,
           "plugged": False, "volume": 45, "muted": False, "brightness": 70,
           "history": {"cpu": [20 + (k * 37) % 35 for k in range(60)], "ram": [58 + (k * 7) % 6 for k in range(60)]}}
PLAYLISTS = [{"id": f"PL{i}", "title": t, "count": c} for i, (t, c) in enumerate(
    (("Videos que me gustan", 412), ("Para programar", 86), ("Rock en español", 140), ("Lo-fi de noche", 58),
     ("Gimnasio", 73), ("Viaje 2026", 34), ("Clásicos", 120)))]
SONGS = [{"id": f"v{i}", "title": t, "duration": d, "state": "pending"} for i, (t, d) in enumerate(
    (("Back in Black", 255), ("Thunderstruck", 292), ("Highway to Hell", 208), ("Shoot to Thrill", 317),
     ("Iron Man", 356), ("Should I Stay or Should I Go", 188)))]
WEATHER = {"icon": "sun", "temp": 28, "text": "Despejado", "place": "Mérida, México", "lat": 20.9674, "lon": -89.5926,
           "hours": [{"hour": f"{h:02d}", "temp": 27 + h % 4, "icon": "sun" if h < 19 else "cloud"}
                     for h in range(15, 23)]}
WIFI = {"available": True, "connected": True, "ssid": "Casa 5G", "signal": 78}
NETWORKS = [{"ssid": n, "signal": s, "secured": sec, "has_profile": known, "connected": on, "supported": True}
            for n, s, sec, known, on in (("Casa 5G", 78, True, True, True), ("Casa", 61, True, True, False),
                                         ("Vecino_2G", 40, True, False, False), ("Cafetería", 22, False, False, False))]
BLUETOOTH = {"on": True, "available": True,
             "devices": [{"name": "Audífonos", "connected": True}, {"name": "Mouse inalámbrico", "connected": False}]}


NOTES = [{"id": "n1", "title": "Ideas para el panel", "markdown": True, "created": "2026-11-20 09:23",
          "text": "## Panel rápido\n\nReloj de esfera y **medidores**.\n\n- CPU\n- RAM\n- Disco\n\n> Solo datos reales."},
         {"id": "n2", "title": "Compras", "markdown": True, "created": "2026-11-19 19:00", "text": "Café y fruta."}]


def message(n, name, mime, size, device, status="sent", cloud=1, local=None):
    stamp = f"2026-11-26T14:{n:02d}:00Z"
    return {"id": f"m{n}", "conversation_id": "c", "device": device, "kind": "file", "body": None, "status": status,
            "sent_at": stamp, "created_at": stamp, "deleted": False, "error": None, "attempts": 0, "cloud": cloud,
            "attachments": [{"id": f"a{n}", "file_name": name, "mime_type": mime, "size_bytes": size, "width": None,
                             "height": None, "storage_path": f"u/c/m/{name}", "local_path": local,
                             "kept": 1 if local else 0}]}


def sample_photo():
    """Una foto inventada guardada en disco (la vista previa del Server la lee de ahí)."""
    path = OUT / "_server" / "atardecer.png"
    path.parent.mkdir(parents=True, exist_ok=True)
    wallpaper_image(960, 600, 25).save(str(path))
    return str(path)


MESSAGES = [message(1, "vacaciones.mp4", "video/mp4", 38_400_000, "movil"),
            message(2, "informe.pdf", "application/pdf", 482_133, "pc", cloud=0),
            message(3, "proyecto.zip", "application/zip", 12_900_000, "pc", status="pending"),
            message(4, "notas-de-voz.m4a", "audio/mp4", 2_300_000, "movil"),
            message(5, "captura-2026-11-26.png", "image/png", 860_000, "pc"),
            message(6, "plano-casa.jpg", "image/jpeg", 4_100_000, "movil"),
            message(7, "cancion.mp3", "audio/mpeg", 7_200_000, "pc", cloud=0)]


def call(action, **payload):
    data = {
        "notes.list": [dict(n) for n in NOTES],
        "chat.history": {"messages": MESSAGES, "state": "online", "detail": "", "device": "pc", "missing": [],
                         "usage": 312_000_000, "limit": 1_000_000_000, "folder": "C:\\Users\\yo\\Documents\\Kyora Server"},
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

def desktop(screen):
    """El escritorio de Kyora con datos de ejemplo: el fondo y la hora con la fecha."""
    import datetime

    from kyora.ui.hudscreen import HudScreen

    wall = OUT / "_fondos" / "escritorio.png"
    wall.parent.mkdir(parents=True, exist_ok=True)
    wallpaper_image(1920, 1080, ARGS.hue).save(str(wall))
    desk = HudScreen(THEMED, screen, nothing, wallpaper_path=lambda: str(wall),
                     clock=lambda: datetime.datetime(2026, 11, 30, 18, 42))
    desk.resize(screen.geometry.size())
    return desk


def desk_stage(screen, devices=None, state="online", sections=None):
    """El escritorio con la torre, el panel de carpetas y el Server, como lo arma la interfaz, con datos de ejemplo."""
    import datetime

    from kyora.ui.desk_scene import DeskScene
    from kyora.ui.files_panel import FilesPanel
    from kyora.ui.server_view import ServerView

    devices = devices if devices is not None else [{"device": "movil", "online": True, "age_seconds": 12,
                                                     "info": {"battery": 71}}]
    kept = dict(sections or {})

    def core(action, **payload):
        if action == "chat.devices":
            return {"ok": True, "data": devices}
        if action == "files.roots":
            return {"ok": True, "data": {"roots": FOLDERS, "expanded": ["C:/Users/yo/Documents"]}}
        if action == "config.sections":
            return {"ok": True, "data": kept}
        if action == "config.set_section":
            kept[payload["key"]] = payload["on"]
            return {"ok": True, "data": kept}
        if action == "notes.list":
            return {"ok": True, "data": [{"id": n} for n in range(7)]}
        return call(action, **payload)

    desk = desktop(screen)
    files = FilesPanel(THEMED, desk, lambda: core("files.roots")["data"], folder_children, nothing)
    view = ServerView(THEMED, desk, core, shown=False)
    view._run = lambda job: job()
    scene = DeskScene(THEMED, desk, core, files=files, server=view, run=lambda job: job(), clock=lambda: 1.35)
    desk.attach_server(view)
    desk.attach_layer(files)
    desk.attach_layer(scene)
    scene.now = 1.35
    scene.load_state()
    scene.set_fact("state", state)
    scene.set_fact("now", datetime.datetime(2026, 11, 30, 18, 42))
    scene.set_fact("devices", dict(DEVICES))
    scene.set_fact("weather", dict(WEATHER))
    scene.set_fact("wifi", WIFI.get("ssid", "Casa"))
    scene.set_fact("playing", SONGS[4]["title"])
    scene.set_fact("notes", 7)
    scene.set_fact("roots", len(FOLDERS))
    scene.set_fact("claude_projects", 3)
    scene.set_presence(core("chat.devices"))
    return desk, scene, files, view


def settle_scene(scene):
    """Termina el viaje de abrir o cerrar un nivel sin esperar a la animación."""
    scene._fly.stop()
    scene._swap.stop()
    scene._set_progress(0.0 if scene._closing else (1.0 if scene.level >= 0 else 0.0))
    scene._flown()
    scene._set_swap(1.0)
    settle(100)


FOLDERS = [
    {"kind": "path", "id": "C:/Users/yo/Desktop", "name": "Escritorio", "is_dir": True, "detail": ""},
    {"kind": "path", "id": "C:/Users/yo/Documents", "name": "Documentos", "is_dir": True, "detail": ""},
    {"kind": "path", "id": "C:/Users/yo/Downloads", "name": "Descargas", "is_dir": True, "detail": ""},
    {"kind": "path", "id": "C:/Users/yo/Pictures", "name": "Imágenes", "is_dir": True, "detail": ""},
    {"kind": "path", "id": "C:/Users/yo/Music", "name": "Música", "is_dir": True, "detail": ""},
    {"kind": "path", "id": "::pc", "name": "Equipos", "is_dir": True, "detail": ""},
]


def folder_children(path):
    if path.endswith("Documents"):
        return [{"kind": "path", "id": f"{path}/{name}", "name": name, "is_dir": is_dir, "detail": detail}
                for name, is_dir, detail in (("Kyora", True, ""), ("Facturas", True, ""), ("Universidad", True, ""),
                                             ("plan 2027.docx", False, "38 KB · ayer"),
                                             ("presupuesto.xlsx", False, "112 KB · hoy"),
                                             ("notas.txt", False, "2 KB · 3 dic"))]
    return []


def levels_wanted():
    return [ARGS.level] if ARGS.level >= 0 else [0, 1, 2, 3]


def desktop_screen(screen):
    """El escritorio: la torre sola y, con el cursor encima, cada nivel encendido con su rótulo."""
    desk, scene, _files, _view = desk_stage(screen)
    settle(100)
    save(desk, "escritorio")
    for level in levels_wanted():
        scene.hover_level = level
        scene.update()
        save(desk, f"escritorio_nivel_{level}")
    scene.hover_level = -1


def levels(screen):
    """Cada nivel abierto con cada una de sus tarjetas (la pantalla dividida), más el viaje a medio camino."""
    from kyora.ui import desk_levels_data as data

    desk, scene, _files, _view = desk_stage(screen)
    for level in levels_wanted():
        scene.open_level(level)
        scene._fly.stop()
        scene._set_progress(0.6)
        save(desk, f"nivel_{level}_viaje")
        settle_scene(scene)
        for card in data.CARDS[level]:
            scene.select_card(data.card_index(level, card.key))
            settle(100)
            save(desk, f"nivel_{level}_{card.key}")
    scene.set_section("music", False)
    scene.open_level(0, "music")
    settle_scene(scene)
    save(desk, "nivel_0_musica_apagada")


def folders(screen):
    """El nivel de almacenamiento con la tarjeta de carpetas (el árbol de tus carpetas en el detalle)."""
    desk, scene, files, _view = desk_stage(screen)
    scene.open_level(2, "folders")
    settle_scene(scene)
    files.trace.settle()
    files.tree.move(3)
    save(desk, "carpetas")


def scene(screen, popup, name):
    """Una ventana emergente en su sitio sobre el escritorio de Kyora (sin oscurecerlo ni mover nada)."""
    app.processEvents()
    desk = desktop(screen)
    dpr = desk.devicePixelRatioF()
    image = QImage(desk.size() * dpr, QImage.Format_ARGB32_Premultiplied)
    image.setDevicePixelRatio(dpr)
    desk.render(image, QPoint(), QRegion(), QWidget.DrawChildren)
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
    scene(screen, notice, "aviso_escritorios")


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
    popout._show("notes", search_module.BOARD_H)
    popout.notes.open()
    show("notes", search_module.BOARD_H, "notas")


def server(screen):
    """El Server en el detalle del nivel de almacenamiento: sin elegir archivo, con la lista y con un archivo elegido."""
    photo = sample_photo()
    for item in MESSAGES:
        if item["id"] == "m6":
            item["attachments"][0].update(local_path=photo, kept=1)
    desk, scene, _files, view = desk_stage(screen)
    scene.open_level(2, "images")
    settle_scene(scene)
    view.trace.settle()
    view.refresh_data()

    def shot(name):
        settle(100)
        save(desk, name)

    shot("server_lista")
    view.choose("a6")
    shot("server_contenido")
    scene.select_card(3)
    shot("server_documentos")


def switcher(screen):
    from kyora.ui.switcher import WaitingStack

    stack = WaitingStack(THEMED, screen, items=list, thumb=lambda hwnd: None, invoke=nothing)
    stack.resize(820, 560)
    stack.items = [{"hwnd": i, "name": f"Aplicación {i}", "title": "", "exe": sys.executable, "current": i == 0}
                   for i in range(4)]
    stack.selected, stack._pos, stack.opened = 1, 1.0, True
    save(stack, "selector_ventanas")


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


SURFACES = {"escritorio": desktop_screen, "niveles": levels, "carpetas": folders, "ventanas": popups,
            "buscador": search, "server": server,
            "selector": switcher, "apagar": power, "fondos": wallpapers}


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
