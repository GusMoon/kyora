"""Los modelos holograma del reactor (ver docs/design/designSystem.md, «El holograma que cambia»): donde antes iba la lechuza, un
objeto pequeño que cambia con lo que se está viendo en los paneles.

    pc · server · images · audio · video · docs · folder · music · family · map

Se pintan con el pincel isométrico (isoInk.py: un solo color, caras de cristal, aristas con resplandor) y se mueven como los
demás dibujos holograma (holoArt.py: el brillo respira y una franja de luz los recorre). Una foto elegida se ve **ella misma**
hecha holograma: en azul, con líneas de barrido y las esquinas marcadas (`photo_image`).

`Slot` guarda cuál se ve y lo cambia con un barrido: el nuevo se va encendiendo de abajo arriba.
"""
import math

from PySide6.QtCore import QPointF, QRectF, QSize, Qt
from PySide6.QtGui import (
    QColor,
    QImage,
    QImageReader,
    QPainter,
    QPainterPath,
    QPolygonF,
)

from kyora.ui.holoArt import Art
from kyora.ui.isoInk import Iso, Mat, box, ngon

BODY = Mat(38, 18, 30, 0, 190)  # sin cuerpo oscuro: detrás se ve el fondo
PALE = Mat(74, 40, 60, 0, 230)
SOLID = Mat(46, 24, 36, 120, 210)  # lo que sí tapa un poco lo de detrás
LIVE = Mat(130, 80, 160, 0, 255)
CHANGE_S = 0.55  # lo que tarda en cambiar de modelo
PROBE = 2.0  # los píxeles por unidad con los que se mide un modelo la primera vez
PHOTO_SIDE = 420  # el lado mayor de una foto hecha holograma


# ---------------------------------------------------------------- los modelos, en unidades

def _plane(iso, transform, draw):
    iso.p.save()
    iso.p.setTransform(transform, True)
    draw(iso.p)
    iso.p.restore()


def _pc(iso):
    iso.prism(box(-30, -20, 8, -8, 2), 0, 2, BODY)  # el teclado
    for b in (-17, -14, -11):
        iso.stroke([iso.at(-27, b, 2), iso.at(5, b, 2)], 120)
    iso.prism(box(-18, 6, -4, 16, 2), 0, 2, PALE)
    iso.prism(box(-13, 9, -9, 13), 2, 12, BODY)
    iso.prism(box(-36, 9, 14, 12), 12, 44, SOLID, glow=0.7)

    def screen(p):
        p.setPen(iso.pen(210))
        p.setBrush(iso.ink(34))
        p.drawRect(QRectF(2, 2, 46, 28))
        p.setPen(iso.pen(250, 1.2))
        p.drawEllipse(QPointF(15, 16), 8, 8)
        p.drawEllipse(QPointF(15, 16), 4, 4)
        for i, wide in enumerate((17, 12, 15, 8)):
            p.fillRect(QRectF(28, 8 + i * 5, wide, 1.8), iso.ink(210))

    _plane(iso, iso.on_left(-36, 9, 44), screen)
    iso.prism(box(22, -4, 38, 26, 1.5), 0, 40, SOLID, glow=0.7)  # la torre

    def front(p):
        p.setPen(iso.pen(235, 1.1))
        p.setBrush(iso.ink(40))
        for y in (9, 22):
            p.drawEllipse(QPointF(8, y), 5, 5)
            p.drawEllipse(QPointF(8, y), 1.8, 1.8)
        for i in range(3):
            p.drawLine(QPointF(3, 31 + i * 2.6), QPointF(13, 31 + i * 2.6))

    _plane(iso, iso.on_left(22, -4, 40), front)


def _server(iso):
    for level, lit in enumerate((5, 3, 6)):
        low = level * 15
        iso.prism(box(-24, -24, 24, 24, 6), low, low + 10, SOLID, glow=0.8 if level == 2 else 0.35)

        def bays(p, lit=lit):
            for i in range(8):
                p.fillRect(QRectF(5 + i * 3.4, 3, 2.2, 4), iso.ink(230 if i < lit else 60))
            p.setPen(iso.pen(250))
            p.setBrush(iso.ink(230))
            p.drawEllipse(QPointF(41, 5), 1.2, 1.2)

        _plane(iso, iso.on_left(-24, -24, low + 10), bays)
    iso.prism(ngon(0, 0, 12, 24), 40, 43, PALE)
    iso.halo(iso.at(0, 0, 43), 20, 80, 0.5)
    iso.stroke([iso.at(a, b, 40) for a, b in ngon(0, 0, 17, 36)], 200, closed=True)


def _landscape(iso, p, w, h):
    """Un paisaje: el sol y dos montañas."""
    p.setPen(iso.pen(200))
    p.setBrush(iso.ink(30))
    p.drawRect(QRectF(0, 0, w, h))
    p.setPen(iso.pen(250, 1.2))
    p.setBrush(iso.ink(120))
    p.drawEllipse(QPointF(w * 0.27, h * 0.3), h * 0.11, h * 0.11)
    p.setBrush(iso.ink(80))
    p.drawPolygon(QPolygonF([QPointF(0, h), QPointF(w * 0.33, h * 0.48), QPointF(w * 0.6, h)]))
    p.drawPolygon(QPolygonF([QPointF(w * 0.34, h), QPointF(w * 0.66, h * 0.3), QPointF(w, h * 0.86), QPointF(w, h)]))


def _images(iso):
    iso.prism(box(-26, 22, 26, 24), 8, 46, BODY)
    iso.prism(box(-28, 8, 28, 10), 4, 44, BODY)
    iso.prism(box(-30, -8, 30, -5), 0, 42, SOLID, glow=0.9)
    _plane(iso, iso.on_left(-26, -8, 38), lambda p: _landscape(iso, p, 52, 34))


def _audio(iso):
    for k, tall in enumerate((8, 16, 11, 26, 36, 22, 42, 30, 18, 34, 14, 22, 9)):
        a = -36 + k * 6
        iso.prism(box(a, -4, a + 3.4, 4, 0.8), 22 - tall / 2, 22 + tall / 2, SOLID if k % 3 else PALE, glow=0.5)
    iso.stroke([iso.at(a, b, -2) for a, b in box(-42, -11, 45, 11, 6)], 150, closed=True)
    iso.stroke([iso.at(a, b, -2) for a, b in box(-46, -15, 49, 15, 8)], 80, closed=True)


def _video(iso):
    iso.prism(box(-20, -8, 20, 8, 3), 0, 3, PALE)
    for a in (-12, 12):
        iso.prism(box(a - 1.5, -1.5, a + 1.5, 1.5), 3, 6, BODY)
    iso.prism(box(-32, -2, 32, 2), 6, 46, SOLID, glow=0.9)

    def screen(p):
        p.setPen(iso.pen(200))
        p.setBrush(iso.ink(30))
        p.drawRect(QRectF(8, 3, 48, 34))
        for i in range(9):  # las perforaciones de la película
            for x in (2, 59):
                p.fillRect(QRectF(x, 3 + i * 4, 3, 2.2), iso.ink(200))
        p.setPen(iso.pen(255, 1.3))
        p.setBrush(iso.ink(150))
        p.drawPolygon(QPolygonF([QPointF(26, 10), QPointF(42, 19), QPointF(26, 28)]))
        p.fillRect(QRectF(12, 32, 40, 1.4), iso.ink(90))
        p.fillRect(QRectF(12, 32, 17, 1.4), iso.ink(255))

    _plane(iso, iso.on_left(-32, -2, 46), screen)


def _docs(iso):
    for level in range(3):
        h = level * 12
        sheet = [(-24, -18), (24, -18), (24, 18), (-15, 18), (-24, 9)]
        iso.prism(sheet, h, h + 1.4, SOLID, glow=0.9 if level == 2 else 0.3)

        def lines(p, top=level == 2):
            for i, wide in enumerate((30, 38, 34, 38, 22)):
                p.fillRect(QRectF(5, 8 + i * 5.2, wide, 1.5), iso.ink(225 if top else 90))

        _plane(iso, iso.on_top(-24, 18, h + 1.4), lines)


def _folder(iso):
    back = [(-28, 0), (28, 0), (28, 36), (-6, 36), (-10, 41), (-28, 41)]
    iso.along_b(back, 6, 9, BODY)
    for b, tall in ((3.5, 38), (1, 35)):  # las hojas que asoman
        iso.prism(box(-23, b, 23, b + 0.8), 3, tall, BODY)
    iso.along_b([(-28, 0), (28, 0), (28, 29), (-28, 29)], -5, -2, SOLID)

    def label(p):
        p.fillRect(QRectF(5, 20, 20, 2), iso.ink(220))
        p.fillRect(QRectF(5, 24, 13, 1.6), iso.ink(120))

    _plane(iso, iso.on_left(-28, -5, 29), label)


def _music(iso):
    iso.prism(ngon(0, 0, 32, 44), 0, 2.4, SOLID, glow=0.8)
    for radius in (26, 21, 16):
        iso.stroke([iso.at(a, b, 2.4) for a, b in ngon(0, 0, radius, 40)], 120, closed=True)
    iso.prism(ngon(0, 0, 10, 28), 2.4, 3.6, PALE)
    iso.prism(ngon(0, 0, 2, 12), 3.6, 5, LIVE)

    def note(p):
        p.setPen(iso.pen(255, 1.3))
        p.setBrush(iso.ink(130))
        path = QPainterPath()
        path.setFillRule(Qt.WindingFill)
        path.addEllipse(QPointF(6, 32), 5.5, 4)
        path.addEllipse(QPointF(28, 28), 5.5, 4)
        path.addPolygon(QPolygonF([QPointF(9.5, 32), QPointF(9.5, 6), QPointF(33.5, 2), QPointF(33.5, 28), QPointF(31, 28),
                                   QPointF(31, 10.4), QPointF(12, 13.5), QPointF(12, 32), QPointF(9.5, 32)]))
        p.drawPath(path.simplified())

    _plane(iso, iso.on_left(-20, 0, 46), note)


def _person(iso, a, b, size):
    iso.prism(ngon(a, b, 11 * size, 20), 0, 3, PALE)
    iso.prism(ngon(a, b, 8 * size, 20), 3, 20 * size, SOLID, glow=0.6)
    at, r = iso.at(a, b, 31 * size), 7.2 * size * iso.u
    iso.halo(at, 12 * size, 60)
    iso.p.setPen(iso.pen(250, 1.2))
    iso.p.setBrush(iso.ink(60))
    iso.p.drawEllipse(at, r, r)
    iso.p.setBrush(Qt.NoBrush)
    iso.p.drawEllipse(at, r * 0.42, r)
    iso.p.drawLine(QPointF(at.x() - r, at.y()), QPointF(at.x() + r, at.y()))


def _family(iso):
    iso.stroke([iso.at(a, b, 0) for a, b in ngon(0, 0, 38, 48)], 120, closed=True)
    _person(iso, -2, 20, 0.9)
    _person(iso, -22, -4, 1.0)
    _person(iso, 20, -8, 1.12)


def _map(iso):
    iso.prism(box(-32, -32, 32, 32, 4), 0, 2.5, SOLID, glow=0.8)

    def streets(p):
        p.setPen(iso.pen(140))
        for i in range(1, 6):
            p.drawLine(QPointF(i * 10.6, 1), QPointF(i * 10.6, 63))
            p.drawLine(QPointF(1, i * 10.6), QPointF(63, i * 10.6))
        p.setPen(iso.pen(235, 2.2))
        p.drawPolyline(QPolygonF([QPointF(2, 52), QPointF(20, 44), QPointF(30, 24), QPointF(62, 14)]))

    _plane(iso, iso.on_top(-32, 32, 2.5), streets)
    base, u = iso.at(0, 0, 2.5), iso.u
    iso.halo(base, 14, 90, 0.5)
    top = base - QPointF(0, 30 * u)  # la chincheta, de pie
    pin = QPainterPath(base)
    pin.cubicTo(base + QPointF(-3 * u, -12 * u), top + QPointF(-10 * u, 8 * u), top + QPointF(-10 * u, -3 * u))
    pin.arcTo(QRectF(top.x() - 10 * u, top.y() - 13 * u, 20 * u, 20 * u), 180, -180)
    pin.cubicTo(top + QPointF(10 * u, 8 * u), base + QPointF(3 * u, -12 * u), base)
    iso.p.setPen(iso.pen(255, 1.3))
    iso.p.setBrush(iso.ink(110))
    iso.p.drawPath(pin)
    iso.p.setBrush(iso.ink(230))
    iso.p.drawEllipse(top + QPointF(0, -3 * u), 3.6 * u, 3.6 * u)


KINDS = {"pc": _pc, "server": _server, "images": _images, "audio": _audio, "video": _video, "docs": _docs, "folder": _folder,
         "music": _music, "family": _family, "map": _map}


# ---------------------------------------------------------------- de unidades a píxeles

EDGE = 2  # píxeles de margen: los bordes suavizados no se cortan
_boxes = {}  # {modelo: lo que ocupa, en unidades}


def _draw(kind, size, origin, unit, holo):
    image = QImage(size, QImage.Format_ARGB32_Premultiplied)
    image.fill(Qt.transparent)
    p = QPainter(image)
    p.setRenderHint(QPainter.Antialiasing)
    KINDS[kind](Iso(p, unit, origin, holo))
    p.end()
    return image


def model_box(kind):
    """Lo que ocupa un modelo, en unidades desde su origen: se pinta una vez y se mira qué píxeles tocó."""
    if kind not in _boxes:
        side = 400
        image = _draw(kind, QSize(side, side), QPointF(side / 2, side / 2), PROBE, "#ffffff")
        data, line = bytes(image.constBits()), image.bytesPerLine()
        rows = [y for y in range(side) if any(data[y * line + 3:(y + 1) * line:4])]
        columns = [x for x in range(side) if any(data[x * 4 + 3::line])]
        _boxes[kind] = QRectF((columns[0] - side / 2) / PROBE, (rows[0] - side / 2) / PROBE,
                              (columns[-1] - columns[0] + 1) / PROBE, (rows[-1] - rows[0] + 1) / PROBE)
    return _boxes[kind]


def model_image(kind, width, height, holo):
    """El modelo `kind`, tan grande como quepa en `width` × `height` píxeles, sin más aire que el de los bordes suaves."""
    room = model_box(kind)
    unit = max(min((width - 2 * EDGE) / room.width(), (height - 2 * EDGE) / room.height()), 0.1)
    size = QSize(max(math.ceil(room.width() * unit + 2 * EDGE), 1), max(math.ceil(room.height() * unit + 2 * EDGE), 1))
    return _draw(kind, size, QPointF(EDGE - room.x() * unit, EDGE - room.y() * unit), unit, holo)


def photo_image(path, holo):
    """La foto `path` hecha holograma: en azul, más transparente cuanto más oscura, con líneas de barrido y las esquinas
    marcadas. None si no se puede leer."""
    reader = QImageReader(path)
    reader.setAutoTransform(True)
    size = reader.size()
    if size.isValid():
        reader.setScaledSize(size.scaled(PHOTO_SIDE, PHOTO_SIDE, Qt.KeepAspectRatio))
    picture = reader.read()
    if picture.isNull():
        return None
    if max(picture.width(), picture.height()) > PHOTO_SIDE:
        picture = picture.scaled(PHOTO_SIDE, PHOTO_SIDE, Qt.KeepAspectRatio, Qt.SmoothTransformation)
    grey = picture.convertToFormat(QImage.Format_Grayscale8)
    tone, table = QColor(holo), []
    for i in range(256):
        light = i / 255
        lift = light * light * 0.75  # lo más claro tira a blanco azulado
        color = [round(c + (255 - c) * lift) for c in (tone.red(), tone.green(), tone.blue())]
        table.append(QColor(*color, round(46 + 196 * light)).rgba())
    lit = QImage(bytes(grey.constBits()), grey.width(), grey.height(), grey.bytesPerLine(), QImage.Format_Indexed8)
    lit.setColorTable(table)
    out = lit.convertToFormat(QImage.Format_ARGB32_Premultiplied)
    w, h = out.width(), out.height()
    p = QPainter(out)
    p.setCompositionMode(QPainter.CompositionMode_DestinationOut)
    for y in range(0, h, 4):
        p.fillRect(0, y, w, 1, QColor(0, 0, 0, 90))
    p.setCompositionMode(QPainter.CompositionMode_SourceOver)
    p.setPen(tone)
    p.drawRect(0, 0, w - 1, h - 1)
    arm, thick = max(w, h) // 9, 5
    for x, y in ((0, 0), (1, 0), (0, 1), (1, 1)):
        p.fillRect(x * (w - arm), y * (h - thick), arm, thick, tone)
        p.fillRect(x * (w - thick), y * (h - arm), thick, arm, tone)
    p.end()
    return out


class Model(Art):
    """Un modelo como dibujo: se vuelve a trazar para cada tamaño (sus líneas son siempre finas)."""

    def __init__(self, kind, holo, seed=1.4):
        super().__init__(kind, seed)
        self.holo = holo

    def source(self):
        if self._source is None:
            room = model_box(self.name)
            self._source = QImage(max(round(room.width() * 8), 1), max(round(room.height() * 8), 1), QImage.Format_Mono)
        return self._source  # solo dice la proporción

    def scaled(self, width, height):
        return model_image(self.name, width, height, self.holo)


class Photo(Art):
    """Una foto hecha holograma."""

    def __init__(self, image, seed=1.4):
        super().__init__("photo", seed)
        self._source = image


class Slot:
    """El sitio del holograma: cuál se ve y el barrido con que cambia."""

    def __init__(self):
        self.key, self.art, self._since = None, None, -CHANGE_S

    def show(self, kind, photo, holo, now):
        """Pone el modelo `kind` o, si se puede leer, la foto `photo`."""
        kind = kind if kind in KINDS else "pc"
        key = (kind, photo or "", str(holo))
        if key == self.key:
            return
        first, self.key = self.key is None, key
        image = photo_image(photo, holo) if photo else None
        self.art = Photo(image) if image is not None else Model(kind, holo)
        self._since = now - CHANGE_S if first else now

    def share(self, now):
        """Cuánto (0 a 1) se ha encendido el modelo de ahora."""
        return max(0.0, min((now - self._since) / CHANGE_S, 1.0))

    def paint(self, p, area, now, dpr=1.0, boost=0.0):
        if self.art is None:
            return
        share = self.share(now)
        if share >= 1.0:
            self.art.paint(p, area, now, dpr, boost)
            return
        rect = self.art.rect(area)
        edge = rect.bottom() - rect.height() * share
        p.save()
        p.setClipRect(QRectF(area.x(), edge, area.width(), area.bottom() - edge + 1))
        self.art.paint(p, area, now, dpr, max(boost, 0.7 * (1 - share)))
        p.restore()
        p.fillRect(QRectF(rect.x(), edge - 1, rect.width(), 1.6), QColor(self.key[2]))
