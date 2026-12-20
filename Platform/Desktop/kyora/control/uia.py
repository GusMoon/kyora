"""Leer lo que hay en una ventana de la PC con la accesibilidad de Windows (UI Automation).

La librería `uiautomation` (con `comtypes`) se carga solo al usarla: si falta o falla, `Reader.snapshot` devuelve None
y el Control sigue funcionando con los atajos de siempre. Todo lo que toca COM debe hacerse desde el mismo hilo
(el del vigilante, ver context.py).

Una lectura es un `Tree`: una lista plana de `Node` ya sin COM (tipo, nombre, clase, rectángulo…) más el control
nativo (`ref`) para poder activarlo después. Los perfiles solo miran el `Tree`, así se prueban sin Windows.
"""
import time
from dataclasses import dataclass, field

MAX_DEPTH = 14  # los navegadores anidan mucho: pestañas y página están a unos 8-12 niveles
MAX_NODES = 900  # tope de elementos leídos en una pasada (una página grande tiene miles)
MAX_SECONDS = 0.45  # tope de tiempo de una pasada, para no frenar la PC


@dataclass
class Node:
    kind: str  # el tipo de UI Automation sin «Control»: Tab, TabItem, Hyperlink, Edit, Button, Document, Pane…
    name: str = ""
    cls: str = ""
    selected: bool = False
    focused: bool = False
    rect: tuple = ()  # (izquierda, arriba, derecha, abajo) en píxeles de pantalla; vacío si no se sabe
    ref: object = None  # el control nativo (None en las pruebas)


@dataclass
class Tree:
    rect: tuple = ()  # el rectángulo de la ventana
    nodes: list = field(default_factory=list)
    focus: Node | None = None  # el elemento con el teclado ahora

    def of(self, kind):
        return [n for n in self.nodes if n.kind == kind]


def _lib():
    try:
        import uiautomation
    except Exception:  # noqa: BLE001 - falta la librería o COM no arranca: sin accesibilidad
        return None
    return uiautomation


def _rect(control):
    try:
        r = control.BoundingRectangle
        return (r.left, r.top, r.right, r.bottom)
    except Exception:  # noqa: BLE001 - COM falla de mil maneras: se ignora y se sigue
        return ()


class Reader:
    """Lee y activa elementos. Una instancia por hilo."""

    def __init__(self, lib=None):
        self._lib = lib if lib is not None else _lib()

    @property
    def available(self):
        return self._lib is not None

    def snapshot(self, hwnd, kinds=None):
        """El `Tree` de la ventana `hwnd` o None si no se puede leer. `kinds`: solo guarda esos tipos (los demás se
        recorren pero no se anotan)."""
        lib = self._lib
        if lib is None:
            return None
        try:
            root = lib.ControlFromHandle(int(hwnd))
        except Exception:  # noqa: BLE001 - COM falla de mil maneras: se ignora y se sigue
            return None
        if root is None:
            return None
        tree = Tree(rect=_rect(root))
        started = time.monotonic()
        count = 0
        stack = [(root, 0)]
        while stack and count < MAX_NODES and time.monotonic() - started < MAX_SECONDS:
            control, depth = stack.pop()
            try:
                kind = control.ControlTypeName.removesuffix("Control")
            except Exception:  # noqa: BLE001, S112 - COM falla de mil maneras: se ignora y se sigue
                continue
            count += 1
            if kinds is None or kind in kinds:
                node = Node(kind, control.Name or "", control.ClassName or "", False,
                            _focused(control), _rect(control), control)
                if kind == "TabItem":
                    node.selected = _selected(control)
                tree.nodes.append(node)
                if node.focused:
                    tree.focus = node
            if depth < MAX_DEPTH:
                try:
                    children = control.GetChildren()
                except Exception:  # noqa: BLE001 - COM falla de mil maneras: se ignora y se sigue
                    children = []
                # la pila saca el último: se meten al revés para conservar el orden del documento
                stack.extend((child, depth + 1) for child in reversed(children))
        return tree

    def activate(self, node):
        """Hace «clic» en el elemento: por accesibilidad si se puede y, si no, con el ratón. True si lo logró."""
        control = node.ref
        if control is None:
            return False
        try:
            if node.kind == "TabItem":
                pattern = control.GetSelectionItemPattern()
                if pattern:
                    pattern.Select()
                    return True
            pattern = control.GetInvokePattern()
            if pattern:
                pattern.Invoke()
                return True
            control.Click(simulateMove=False)
            return True
        except Exception:  # noqa: BLE001 - COM falla de mil maneras: se ignora y se sigue
            return False


def _focused(control):
    try:
        return bool(control.HasKeyboardFocus)
    except Exception:  # noqa: BLE001 - COM falla de mil maneras: se ignora y se sigue
        return False


def _selected(control):
    try:
        pattern = control.GetSelectionItemPattern()
        return bool(pattern and pattern.IsSelected)
    except Exception:  # noqa: BLE001 - COM falla de mil maneras: se ignora y se sigue
        return False
