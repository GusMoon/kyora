"""Perfil del navegador (Chrome, Edge, Brave, Opera, Vivaldi, Firefox).

Dos estados:
- selector de perfiles (la ventana «¿Quién usa el navegador?»: sin barra de direcciones ni pestañas): los botones son
  los perfiles;
- navegando: las pestañas, los enlaces visibles de la página (resultados) y si el teclado está en una caja de texto.
Los navegadores de Chromium solo construyen el árbol de la página cuando alguien de accesibilidad lo pide: la primera
lectura puede traer pocos enlaces y las siguientes (medio segundo después) ya los traen.
"""
import re
from typing import ClassVar

from . import Action, Item, Reading

EXES = {"chrome.exe", "msedge.exe", "brave.exe", "opera.exe", "vivaldi.exe", "firefox.exe", "chromium.exe"}
MAX_TABS = 12
MAX_LINKS = 25
MIN_LABEL = 3  # los enlaces con menos letras («Ir», «») son iconos o atajos, no resultados
CHROME_BUTTONS = {  # botones que no son perfiles (en español y en inglés)
    "cerrar", "minimizar", "maximizar", "restaurar", "close", "minimize", "maximize", "restore",
    "ayuda", "help", "ir", "go", "navegar", "browse",
}

MEMORY_SUFFIX = re.compile(r"\s+-\s+(Uso de memoria|Memory usage)\s+-\s+.*$")  # Edge lo añade al nombre de la pestaña

ACTIONS = [
    Action("search", "Buscar", (("l", ("ctrl",)),), type=True),
    Action("new_tab", "Nueva pestaña", (("t", ("ctrl",)),), type=True),
    Action("close_tab", "Cerrar pestaña", (("w", ("ctrl",)),)),
    Action("next_tab", "Pestaña siguiente", (("tab", ("ctrl",)),)),
    Action("reopen", "Reabrir pestaña", (("t", ("ctrl", "shift")),)),
    Action("back", "Atrás", (("left", ("alt",)),)),
    Action("forward", "Adelante", (("right", ("alt",)),)),
    Action("reload", "Recargar", (("f5", ()),)),
    Action("find", "Buscar en la página", (("f", ("ctrl",)),), type=True),
]


class Browser:
    kind = "browser"
    actions = ACTIONS
    kinds: ClassVar = frozenset({"TabItem", "Hyperlink", "Edit", "Button", "Document"})  # lo único que se anota al leer la ventana

    def matches(self, exe):
        return exe in EXES

    def read(self, window, tree):
        tabs = tree.of("TabItem")
        omnibox = [n for n in tree.of("Edit") if _is_omnibox(n)]
        if not tabs and not omnibox:
            return self._picker(tree)
        items = []
        for i, tab in enumerate(tabs[:MAX_TABS]):
            items.append(Item(f"t{i}", MEMORY_SUFFIX.sub("", tab.name) or "Pestaña nueva", "ahora" if tab.selected else "", "Pestañas", tab))
        items += self._results(tree)
        focus = tree.focus
        editable = focus is not None and focus.kind == "Edit"
        return Reading(self.kind, items, editable, ACTIONS)

    def _results(self, tree):
        """Los enlaces de la página que se ven en la ventana, sin repetir y en el orden de la página."""
        found, seen = [], set()
        window = _page(tree) or tree.rect
        popups = [n.rect for n in tree.of("Document") if n.name and len(n.rect) == 4 and n.rect != window
                  and n.rect[2] > n.rect[0] and n.rect[3] > n.rect[1]]  # avisos de la ventana por encima de la página
        for node in tree.of("Hyperlink"):
            name = " ".join(node.name.split())
            if len(name) < MIN_LABEL or name in seen or not _visible(node.rect, window):
                continue
            if any(_visible(node.rect, popup) for popup in popups):
                continue
            seen.add(name)
            found.append(Item(f"l{len(found)}", name, "", "Página", node))
            if len(found) >= MAX_LINKS:
                break
        return found

    def _picker(self, tree):
        """Sin pestañas ni barra de direcciones: lo que hay son los botones de los perfiles."""
        items = []
        for node in tree.of("Button"):
            name = " ".join(node.name.split())
            if len(name) < 2 or name.lower() in CHROME_BUTTONS or not _visible(node.rect, tree.rect):
                continue
            items.append(Item(f"p{len(items)}", name, "", "Perfiles", node))
        return Reading("browser_profiles", items, False, [])


def _page(tree):
    """El rectángulo de la página: el documento con nombre más grande (los avisos y ventanitas son documentos menores)."""
    pages = [n.rect for n in tree.of("Document") if n.name and len(n.rect) == 4]
    return max(pages, key=lambda r: (r[2] - r[0]) * (r[3] - r[1]), default=())


def _is_omnibox(node):
    return node.cls == "OmniboxViewViews" or "direcciones" in node.name.lower() or "address" in node.name.lower() \
        or node.cls == "urlbar-input"


def _visible(rect, window):
    """Un elemento se ve si tiene tamaño y cae dentro de la ventana."""
    if len(rect) != 4 or rect[2] - rect[0] < 2 or rect[3] - rect[1] < 2:
        return False
    if len(window) != 4:
        return True
    return rect[0] >= window[0] - 2 and rect[1] >= window[1] - 2 and rect[2] <= window[2] + 2 and rect[3] <= window[3] + 2


PROFILE = Browser()
