"""Lo que el Control del móvil enseña del escritorio de Kyora: cuatro grupos con lo que hay en cada uno, los accesos del equipo y
las secciones que se encienden y se apagan. Solo datos; también los usa Configuración › Escritorio.

El escritorio es una sola pantalla (ver docs/design/designSystem.md); los grupos se conservan para que la app del móvil siga
funcionando igual: tocar una tarjeta lleva a su sitio de la pantalla (`TARGETS`, lo que entiende `act` en kyora/ui/app.py).
"""
from dataclasses import dataclass


@dataclass(frozen=True)
class Level:
    index: int
    code: str
    title: str
    subtitle: str
    word: str  # una palabra para el botón pequeño


@dataclass(frozen=True)
class Card:
    key: str
    title: str
    glyph: str  # el nombre del icono, igual en el móvil
    section: str = ""  # la sección de Kyora que lo enciende o apaga ("" ninguna)


LEVELS = (
    Level(0, "CPU-04", "Funciones básicas", "Música, notas y accesos del equipo", "Básico"),
    Level(1, "DOC-03", "Chat", "Tu familia y tu móvil", "Chat"),
    Level(2, "MED-02", "Almacenamiento", "Los archivos del Server y las carpetas de la PC", "Archivos"),
    Level(3, "GPU-01", "Configuración", "La información del equipo y las secciones de Kyora", "Ajustes"),
)
CARDS = (
    (Card("music", "Música", "music", "music"), Card("notes", "Notas", "rows", "notes"),
     Card("quick", "Accesos del equipo", "chip")),
    (Card("family", "Familia", "bubble", "chat"), Card("map", "Mapa", "globe", "chat"),
     Card("phone", "Dispositivos", "bluetooth")),
    (Card("images", "Imágenes", "picture", "server"), Card("audio", "Audio", "music", "server"),
     Card("video", "Videos", "play", "server"), Card("docs", "Documentos", "copy", "server"),
     Card("folders", "Carpetas", "folder", "files")),
    (Card("sections", "Secciones", "gear"), Card("apps", "Apps destacadas", "grid"), Card("clock", "Hora y clima", "clock"),
     Card("system", "Equipo", "gauge"), Card("settings", "Ajustes", "keyboard")),
)
TARGETS = {  # lo que hace cada tarjeta; las que no están solo traen el escritorio al frente
    "music": "open:music", "notes": "open:notes", "map": "action:map", "phone": "action:bluetooth",
    "images": "server:images", "audio": "server:audio", "video": "server:video", "docs": "server:docs",
    "folders": "action:drives", "sections": "action:desk", "apps": "action:desk", "clock": "action:calendar",
    "system": "action:tasks", "settings": "action:config",
}
SECTIONS = (  # (clave, nombre, para qué sirve)
    ("music", "Música", "Tus listas de YouTube"),
    ("notes", "Notas", "Tus notas en archivos .md"),
    ("chat", "Familia y Claude", "Chat, mapa y proyectos"),
    ("server", "Servidor", "Tus archivos entre la PC y el móvil"),
    ("files", "Archivos", "Las carpetas y unidades de la PC"),
    ("control", "Control desde el móvil", "Manejar la PC desde lejos"),
)
SECTION_NAMES = {key: name for key, name, _ in SECTIONS}
QUICK = (("wifi", "Wi-Fi"), ("bluetooth", "Bluetooth"), ("search", "Buscar"), ("wallpaper", "Fondos"), ("power", "Energía"))
SETTINGS = (("config", "Atajos y ajustes"), ("wallpaper", "Fondos de pantalla"), ("wifi", "Wi-Fi"), ("bluetooth", "Bluetooth"),
            ("power", "Apagar o reiniciar"))


def target(level, card):
    """A dónde lleva la tarjeta `card` (o, sin ella, el grupo `level`): una clave para `act`, o ""."""
    if card:
        return TARGETS.get(card, "")
    return "server:" if level == 2 else ""


def for_phone():
    """El mensaje `levels` del Control del móvil."""
    return {
        "items": [{"index": lv.index, "code": lv.code, "title": lv.title, "subtitle": lv.subtitle, "word": lv.word,
                   "cards": [{"key": c.key, "title": c.title, "glyph": c.glyph, "section": c.section} for c in CARDS[lv.index]]}
                  for lv in LEVELS],
        "quick": [{"key": key, "label": label} for key, label in QUICK],
        "settings": [{"key": key, "label": label} for key, label in SETTINGS],
        # «Control desde el móvil» no se apaga desde el móvil: se quedaría sin conexión
        "sections": [{"key": key, "name": name, "note": note} for key, name, note in SECTIONS if key != "control"],
    }
