"""El panel de carpetas del escritorio: carga tus carpetas, se mueve con las flechas, abre lo elegido, se cierra con
Esc o con su ✕ y entra deslizándose desde la izquierda (Qt fuera de pantalla)."""
from PySide6.QtCore import QEvent, QPointF, QRect, Qt
from PySide6.QtGui import QKeyEvent, QMouseEvent
from PySide6.QtWidgets import QApplication

from kyora.ui import hudscreen
from kyora.ui.files_panel import FilesPanel
from kyora.ui.theme import THEME

app = QApplication.instance() or QApplication([])
SIZE = (1536, 864)


class Screen:
    geometry = QRect(0, 0, *SIZE)
    dpr = 1.0


def folder(name, path):
    return {"kind": "path", "id": path, "name": name, "is_dir": True, "detail": ""}


def file(name, path):
    return {"kind": "path", "id": path, "name": name, "is_dir": False, "detail": "1 KB"}


TREE = {
    "C:/Docs": [folder("Fotos", "C:/Docs/Fotos"), file("plan.txt", "C:/Docs/plan.txt")],
    "C:/Docs/Fotos": [file("a.png", "C:/Docs/Fotos/a.png")],
}


def panel():
    hud = hudscreen.HudScreen(THEME, Screen(), lambda action, **k: None, wallpaper_path=lambda: "")
    opened, asked = [], []

    def children(path):
        asked.append(path)
        return TREE.get(path, [])

    files = FilesPanel(THEME, hud, lambda: {"roots": [folder("Documentos", "C:/Docs"), folder("Música", "C:/Mus")],
                                            "expanded": ["C:/Docs"]},
                       children, lambda row, ctrl: opened.append((row["id"], ctrl)))
    hud.attach_layer(files)
    hud.resize(*SIZE)
    return files, hud, opened, asked


def key(hud, k, mods=Qt.NoModifier):
    hud.keyPressEvent(QKeyEvent(QEvent.KeyPress, k, mods))


def test_it_opens_with_your_folders_and_documents_already_unfolded():
    files, _hud, _opened, asked = panel()
    assert files.isHidden() and not files.shown
    files.open()
    assert files.shown and not files.isHidden()
    names = [n["row"]["name"] for n in files.tree.nodes]
    assert names == ["Documentos", "Fotos", "plan.txt", "Música"] and asked == ["C:/Docs"]


def test_the_arrows_move_unfold_and_enter_opens_the_file():
    files, hud, opened, _asked = panel()
    files.open()
    key(hud, Qt.Key_Down)  # Fotos
    key(hud, Qt.Key_Right)  # se despliega
    assert [n["row"]["name"] for n in files.tree.nodes][:3] == ["Documentos", "Fotos", "a.png"]
    key(hud, Qt.Key_Down)
    key(hud, Qt.Key_Return)
    assert opened == [("C:/Docs/Fotos/a.png", False)]
    key(hud, Qt.Key_Up)
    key(hud, Qt.Key_Return, Qt.ControlModifier)  # Ctrl+Enter en una carpeta: en el Explorador
    assert opened[-1] == ("C:/Docs/Fotos", True)


def test_escape_and_its_cross_ask_to_close_it_and_it_goes_away():
    files, hud, _opened, _asked = panel()
    asked = []
    files.back.connect(lambda: asked.append(True))
    files.open()
    files.trace.settle()
    key(hud, Qt.Key_Escape)
    point = files.close_rect().center()
    for kind in (QEvent.MouseButtonPress, QEvent.MouseButtonRelease):
        QApplication.sendEvent(files, QMouseEvent(kind, QPointF(point), QPointF(point), Qt.LeftButton,
                                                  Qt.LeftButton, Qt.NoModifier))
    assert asked == [True, True]
    files.close()
    assert not files.shown and files.trace.leaving
    files.trace.settle()  # (en las pruebas no corre el tiempo)
    files._gone()
    assert files.isHidden()


def test_it_slides_in_from_the_left_into_the_column_under_the_clock():
    files, _hud, _opened, _asked = panel()
    files.open()
    files.trace._tween.stop()
    files.trace.drawn = 0.2
    files._drawn(0.2)
    assert files._moved().left() < files.panel_rect().left() and files.tree.isHidden()  # aún entrando
    files.trace.settle()
    assert files._moved() == files.panel_rect() and not files.tree.isHidden()
    assert files.tree.geometry().left() > files.panel_rect().left()
    assert not files.grab().isNull()


def test_a_click_outside_the_panel_belongs_to_the_desktop():
    files, _hud, _opened, _asked = panel()
    files.open()
    files.trace.settle()
    outside = QPointF(files.panel_rect().right() + 200, 300)
    event = QMouseEvent(QEvent.MouseButtonPress, outside, outside, Qt.LeftButton, Qt.LeftButton, Qt.NoModifier)
    files.mousePressEvent(event)
    assert not event.isAccepted()
