"""Perfiles del contexto: cada uno sabe leer una clase de programa (navegador, notas…) y qué puede hacer el móvil con él.

Un perfil tiene `matches(exe)` (el nombre del .exe en minúsculas), `read(window, tree)` → `Reading` y `actions` (la lista
de acciones de teclado). Los de `shortcuts.py` no leen la pantalla: solo conocen los atajos de su programa. Para añadir
uno se crea el módulo (o una fila en la tabla de `shortcuts.py`) y se mete en `registry()`.
"""
from dataclasses import dataclass, field


@dataclass
class Item:
    id: str
    label: str
    sub: str = ""
    group: str = ""  # el título de su sección en el móvil («Pestañas», «Resultados»…)
    node: object = None  # el elemento que se activa al elegirlo (no viaja al móvil)


@dataclass
class Action:
    id: str
    label: str
    keys: tuple = ()  # pasos de teclado: ((tecla, (modificadores…)), …)
    type: bool = False  # después se escribe: el móvil abre su teclado


@dataclass
class Reading:
    kind: str
    items: list = field(default_factory=list)
    editable: bool = False
    actions: list = field(default_factory=list)


def key(name, *mods):
    """Un paso de teclado: key("n", "ctrl") es Ctrl+N."""
    return (name, tuple(mods))


# lo que sirve en cualquier programa (el móvil lo enseña siempre bajo los botones del programa)
COMMON = [
    Action("c_copy", "Copiar", (key("c", "ctrl"),)),
    Action("c_paste", "Pegar", (key("v", "ctrl"),)),
    Action("c_cut", "Cortar", (key("x", "ctrl"),)),
    Action("c_undo", "Deshacer", (key("z", "ctrl"),)),
    Action("c_redo", "Rehacer", (key("y", "ctrl"),)),
    Action("c_all", "Seleccionar todo", (key("a", "ctrl"),)),
    Action("c_save", "Guardar", (key("s", "ctrl"),)),
]


def registry():
    from . import browser, shortcuts

    return [browser.PROFILE, *shortcuts.PROFILES]
