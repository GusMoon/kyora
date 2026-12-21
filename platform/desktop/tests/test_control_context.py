"""El contexto del Control: el vigilante y el perfil del navegador, sobre un árbol de accesibilidad falso."""
from kyora.control.context import Watcher
from kyora.control.profiles import browser, registry, shortcuts
from kyora.control.uia import Node, Tree

WINDOW = (0, 0, 1000, 800)
PAGE = (0, 100, 1000, 800)


def tab(name, selected=False):
    return Node("TabItem", name, "EdgeTab", selected, False, (10, 10, 200, 40))


def link(name, rect=(20, 200, 300, 230)):
    return Node("Hyperlink", name, "", False, False, rect)


def omnibox(focused=False):
    return Node("Edit", "Barra de direcciones y búsqueda", "OmniboxViewViews", False, focused, (100, 50, 600, 80))


def page(name="Resultados"):
    return Node("Document", name, "", False, False, PAGE)


class FakeSystem:
    def __init__(self, hwnd=7, exe="C:/Edge/msedge.exe", own=False):
        self.hwnd, self.exe, self.own = hwnd, exe, own

    def foreground(self):
        return self.hwnd

    def is_own(self, hwnd):
        return self.own

    def describe(self, hwnd):
        return "Msedge", "Resultados - Edge"

    def exe_path(self, hwnd):
        return self.exe


class FakeReader:
    available = True

    def __init__(self, tree):
        self.tree, self.activated = tree, []

    def snapshot(self, hwnd, kinds=None):
        return self.tree

    def activate(self, node):
        self.activated.append(node)
        return True


class Keys:
    def __init__(self):
        self.pressed = []

    def key(self, name, mods=()):
        self.pressed.append((name, tuple(mods)))


def watcher(tree, system=None, keys=None):
    return Watcher(system or FakeSystem(), keys or Keys(), reader=FakeReader(tree), profiles=[browser.PROFILE])


def test_navegando_pestanas_y_resultados():
    tree = Tree(WINDOW, [omnibox(), tab("Wikipedia - Uso de memoria - 57.3 MB", True), tab("Correo"), page(),
                         link("Primer resultado"), link("Primer resultado"), link("Ir"), link("Otro", (20, 900, 40, 920))])
    data = watcher(tree).refresh()
    assert data["kind"] == "browser" and data["app"] == "Msedge" and data["exe"] == "msedge.exe"
    labels = [(i["id"], i["group"], i["label"], i["sub"]) for i in data["items"]]
    assert labels == [("t0", "Pestañas", "Wikipedia", "ahora"), ("t1", "Pestañas", "Correo", ""),
                      ("l0", "Página", "Primer resultado", "")]  # sin repetidos, sin iconos, sin lo que está fuera
    assert [a["id"] for a in data["actions"]] == ["search", "new_tab", "close_tab", "next_tab", "reopen", "back",
                                                  "forward", "reload", "find"]
    assert data["actions"][0] == {"id": "search", "label": "Buscar", "type": True}  # después se escribe
    assert data["actions"][2]["type"] is False
    assert [a["id"] for a in data["common"]][:3] == ["c_copy", "c_paste", "c_cut"]
    assert data["editable"] is False and data["scroll"] is True


def test_editable_si_el_teclado_esta_en_una_caja_de_texto():
    box = omnibox(True)
    data = watcher(Tree(WINDOW, [box, tab("A", True), page()], focus=box)).refresh()
    assert data["editable"] is True


def test_enlaces_de_un_aviso_o_de_la_barra_no_cuentan():
    popup = Node("Document", "Aviso", "", False, False, (200, 300, 400, 500))
    tree = Tree(WINDOW, [omnibox(), tab("A", True), page(), popup, link("Dentro del aviso", (210, 310, 300, 330)),
                         link("De la barra", (700, 60, 800, 90)), link("De la página")])
    labels = [i["label"] for i in watcher(tree).refresh()["items"]]
    assert labels == ["A", "De la página"]


def test_selector_de_perfiles():
    buttons = [Node("Button", n, "", False, False, (50, 50 + i * 60, 250, 100 + i * 60))
               for i, n in enumerate(["Cerrar", "Ana", "Trabajo", "Invitado"])]
    data = watcher(Tree(WINDOW, buttons)).refresh()
    assert data["kind"] == "browser_profiles"
    assert [i["label"] for i in data["items"]] == ["Ana", "Trabajo", "Invitado"]
    assert data["actions"] == []


def test_elegir_activa_el_elemento_y_acciones_pulsan_teclas():
    tree = Tree(WINDOW, [omnibox(), tab("A", True), tab("B"), page(), link("Resultado")])
    keys = Keys()
    w = watcher(tree, keys=keys)
    w._reader = FakeReader(tree)
    w.refresh()
    assert w._pick("t1") is True
    assert w._reader.activated[0].name == "B"
    assert w._pick("nada") is False
    assert w.action("search") is True and keys.pressed == [("l", ("ctrl",))]
    assert w.action("no_existe") is False


def test_sin_perfil_o_sin_lectura_es_generico():
    data = watcher(Tree(WINDOW, []), system=FakeSystem(exe="C:/bloc/notepad.exe")).refresh()
    assert data["kind"] == "generic" and data["items"] == [] and data["scroll"] is True

    class Blind(FakeReader):
        available = False

    w = Watcher(FakeSystem(), Keys(), reader=Blind(None), profiles=[browser.PROFILE])
    data = w.refresh()  # el navegador se reconoce aunque no se pueda leer: quedan sus atajos
    assert data["kind"] == "browser" and data["items"] == [] and len(data["actions"]) == 9


def test_las_ventanas_de_kyora_no_se_leen():
    data = watcher(Tree(WINDOW, [omnibox()]), system=FakeSystem(own=True)).refresh()
    assert data["kind"] == "generic" and data["app"] == ""


def test_el_hilo_lee_y_pick_espera(monkeypatch):
    tree = Tree(WINDOW, [omnibox(), tab("A", True), tab("B"), page()])
    w = Watcher(FakeSystem(), Keys(), reader=FakeReader(tree), profiles=[browser.PROFILE], interval=0.02)
    try:
        w.current()
        for _ in range(100):
            if w.current()["kind"] == "browser":
                break
            import time
            time.sleep(0.02)
        assert w.current()["kind"] == "browser"
        assert w.pick("t1") is True
    finally:
        w.stop()


def test_los_programas_de_atajos_se_reconocen_sin_leer_la_pantalla():
    class NoTree(FakeReader):
        def snapshot(self, hwnd, kinds=None):
            raise AssertionError("un perfil de atajos no lee el árbol")

    keys = Keys()
    w = Watcher(FakeSystem(exe="C:/Users/yo/AppData/Local/Programs/Microsoft VS Code/Code.exe"), keys,
                reader=NoTree(None), profiles=registry())
    data = w.refresh()
    assert data["kind"] == "code" and data["items"] == [] and data["editable"] is False
    ids = [a["id"] for a in data["actions"]]
    assert ids[:4] == ["new", "open", "open_folder", "save"]
    assert w.action("open_folder") is True  # Ctrl+K y luego Ctrl+O: dos pasos
    assert w.action("quick_open") is True
    assert keys.pressed == [("k", ("ctrl",)), ("o", ("ctrl",)), ("p", ("ctrl",))]
    assert next(a for a in data["actions"] if a["id"] == "quick_open")["type"] is True


def test_cada_programa_de_la_tabla_tiene_sus_botones_y_los_comunes_valen_en_cualquier_sitio():
    kinds = {p.kind: p for p in shortcuts.PROFILES}
    assert set(kinds) == {"notepad", "code", "explorer"}
    assert kinds["notepad"].matches("notepad.exe") and kinds["explorer"].matches("explorer.exe")
    assert not kinds["notepad"].matches("msedge.exe")
    for profile in kinds.values():
        ids = [a.id for a in profile.actions]
        assert len(ids) == len(set(ids)), profile.kind
    keys = Keys()
    w = Watcher(FakeSystem(exe="C:/otro/programa.exe"), keys, reader=FakeReader(Tree(WINDOW, [])), profiles=registry())
    data = w.refresh()
    assert data["kind"] == "generic" and data["actions"] == []
    assert w.action("c_paste") is True and w.action("c_save") is True
    assert keys.pressed == [("v", ("ctrl",)), ("s", ("ctrl",))]
