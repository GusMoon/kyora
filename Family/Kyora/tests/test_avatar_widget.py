"""El dibujo del avatar y su pieza de interfaz (fuera de pantalla): capas, píxeles y cuándo trabaja."""
import re
from pathlib import Path

from PySide6.QtCore import QRectF, Qt
from PySide6.QtGui import QColor, QImage, QPainter
from PySide6.QtWidgets import QApplication

from kyora.core.avatar_motion import STILL, AvatarState, Pose
from kyora.core.avatar_path import bounds, parse
from kyora.ui.avatar import art
from kyora.ui.avatar.compare import render
from kyora.ui.avatar.renderer import AvatarRenderer
from kyora.ui.avatar.widget import AvatarWidget

app = QApplication.instance() or QApplication([])
PACKAGE = Path(__file__).parent.parent / "kyora" / "ui" / "avatar"
SIDE = 384


def all_shapes():
    poses = (STILL, Pose(lid=1.0, mouth=1.0), Pose(lid=0.5, mouth=0.4, gaze_x=8, gaze_y=-8, brow_l=-6))
    for group in art.GROUPS:
        if callable(group.shapes):
            for pose in poses:
                yield from group.shapes(pose)
        else:
            yield from group.shapes


def changed_box(a, b):
    """El rectángulo (en unidades del dibujo) donde dos imágenes difieren."""
    points = [(x, y) for y in range(0, a.height(), 2) for x in range(0, a.width(), 2)
              if a.pixel(x, y) != b.pixel(x, y)]
    assert points, "las dos imágenes son iguales"
    k = 1024 / a.width()
    xs, ys = [p[0] * k for p in points], [p[1] * k for p in points]
    return min(xs), min(ys), max(xs), max(ys)


def test_every_path_parses_and_stays_near_the_canvas():
    for shape in all_shapes():
        for d in filter(None, (shape.d, shape.clip)):
            assert parse(d)
            left, top, right, bottom = bounds(d)
            assert left > -80 and top > -80 and right < 1110 and bottom < 1110, d[:60]


def test_every_color_is_valid():
    for shape in all_shapes():
        colors = [shape.color]
        if isinstance(shape.fill, str):
            colors.append(shape.fill)
        elif shape.fill is not None:
            colors += [color for _, color in shape.fill.stops]
        for color in colors:
            assert re.fullmatch(r"#(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})", color), color


def test_group_names_are_unique():
    names = [g.name for g in art.GROUPS]
    assert len(names) == len(set(names))


def test_the_avatar_is_drawn_only_with_code():
    assert not [p for p in PACKAGE.rglob("*") if p.is_file() and p.suffix not in (".py", ".pyc")]
    for path in PACKAGE.rglob("*.py"):
        if path.name != "compare.py":  # la única que lee imágenes: la referencia, para comparar
            assert not re.search(r"QPixmap\(|QSvg|\.(png|jpe?g|webp|svg)['\"]", path.read_text(encoding="utf-8")), path


def test_corners_are_transparent_and_the_face_is_painted():
    image = render(SIDE, background=None)
    assert image.pixelColor(2, 2).alpha() == 0 and image.pixelColor(SIDE - 3, 2).alpha() == 0
    face = image.pixelColor(int(545 * SIDE / 1024), int(260 * SIDE / 1024))
    assert face.alpha() == 255 and face.red() > 180 and face.green() > 140


def test_blinking_only_changes_the_eyes():
    renderer = AvatarRenderer()
    left, top, right, bottom = changed_box(render(SIDE, STILL, renderer), render(SIDE, Pose(lid=1.0), renderer))
    assert left > 360 and right < 700 and top > 320 and bottom < 400


def test_speaking_only_changes_the_mouth():
    renderer = AvatarRenderer()
    left, top, right, bottom = changed_box(render(SIDE, STILL, renderer), render(SIDE, Pose(mouth=1.0), renderer))
    assert left > 455 and right < 610 and top > 490 and bottom < 575


def test_dirty_rect_is_small_for_the_face_and_whole_for_breathing():
    renderer, target = AvatarRenderer(), QRectF(0, 0, SIDE, SIDE)
    renderer.prepare(SIDE)
    assert renderer.dirty_rect(STILL, Pose(torso=0.01), target) is None
    face = renderer.dirty_rect(STILL, Pose(lid=1.0), target)
    assert face.height() < SIDE / 2
    assert renderer.dirty_rect(STILL, Pose(torso=3.0), target) == target.toAlignedRect()


def test_layers_are_painted_once_per_size():
    renderer = AvatarRenderer()
    image = QImage(SIDE, SIDE, QImage.Format_ARGB32_Premultiplied)
    for torso in (0.0, 2.0, 4.0):
        image.fill(Qt.black)
        p = QPainter(image)
        renderer.paint(p, QRectF(0, 0, SIDE, SIDE), Pose(torso=torso))
        p.end()
    assert renderer.builds == 1
    renderer.prepare(SIDE // 2)
    assert renderer.builds == 2


def test_widget_only_works_while_visible():
    widget = AvatarWidget(seed=1)
    widget.resize(SIDE, SIDE)
    assert not widget.running()
    widget.show()
    app.processEvents()
    assert widget.running()
    widget.hide()
    assert not widget.running()
    widget.set_state(AvatarState.LISTENING)
    assert not widget.running()


def test_reduced_motion_has_no_timer_but_still_reacts():
    widget = AvatarWidget(animated=False)
    widget.resize(SIDE, SIDE)
    widget.show()
    app.processEvents()
    assert not widget.running()
    widget.set_state(AvatarState.SPEAKING)
    widget.set_level(1.0)
    assert not widget.running() and widget.pose.mouth == 1.0
    assert widget.grab().toImage().pixelColor(2, 2) != QColor("#ff00ff")
    widget.hide()


def test_widget_keeps_the_figure_square_and_at_the_bottom():
    widget = AvatarWidget()
    widget.resize(600, 400)
    assert widget.target() == QRectF(100, 0, 400, 400)
