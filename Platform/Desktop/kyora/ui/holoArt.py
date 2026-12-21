"""Los dibujos holograma de Kyora (ver docs/design/designSystem.md, «El reactor»): la K del centro y el rótulo «Kyora
Ecosystem». Son las imágenes originales, ya recortadas con tools/recortarHolograma.py: aquí no se redibujan, ni se deforman,
ni se les cambia el color. Los modelos que cambian (holoModels.py) se mueven igual.

Lo que se les da es vida: el brillo respira, una franja de luz los recorre de arriba abajo y, muy de vez en cuando, un par
de franjas saltan de lado un instante, como un proyector que parpadea.
"""
import logging
import math
from pathlib import Path

from PySide6.QtCore import QPointF, QRectF, QSizeF, Qt
from PySide6.QtGui import QImage, QPainter, QPixmap

from kyora.ui.hologram import noise

log = logging.getLogger("kyora.ui")

FOLDER = Path(__file__).parent / "assets" / "hologram"
MARK, ECOSYSTEM = "kyoraMark", "ecosystem"
BREATH_S, SWEEP_S = 4.6, 6.0  # lo que tarda en respirar y en pasar la franja de luz
GLITCH_EVERY, GLITCH_S = 9.0, 0.14  # cada cuánto salta y lo que dura
STRIPS = 14


def fit(size, box):
    """`size` (ancho y alto) tan grande como quepa en `box`, centrado y sin deformar."""
    box = QRectF(box)
    if size.width() <= 0 or size.height() <= 0:
        return QRectF(box.center(), QSizeF(0, 0))
    scale = min(box.width() / size.width(), box.height() / size.height())
    w, h = size.width() * scale, size.height() * scale
    return QRectF(box.center().x() - w / 2, box.center().y() - h / 2, w, h)


def breath(now, seed=0.0):
    """El brillo (0,86 a 1) del dibujo en el segundo `now`."""
    return 0.93 + 0.07 * math.sin(2 * math.pi * now / BREATH_S + seed)


def glitching(now, seed=0.0):
    """¿Está saltando ahora? Un instante cada `GLITCH_EVERY` segundos (cada dibujo a su hora)."""
    return (now + seed * 2.7) % GLITCH_EVERY > GLITCH_EVERY - GLITCH_S


class Art:
    """Un dibujo: `paint(p, caja, now)`. Guarda la última versión ya reducida (reducirla bien en cada cuadro saldría caro)."""

    def __init__(self, name, seed=0.0):
        self.name, self.seed = name, seed
        self._source = None  # se lee la primera vez que se pinta
        self._scaled = None  # ((ancho, alto) en píxeles de pantalla, pixmap)

    def source(self):
        if self._source is None:
            self._source = QImage(str(FOLDER / f"{self.name}.png"))
            if self._source.isNull():
                log.warning("No se pudo leer el dibujo %s", self.name)
        return self._source

    def rect(self, box):
        """El sitio que ocupa dentro de `box`."""
        return fit(QSizeF(self.source().size()), box)

    def pixmap(self, rect, dpr):
        size = (max(round(rect.width() * dpr), 1), max(round(rect.height() * dpr), 1))
        if self._scaled is None or self._scaled[0] != size:
            pix = QPixmap.fromImage(self.scaled(*size))
            pix.setDevicePixelRatio(dpr)
            self._scaled = (size, pix)
        return self._scaled[1]

    def scaled(self, width, height):
        """El dibujo a ese tamaño, en píxeles de pantalla."""
        image = self.source().convertToFormat(QImage.Format_ARGB32_Premultiplied)
        return image.scaled(width, height, Qt.IgnoreAspectRatio, Qt.SmoothTransformation)

    def paint(self, p, box, now, dpr=1.0, boost=0.0):
        """Lo pinta en `box`. `boost` (0 a 1): luz de más (el cursor encima, la música)."""
        if self.source().isNull():
            return
        rect = self.rect(box)
        pix = self.pixmap(rect, dpr)
        at = QPointF(round(rect.x() * dpr) / dpr, round(rect.y() * dpr) / dpr)
        base = p.opacity()
        p.save()
        p.setOpacity(base * min(breath(now, self.seed) + boost, 1.0))
        if glitching(now, self.seed):
            self._paint_torn(p, pix, at, rect, now, dpr)
        else:
            p.drawPixmap(at, pix)
        p.setCompositionMode(QPainter.CompositionMode_Plus)
        if boost > 0.01:
            p.setOpacity(base * min(boost, 1.0) * 0.45)
            p.drawPixmap(at, pix)
        self._paint_sweep(p, pix, at, rect, now, dpr, base)
        p.restore()

    def _paint_sweep(self, p, pix, at, rect, now, dpr, base):
        """La franja de luz que baja: el propio dibujo, sumado, en tres bandas que se apagan hacia los bordes."""
        share = (now / SWEEP_S + self.seed * 0.31) % 1.0
        tall = rect.height() * 0.16
        top = share * (rect.height() + tall * 2) - tall
        for inset, light in ((0.0, 0.12), (0.2, 0.16), (0.38, 0.22)):
            y0 = max(top + tall * inset, 0.0)
            y1 = min(top + tall * (1 - inset), rect.height())
            if y1 - y0 >= 1:
                p.setOpacity(base * light)
                p.drawPixmap(QPointF(at.x(), at.y() + y0), pix, QRectF(0, y0 * dpr, pix.width(), (y1 - y0) * dpr))

    @staticmethod
    def _paint_torn(p, pix, at, rect, now, dpr):
        """El salto: el dibujo en franjas, unas pocas corridas de lado."""
        tick, tall = int(now * 30), pix.height() / STRIPS
        for i in range(STRIPS):
            n = noise(i * 7 + 3, tick)
            shift = (n - 0.85) * rect.width() * 0.35 if n > 0.85 else 0.0
            p.drawPixmap(QPointF(at.x() + shift, at.y() + i * tall / dpr), pix, QRectF(0, i * tall, pix.width(), tall))
