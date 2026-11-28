"""Compara el dibujo con la imagen de referencia y saca PNG. Es una herramienta de calco: el avatar no la usa.

La referencia solo se lee de la ruta que se pase con `--ref`; las salidas van fuera del repositorio.
"""
from pathlib import Path

from PySide6.QtCore import QRect, QRectF, Qt
from PySide6.QtGui import QColor, QImage, QPainter

from kyora.core.avatar_motion import STILL, AvatarState, Pose
from kyora.ui.avatar.art.spec import CANVAS
from kyora.ui.avatar.renderer import AvatarRenderer

REGIONS = {  # (x, y, ancho, alto) en el dibujo
    "full": (0, 0, 1024, 1024), "face": (290, 150, 440, 480), "eyes": (360, 270, 330, 160),
    "mouth": (440, 440, 200, 140), "choker": (330, 530, 360, 260), "hand": (480, 540, 420, 484),
    "hair_left": (0, 90, 460, 800), "hair_right": (560, 90, 464, 800), "jacket_left": (0, 540, 430, 484),
    "jacket_right": (600, 540, 424, 484),
}
SILHOUETTE_LEVEL = 40  # en la referencia, lo más brillante que esto es figura; lo demás, fondo negro
SAMPLE = 256  # lado al que se reducen las dos imágenes para medir


def render(size=CANVAS, pose=STILL, renderer=None, background="#000000"):
    renderer = renderer or AvatarRenderer()
    image = QImage(size, size, QImage.Format_ARGB32_Premultiplied)
    image.fill(QColor(background) if background else Qt.transparent)
    p = QPainter(image)
    renderer.prepare(size)
    renderer.paint(p, QRectF(0, 0, size, size), pose)
    p.end()
    return image


def load_reference(path):
    image = QImage(str(path))
    if image.isNull():
        raise SystemExit(f"no se pudo leer la referencia: {path}")
    return image.scaled(CANVAS, CANVAS, Qt.IgnoreAspectRatio, Qt.SmoothTransformation).convertToFormat(
        QImage.Format_RGB32)


def difference(a, b):
    image = a.convertToFormat(QImage.Format_RGB32)
    p = QPainter(image)
    p.setCompositionMode(QPainter.CompositionMode_Difference)
    p.drawImage(0, 0, b)
    p.end()
    return image


def _small(image):
    return image.scaled(SAMPLE, SAMPLE, Qt.IgnoreAspectRatio, Qt.SmoothTransformation).convertToFormat(
        QImage.Format_ARGB32)


def _background(image):
    """El fondo de la referencia: lo oscuro que toca los bordes de arriba y los lados (lo oscuro de dentro es figura)."""
    def dark(x, y):
        c = image.pixelColor(x, y)
        return max(c.red(), c.green(), c.blue()) <= SILHOUETTE_LEVEL

    pending = [(x, 0) for x in range(SAMPLE)] + [(x, y) for x in (0, SAMPLE - 1) for y in range(SAMPLE)]
    found = set()
    while pending:
        x, y = pending.pop()
        if (x, y) in found or not (0 <= x < SAMPLE and 0 <= y < SAMPLE) or not dark(x, y):
            continue
        found.add((x, y))
        pending += [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]
    return found


def metrics(reference):
    """(coincidencia de silueta 0-1, diferencia media de color 0-255) del dibujo quieto contra la referencia."""
    renderer = AvatarRenderer()
    renderer.glow = False
    alpha = _small(render(renderer=renderer, background=None))
    ours, theirs = _small(render()), _small(reference)
    background = _background(theirs)
    both = either = total = 0
    for y in range(SAMPLE):
        for x in range(SAMPLE):
            a, b = ours.pixelColor(x, y), theirs.pixelColor(x, y)
            mine = alpha.pixelColor(x, y).alpha() > 127
            real = (x, y) not in background
            both += mine and real
            either += mine or real
            total += abs(a.red() - b.red()) + abs(a.green() - b.green()) + abs(a.blue() - b.blue())
    return (both / either if either else 1.0), total / (3 * SAMPLE * SAMPLE)


def side_by_side(images, labels, height):
    scaled = [i.scaledToHeight(height, Qt.SmoothTransformation) for i in images]
    gap, top = 8, 22
    canvas = QImage(sum(i.width() for i in scaled) + gap * (len(scaled) - 1), height + top, QImage.Format_RGB32)
    canvas.fill(QColor("#303030"))
    p = QPainter(canvas)
    p.setPen(QColor("#ffffff"))
    x = 0
    for image, label in zip(scaled, labels):
        p.drawText(x + 4, 15, label)
        p.drawImage(x, top, image)
        x += image.width() + gap
    p.end()
    return canvas


def compare(reference_path, out, region=None, zoom=1.0, diff=True):
    """Guarda `<región>.png` con referencia, dibujo y diferencia lado a lado. Devuelve las rutas escritas."""
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    reference, ours = load_reference(reference_path), render()
    written = []
    for name in [region] if region else REGIONS:
        rect = QRect(*REGIONS[name])
        crops = [reference.copy(rect), ours.copy(rect)]
        labels = ["referencia", "dibujo"]
        if diff:
            crops.append(difference(crops[0], crops[1]))
            labels.append("diferencia")
        height = round(min(rect.height() * max(zoom, 1.0), 1400))
        path = out / f"{name}.png"
        side_by_side(crops, labels, height).save(str(path))
        written.append(path)
    return written


def sheet(out):
    """Las poses extremas en una sola imagen, para buscar huecos entre capas."""
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    poses = {
        "quieto": STILL, "ojos cerrados": Pose(lid=1.0), "boca abierta": Pose(mouth=1.0),
        "mezcla izquierda": Pose(torso=4, head=2.8, sway=-1.2, lock=-0.5, earring=-1.5, gaze_x=-8, gaze_y=4),
        "mezcla derecha": Pose(torso=-4, head=-2.8, sway=1.2, lock=0.5, earring=1.5, gaze_x=8, gaze_y=-7,
                               brow_l=-6, brow_r=1),
        AvatarState.LISTENING.value: Pose(brow_l=-5, brow_r=-5, glow_color="#9cff3a", glow=0.85),
    }
    images = [render(512, pose) for pose in poses.values()]
    rows = [side_by_side(images[i:i + 3], list(poses)[i:i + 3], 512) for i in range(0, len(images), 3)]
    canvas = QImage(max(r.width() for r in rows), sum(r.height() for r in rows), QImage.Format_RGB32)
    canvas.fill(QColor("#303030"))
    p = QPainter(canvas)
    y = 0
    for row in rows:
        p.drawImage(0, y, row)
        y += row.height()
    p.end()
    path = out / "poses.png"
    canvas.save(str(path))
    return path
