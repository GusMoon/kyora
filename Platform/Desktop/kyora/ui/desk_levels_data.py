"""Los cuatro niveles de la torre y lo que hay en cada uno (ver Docs/DISEÑO.md, «La torre»). Solo datos y textos, todo
funciones puras: se prueban sin pantalla.

Cada nivel de la torre (desk_model.py) es una función de Kyora; al tocarlo, pasa a ser la pieza principal de una pantalla
dividida (desk_scene.py) con una **tarjeta** por cosa que hay en él, y la elegida enseña su detalle a la derecha:

| Nivel | Bandeja | Función | Tarjetas |
|---|---|---|---|
| 0 (abajo) | CPU-04 | Funciones básicas | Música, Notas, Accesos del equipo |
| 1 | DOC-03 | Chat | Claude, Móvil |
| 2 | MED-02 | Almacenamiento y Server | Imágenes, Audio, Videos, Documentos, Carpetas |
| 3 (arriba) | GPU-01 | Configuración e información | Secciones, Hora y clima, Equipo, Ajustes |

Las **secciones** de Kyora (`SECTIONS`) se encienden y apagan de verdad desde la tarjeta «Secciones» del nivel de arriba.
"""
from dataclasses import dataclass

from kyora.search.folders import human_size
from kyora.ui import desk_info
from kyora.ui.desk_text import phone_text

NO_DATA = "—"


@dataclass(frozen=True)
class Level:
    index: int  # 0: el de abajo
    code: str  # el código que lleva su bandeja en el modelo
    title: str
    subtitle: str
    word: str  # una palabra para el rótulo junto a la torre


LEVELS = (
    Level(0, "CPU-04", "Funciones básicas", "Música, notas y accesos del equipo", "Básico"),
    Level(1, "DOC-03", "Chat", "Claude por proyecto y tu móvil", "Chat"),
    Level(2, "MED-02", "Almacenamiento", "Los archivos del Server y las carpetas de la PC", "Archivos"),
    Level(3, "GPU-01", "Configuración", "La información del equipo y las secciones de Kyora", "Ajustes"),
)


@dataclass(frozen=True)
class Card:
    key: str
    title: str
    glyph: str  # el nombre del icono en glyphs.py
    section: str = ""  # la sección de Kyora que lo enciende o apaga ("" ninguna)


CARDS = (
    (Card("music", "Música", "music", "music"), Card("notes", "Notas", "rows", "notes"),
     Card("quick", "Accesos del equipo", "chip")),
    (Card("claude", "Claude", "terminal", "chat"), Card("phone", "Móvil", "bubble", "chat")),
    (Card("images", "Imágenes", "picture", "server"), Card("audio", "Audio", "music", "server"),
     Card("video", "Videos", "play", "server"), Card("docs", "Documentos", "copy", "server"),
     Card("folders", "Carpetas", "folder", "files")),
    (Card("sections", "Secciones", "gear"), Card("clock", "Hora y clima", "clock"), Card("system", "Equipo", "gauge"),
     Card("settings", "Ajustes", "keyboard")),
)

# (clave, nombre, para qué sirve): lo que se enciende y apaga en la tarjeta «Secciones»
SECTIONS = (
    ("music", "Música", "Tus listas de YouTube, la descarga en MP3 y el envío al móvil"),
    ("notes", "Notas", "Tus notas en archivos .md"),
    ("chat", "Chat y Claude", "Claude por proyecto y la conversación con tu móvil"),
    ("server", "Servidor", "Tus archivos entre la PC y el móvil"),
    ("files", "Archivos", "Las carpetas y unidades de la PC"),
    ("control", "Control desde el móvil", "Manejar la PC con el teclado y los gestos del móvil"),
)
SECTION_NAMES = {key: name for key, name, _ in SECTIONS}

QUICK = (  # los accesos del equipo del nivel de abajo: (clave, rótulo)
    ("wifi", "Wi-Fi"), ("bluetooth", "Bluetooth"), ("search", "Buscar"), ("wallpaper", "Fondos"), ("power", "Energía"),
)
SETTINGS = (  # los botones de la tarjeta «Ajustes»: (clave, rótulo)
    ("config", "Atajos y ajustes"), ("wallpaper", "Fondos de pantalla"), ("wifi", "Wi-Fi"), ("bluetooth", "Bluetooth"),
    ("power", "Apagar o reiniciar"),
)


def cards_of(level):
    return CARDS[level]


def card_key(level, index):
    cards = CARDS[level]
    return cards[max(0, min(index, len(cards) - 1))].key


def card_index(level, key):
    """El número de la tarjeta `key` en `level` (0 si no existe)."""
    return next((i for i, card in enumerate(CARDS[level]) if card.key == key), 0)


def level_of_card(key):
    """(nivel, número) de la tarjeta con esa clave, o None."""
    for level, cards in enumerate(CARDS):
        for i, card in enumerate(cards):
            if card.key == key:
                return level, i
    return None


def section_on(sections, key):
    """¿Está encendida la sección `key`? Lo que no se sabe cuenta como encendido."""
    return bool((sections or {}).get(key, True))


def sections_count(sections):
    """(encendidas, total)."""
    return sum(section_on(sections, key) for key, _n, _d in SECTIONS), len(SECTIONS)


# ---------------------------------------------------------------- lo que dice cada tarjeta

def percent_text(value):
    return NO_DATA if value is None else f"{value} %"


def card_view(level, key, facts, sections):
    """Lo que enseña la tarjeta `key` de `level`: (subtítulo, valor, barra de 0 a 100 o None, encendida). `facts` son
    los datos que le llegan al escritorio (ver DeskScene.set_fact); lo que aún no se sabe sale como «—»."""
    facts = facts or {}
    card = CARDS[level][card_index(level, key)]
    on = section_on(sections, card.section) if card.section else True
    if not on:
        return "Apagada en Configuración", "Apagada", None, False
    devices, weather = facts.get("devices") or {}, facts.get("weather") or {}
    if key == "music":
        song = facts.get("playing") or ""
        return (song or "Tus listas de YouTube"), ("Suena" if song else ""), None, True
    if key == "notes":
        count = facts.get("notes")
        return "Tus notas en .md", ("" if count is None else f"{count}"), None, True
    if key == "quick":
        wifi = facts.get("wifi")
        return "Wi-Fi, Bluetooth, fondos y energía", ("" if not wifi else str(wifi)), None, True
    if key == "claude":
        count = (facts.get("claude") or {}).get("projects")
        return "Proyectos abiertos desde el móvil", ("" if count is None else f"{count}"), None, True
    if key == "phone":
        return phone_line(facts.get("presence")), "", None, True
    if key in ("images", "audio", "video", "docs"):
        stats = (facts.get("summary") or {}).get(key) or {}
        count = stats.get("count", 0)
        return f"{count} {'archivo' if count == 1 else 'archivos'}", human_size(stats.get("bytes", 0)), \
            round(100 * stats.get("share", 0.0)), True
    if key == "folders":
        roots = facts.get("roots")
        return "Tus carpetas y unidades", ("" if roots is None else f"{roots}"), None, True
    if key == "sections":
        up, total = sections_count(sections)
        return "Enciende o apaga cada parte de Kyora", f"{up} de {total}", round(100 * up / total), True
    if key == "clock":
        now = facts.get("now")
        temp = weather.get("temp")
        return (weather.get("text") or "Hora, fecha y clima"), (desk_info.clock_text(now) if now else
                                                                 ("" if temp is None else f"{temp}° C")), None, True
    if key == "system":
        cpu = devices.get("cpu")
        return "Procesador, memoria, disco y batería", f"CPU {percent_text(cpu)}", cpu, True
    if key == "settings":
        return "Atajos, fondos, red y energía", "", None, True
    return "", "", None, True


def phone_line(presence):
    """La línea del móvil de `presence` (lo que devolvió `chat.devices`): «En línea · 80 %», «Visto hace 3 h»…"""
    return phone_text(presence)[0]
