"""Guarda en PNG cada pantalla de Kyora con datos de ejemplo, para revisar el diseño.

No arranca el núcleo, no toca Windows ni abre ventanas: arma cada pieza con un núcleo falso y la pinta en una imagen,
sobre un fondo de pantalla inventado.

    .venv\\Scripts\\python.exe tools\\vistaPrevia.py --out C:\\una\\carpeta [--scale 1.25] [--accent "#35d4ff"]
    [--size 1920x1080] [--style hud|wallpaper] [--wall foto.jpg]
    [--only escritorio,server,mapa,modelos,ventanas,buscador]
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
    parser.add_argument("--wall", default="", help="una imagen como fondo de pantalla, en vez de la inventada")
    return parser.parse_args()


ARGS = arguments()
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")  # ninguna ventana sale en la pantalla de verdad
os.environ["QT_ENABLE_HIGHDPI_SCALING"] = "0"
os.environ["QT_SCALE_FACTOR"] = str(ARGS.scale)

from PySide6.QtCore import QElapsedTimer, QPoint, QPointF, QRect, QRectF, Qt
from PySide6.QtGui import (
    QColor,
    QImage,
    QLinearGradient,
    QPainter,
    QPen,
    QPixmap,
    QRegion,
)
from PySide6.QtWidgets import QApplication, QWidget

app = QApplication.instance() or QApplication([])

from kyora.config import DEFAULTS
from kyora.core.commands import config_data
from kyora.ui import app as ui_app
from kyora.ui.explorer import fileIcons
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
           "plugged": False, "volume": 45, "down": 1_240_000, "up": 86_000, "muted": False, "brightness": 70,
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
    wall = ARGS.wall or wall
    desk = HudScreen(THEMED, screen, nothing, wallpaper_path=lambda: str(wall),
                     clock=lambda: datetime.datetime(2026, 11, 30, 18, 42))
    desk.resize(screen.geometry.size())
    return desk


SYSTEM = "C:/Windows/System32/"
APPS = [  # apps destacadas de ejemplo (con iconos reales de Windows)
    {"id": SYSTEM + "notepad.exe", "name": "Bloc de notas"}, {"id": SYSTEM + "calc.exe", "name": "Calculadora"},
    {"id": SYSTEM + "mspaint.exe", "name": "Paint"}, {"id": SYSTEM + "cmd.exe", "name": "Símbolo del sistema"},
    {"id": "C:/Windows/explorer.exe", "name": "Explorador de archivos"}, {"id": SYSTEM + "taskmgr.exe", "name": "Administrador de tareas"},
    {"id": SYSTEM + "control.exe", "name": "Panel de control"}, {"id": "a", "name": "Spotify"},
    {"id": "b", "name": "Visual Studio Code"}, {"id": "c", "name": "Google Chrome"}, {"id": "d", "name": "WhatsApp"},
    {"id": "e", "name": "Steam"},
]


class FakeAudio:
    """Un medidor de audio de ejemplo: (altavoz, micrófono)."""

    def __init__(self, out=0.0, mic=0.0):
        self.out, self.mic = out, mic

    def levels(self):
        return self.out, self.mic


FAMILY = ("Ana", "Mamá", "Luis", "Abuela", "Sofía", "Diego", "Tío Paco", "Elena", "Marco")
PLACES = {  # inventados, en una ciudad de ejemplo
    "u0": {"sharing": True, "lat": 20.9702, "lng": -89.6210, "accuracy": 12, "battery": 80, "old": 20},
    "u1": {"sharing": True, "lat": 20.9890, "lng": -89.6170, "accuracy": 35, "battery": 46, "old": 200},
    "u2": {"sharing": True, "lat": 21.0110, "lng": -89.5850, "accuracy": 160, "battery": 9, "old": 5400},
    "u3": {"sharing": True, "lat": None, "lng": None, "old": 0},
}


def stamp(seconds):
    import datetime

    return (datetime.datetime.now(datetime.UTC) - datetime.timedelta(seconds=seconds)).isoformat()


def family_data(people=5):
    """({hilos}, {ubicaciones}) de una familia inventada."""
    texts = ("¿Ya vienes para la casa?", "Te dejé la comida lista en el refri, solo caliéntala", "Foto", "", "Jajaja sí")
    threads = [{"member_id": f"u{i}", "username": name, "unread": (2, 0, 1, 0)[i % 4],
                "last": None if i == 3 else {"body": texts[i % 5], "sender_id": "yo" if i % 3 == 1 else f"u{i}",
                                             "created_at": stamp(90 + 5400 * i)}}
               for i, name in enumerate(FAMILY[:people])]
    places = {key: {**place, "recorded_at": stamp(place["old"]), "updated_at": stamp(place["old"])}
              for key, place in PLACES.items() if int(key[1:]) < people}
    return threads, places


def family_messages(photo):
    lines = (("Hola, ¿a qué hora llegas?", False), ("Como a las 7, paso antes por el pan", True),
             ("Perfecto. Trae también leche y unas tortillas, que viene tu tía a cenar con los niños", False),
             ("", False), ("Ya voy en camino 🚗", True), ("¿Ya vienes para la casa?", False))
    messages = [{"id": f"h{i}", "member_id": "u0", "sender_id": "yo" if mine else "u0", "mine": mine, "body": text or None,
                 "created_at": stamp(4000 - 600 * i), "file_path": None if text else "u0/h/foto.jpg",
                 "file_name": None if text else "foto.jpg", "mime_type": None if text else "image/jpeg",
                 "size_bytes": None if text else 400_000} for i, (text, mine) in enumerate(lines)]
    return messages, {"h3": photo}


def map_tile(url):
    """Un cuadro de mapa inventado (no se baja nada): calles, un parque y agua con los colores del original."""
    from PySide6.QtCore import QBuffer

    _z, x, y = (int(v) for v in url.removesuffix(".png").split("/")[-3:])
    image = QImage(256, 256, QImage.Format_RGB32)
    image.fill(QColor("#f2efe9"))
    p = QPainter(image)
    p.setRenderHint(QPainter.Antialiasing)
    if (x + y) % 5 == 0:
        p.fillRect(QRect(30, 40, 120, 90), QColor("#c8facc"))
    if x % 4 == 0 and y % 3 == 0:
        p.fillRect(QRect(150, 120, 106, 136), QColor("#aad3df"))
    for k in range(0, 256, 32):
        for a, b in ((QPointF(k, 0), QPointF(k, 256)), (QPointF(0, k), QPointF(256, k))):
            p.setPen(QColor("#d8d2c8"))
            p.drawLine(a, b)
    p.setPen(QPen(QColor("#f9b29c"), 7))
    p.drawLine(QPointF(0, 96), QPointF(256, 96))
    p.setPen(QPen(QColor("#ffffff"), 5))
    p.drawLine(QPointF(160, 0), QPointF(160, 256))
    p.setPen(QColor("#444444"))
    p.drawText(QPointF(40, 200), f"Calle {(x * 7 + y) % 90}")
    p.end()
    buffer = QBuffer()
    buffer.open(QBuffer.WriteOnly)
    image.save(buffer, "PNG")
    return bytes(buffer.data())


class Stage:
    """El escritorio entero como lo arma la interfaz (ui/app.py), con datos de ejemplo y sin red."""

    def __init__(self, screen, state="online", apps=12, audio=(0.0, 0.0), messages=None, people=5, songs=True, playing=True,
                 devices=None):
        import datetime

        from kyora.ui.deskScene import DeskScene
        from kyora.ui.deskSide import DeskSide
        from kyora.ui.familyMap import FamilyMap
        from kyora.ui.familyPanel import FamilyPanel
        from kyora.ui.foldersPanel import FoldersPanel
        from kyora.ui.hudPanel import FocusBoard
        from kyora.ui.musicPanel import MusicPanel
        from kyora.ui.popcard import CardWindow
        from kyora.ui.serverView import ServerView

        messages = MESSAGES if messages is None else messages
        devices = devices if devices is not None else [{"device": "movil", "online": True, "age_seconds": 12,
                                                         "info": {"battery": 71}}]

        def core(action, **payload):
            if action == "chat.history":
                return {"ok": True, "data": {**call(action)["data"], "messages": messages, "state": state}}
            if action == "directory.places":
                return {"ok": True, "data": {"places": [(n, f"C:/Users/yo/{n}") for n in (
                    "Escritorio", "Documentos", "Descargas", "Imágenes", "Música", "Vídeos")], "pinned": ["C:/repositories"]}}
            if action == "chat.devices":
                return {"ok": True, "data": devices}
            return call(action, **payload)

        self.photo = sample_photo()
        self.desk = desktop(screen)
        self.card = CardWindow(THEMED, screen, nothing, page_data)
        self.scene = DeskScene(THEMED, self.desk, core, run=lambda job: job(), clock=lambda: 4.0, audio=FakeAudio(*audio),
                               wall=lambda: datetime.datetime(2026, 11, 30, 18, 42, 17))
        self.side = DeskSide(THEMED, self.desk, nothing, nothing, self.desk.now)
        self.server = ServerView(THEMED, self.desk, core)
        self.server._run = lambda job: job()
        gb = 1024 ** 3
        self.folders = FoldersPanel(THEMED, self.desk, core, nothing, run=lambda job: job(), disks=lambda: [
            {"name": "C:", "path": "C:/", "used": 443 * gb, "total": 476 * gb},
            {"name": "D:", "path": "D:/", "used": 610 * gb, "total": 1863 * gb}])
        self.music = MusicPanel(THEMED, self.desk, nothing, self.card.music, nothing,
                                playlist=PLAYLISTS[1] if songs else None)
        self.family = FamilyPanel(THEMED, self.desk, core, in_sight=lambda: True)
        self.map = FamilyMap(THEMED, self.desk, str(OUT / "_mapa"), nothing, fetch=map_tile)
        self.desk.attach_layer(self.scene)
        board = FocusBoard(self.scene.set_focus)
        for panel in (self.side, self.folders, self.music, self.family, self.server, self.map):
            self.desk.attach_side(panel)
            board.follow(panel)
        self.family.people_changed.connect(self.map.set_people)
        scene = self.scene
        scene.now = 4.0
        scene.load_state()
        for key, value in {"apps": APPS[:apps], "state": state, "now": self.desk.now(), "devices": dict(DEVICES),
                           "weather": dict(WEATHER), "wifi": WIFI["ssid"]}.items():
            scene.set_fact(key, value)
        scene.set_presence(core("chat.devices"))
        self.side.set_wifi(WIFI["ssid"])
        self.side.set_bluetooth(BLUETOOTH)
        self.side.set_devices(DEVICES)
        self.server.refresh_data()
        self.folders.load()
        self.music.on_result({"kind": "playlists", "playlists": PLAYLISTS})
        if songs:
            self.music.on_result({"kind": "songs", "playlist": PLAYLISTS[1]["id"], "songs": [
                {**s, "state": ("done", "done", "downloading", "pending", "done", "pending")[i], "percent": 40}
                for i, s in enumerate(SONGS)]})
        if playing:
            self.music._playing({"title": SONGS[1]["title"], "playing": True, "id": SONGS[1]["id"], "next": True})
            self.music._moved(101_000, 292_000)
        threads, places = family_data(people)
        self.family.on_event({"kind": "threads", "threads": threads, "locations": places})

    def talk(self):
        """Abre la primera conversación."""
        self.family.open_thread("u0")
        messages, files = family_messages(self.photo)
        self.family.files.update(files)
        self.family.on_event({"kind": "messages", "member": "u0", "messages": messages})

    def shot(self, name, wait=100):
        self.desk.grab()  # lo primero que se pinta pide los cuadros del mapa y empieza el cambio de holograma
        settle(wait)
        self.scene.now += 2  # el holograma acaba de cambiar
        save(self.desk, name)


def desktop_screen(screen):
    """El escritorio entero en sus estados."""
    s = Stage(screen)
    s.shot("escritorio", 900)
    s.talk()
    s.shot("escritorio_chat", 900)
    s.scene.hover_zone = "piece:diagnosis"
    s.shot("escritorio_hover")
    s = Stage(screen, state="offline", apps=0, messages=[], people=0, songs=False, playing=False, devices=[])
    s.family.on_event({"kind": "threads", "threads": None, "error": "Falta ejecutar docs/data/hera.sql en Supabase"})
    s.shot("escritorio_vacio", 900)
    s = Stage(screen, apps=5, audio=(0.05, 0.2), people=9)
    s.scene.sound[:] = [0.7, 0.5]
    s.scene.set_fact("devices", {**DEVICES, "cpu": 93, "disk": 96, "battery": 12, "plugged": False})
    for panel in (s.server, s.music, s.folders):
        panel.set_on(False)
    s.shot("escritorio_apagadas", 900)


def server(screen):
    """El panel del Server con una foto elegida (el holograma pasa a ser ella), con documentos y a punto de borrar."""
    long = [message(20 + i, f"IMG_2026112{i % 10}_{i:04d}.jpg", "image/jpeg", 2_400_000 + i * 90_000, "movil") for i in range(24)]
    for item in long[-1:]:
        item["attachments"][0].update(local_path=sample_photo(), kept=1)
    s = Stage(screen, messages=[*MESSAGES, *long], playing=False)
    s.server.choose(long[-1]["attachments"][0]["id"])
    s.shot("server_foto", 900)
    s.server.act("delete")
    s.shot("server_borrar", 900)
    s.server.choose_category("docs")
    s.shot("server_documentos", 900)


def family_map(screen):
    """La ventana del mapa sobre el escritorio."""
    s = Stage(screen)
    s.map.open()
    s.shot("mapa", 1500)
    s.map.open("u0")
    s.shot("mapa_persona", 1500)


def models(screen):
    """El reactor con cada modelo holograma."""
    from kyora.ui import holoModels
    from kyora.ui.deskCore import Focus

    for kind in holoModels.KINDS:
        s = Stage(screen, playing=False)
        s.scene.set_focus(Focus(kind, kind.capitalize(), ("una línea", "otra línea")) if kind != "pc" else None)
        s.shot(f"modelo_{kind}", 900)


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
    from kyora.ui.deskOptions import DeskOptions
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
    apps = list(APPS[:7])

    def core(action, **payload):
        data = {"apps.featured": apps, "apps.search": [a for a in APPS[7:] if payload.get("query", "").lower() in a["name"].lower()],
                "config.sections": {"files": False}}
        return {"ok": True, "data": data.get(action)}

    card.config.set_desk(DeskOptions(THEMED, card.config, core))
    page("config", lambda: (card.config.show_desk(), card.config.desk.edit.setText("o")))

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
    from kyora.ui.wallpaperMode import STRIP_BOTTOM, STRIP_H, WallpaperMode

    mode = WallpaperMode(THEMED, screen, nothing, nothing)
    mode.resize(1100, 620)
    paths = sample_wallpapers()
    mode.strip.set_images(paths, paths[1])
    mode.strip.setGeometry(0, 620 - STRIP_H - STRIP_BOTTOM, 1100, STRIP_H)
    mode._now = QPixmap.fromImage(wallpaper_image(1100, 620, 20))
    settle(900)
    save(mode, "modo_fondos")
    mode.strip.stop()


SURFACES = {"escritorio": desktop_screen, "server": server, "mapa": family_map, "modelos": models,
            "ventanas": popups, "buscador": search,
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
    fileIcons.shared().set_color(THEMED.second)
    screen = ScreenMap(app.primaryScreen())
    screen.geometry = QRect(0, 0, *(int(v) for v in ARGS.size.split("x")))
    wanted = [n for n in ARGS.only.split(",") if n] or list(SURFACES)
    for name in wanted:
        SURFACES[name](screen)


if __name__ == "__main__":
    main()
    sys.stdout.flush()
    os._exit(0)  # los hilos de miniaturas y vista previa no deben retener el proceso
