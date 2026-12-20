"""Las secciones de Kyora que se encienden y apagan desde Configuración (nivel de arriba de la torre, ver
Docs/DISEÑO.md, «La torre»). Apagada, una sección no se abre, sus atajos no hacen nada y su servicio se detiene. Funciones
puras: se prueban sin pantalla.
"""
SECTIONS = ("music", "notes", "chat", "server", "files", "control")
NAMES = {"music": "Música", "notes": "Notas", "chat": "Chat y Claude", "server": "Servidor", "files": "Archivos",
         "control": "Control desde el móvil"}

# las acciones del Server (la nube de archivos); el resto de `chat.*` (reanudar, repasar, presencia) no se apaga aparte
SERVER_ACTIONS = frozenset({"chat.history", "chat.older", "chat.send", "chat.retry", "chat.delete", "chat.remove_cloud",
                            "chat.clean", "chat.fetch_attachment", "chat.reveal", "chat.open_folder", "server.toggle"})


def section_of(name, payload=None):
    """La sección a la que pertenece la acción `name` (con su `payload`), o "" si no es de ninguna."""
    payload = payload or {}
    if name.startswith("music.") or (name == "page.toggle" and payload.get("name") == "music"):
        return "music"
    if name.startswith("notes.") or (name == "search.open_mode" and payload.get("mode") == "notes"):
        return "notes"
    if name.startswith("files."):
        return "files"
    if name.startswith("claude."):
        return "chat"
    if name in SERVER_ACTIONS or (name == "search.open_mode" and payload.get("mode") in ("server", "chat")):
        return "server"
    return ""


def is_on(sections, key):
    """¿Está encendida la sección `key`? Lo que no se sabe cuenta como encendido."""
    return bool((sections or {}).get(key, True))


def normalized(sections):
    """{sección: bool} de todas las secciones, con lo que falte encendido y sin claves desconocidas."""
    return {key: is_on(sections, key) for key in SECTIONS}
