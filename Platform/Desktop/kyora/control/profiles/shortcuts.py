"""Perfiles por atajos de teclado: programas de los que el Control no lee la pantalla, solo sabe sus atajos (Bloc de notas,
Visual Studio Code, el Explorador…). Cada uno es una fila de `TABLE`: añadir un programa es añadir una fila.

Los atajos son los de cada programa tal como vienen (no dependen del idioma, salvo que el usuario los haya cambiado).
`type=True` marca los botones después de los cuales se escribe (buscar, renombrar…): el móvil abre su teclado.
"""
from . import Action, Reading, key

CTRL, SHIFT, ALT = "ctrl", "shift", "alt"

NOTEPAD = [
    Action("new", "Nuevo", (key("n", CTRL),)),
    Action("open", "Abrir", (key("o", CTRL),)),
    Action("save", "Guardar", (key("s", CTRL),)),
    Action("save_as", "Guardar como", (key("s", CTRL, SHIFT),)),
    Action("find", "Buscar", (key("f", CTRL),), type=True),
]

CODE = [
    Action("new", "Nuevo archivo", (key("n", CTRL),)),
    Action("open", "Abrir archivo", (key("o", CTRL),)),
    Action("open_folder", "Abrir carpeta", (key("k", CTRL), key("o", CTRL))),
    Action("save", "Guardar", (key("s", CTRL),)),
    Action("quick_open", "Ir a archivo", (key("p", CTRL),), type=True),
    Action("find_all", "Buscar en todo", (key("f", CTRL, SHIFT),), type=True),
    Action("commands", "Comandos", (key("p", CTRL, SHIFT),), type=True),
    Action("sidebar", "Panel lateral", (key("b", CTRL),)),
]

EXPLORER = [
    Action("new_folder", "Nueva carpeta", (key("n", CTRL, SHIFT),)),
    Action("up", "Subir", (key("up", ALT),)),
    Action("back", "Atrás", (key("left", ALT),)),
    Action("rename", "Renombrar", (key("f2"),), type=True),
    Action("find", "Buscar", (key("e", CTRL),), type=True),
    Action("refresh", "Actualizar", (key("f5"),)),
]

# (clave del perfil, programas en minúsculas, botones)
TABLE = [
    ("notepad", {"notepad.exe", "notepad++.exe"}, NOTEPAD),
    ("code", {"code.exe", "code - insiders.exe", "cursor.exe", "windsurf.exe", "vscodium.exe"}, CODE),
    ("explorer", {"explorer.exe"}, EXPLORER),
]


class Shortcuts:
    kinds = frozenset()  # no lee el árbol de la ventana

    def __init__(self, kind, exes, actions):
        self.kind, self.exes, self.actions = kind, frozenset(exes), list(actions)

    def matches(self, exe):
        return exe in self.exes

    def read(self, window, tree):
        return Reading(self.kind, [], False, self.actions)


PROFILES = [Shortcuts(kind, exes, actions) for kind, exes, actions in TABLE]
