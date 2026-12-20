"""Tramado del fondo oscuro (ver Docs/DISEÑO.md, «Fondo HUD»).

Un degradado entre dos azules casi negros usa muy pocos de los 256 niveles de cada canal (de `#031326` a `#010409` hay unos
19) y, repartidos en mil píxeles, se ven como **anillos de medio centenar de píxeles de ancho**: el fondo parece pixelado.

La cura es pintar en 16 bits por canal (`Format_RGBA64_Premultiplied`: Qt conserva ahí el degradado entero) y, **antes** de
bajar a 8 bits, sumar un ruido finísimo de un nivel de ancho: cada píxel se redondea hacia un lado o hacia el otro según su
grano y el borde de cada anillo se deshace poco a poco (sumar el ruido después de bajar a 8 bits no sirve: el escalón de un
nivel entre dos anillos se queda). Es el tramado de toda la vida.

El ruido es el mismo mosaico siempre (sale de una semilla fija): quieto, sin parpadeos y con el mismo resultado en cada
prueba. Se suma en píxeles de verdad, así que con la escala de la pantalla no se estira ni se difumina.
"""
import random
from array import array

from PySide6.QtCore import QPoint, Qt
from PySide6.QtGui import QImage, QPainter

SIDE = 256  # el lado del mosaico, en píxeles de pantalla
SEED = 2026
LEVEL = 257  # un nivel de 8 bits, en unidades de 16 bits
_tile = None


def tile():
    """El mosaico de ruido (RGBA64): el mismo grano en los tres canales, de 0 a un nivel de 8 bits."""
    global _tile
    if _tile is None:
        rng = random.Random(SEED)
        data = array("H")
        for _ in range(SIDE * SIDE):
            grain = rng.randrange(LEVEL)
            data.extend((grain, grain, grain, 65535))
        _tile = QImage(data.tobytes(), SIDE, SIDE, SIDE * 8, QImage.Format_RGBA64_Premultiplied).copy()
    return _tile


def render(width, height, dpr, paint):
    """Una imagen de `width` × `height` píxeles lógicos (con la escala `dpr`) pintada con `paint(p)` en 16 bits, con el
    ruido ya sumado y en 8 bits (`Format_RGB32`)."""
    image = QImage(max(round(width * dpr), 1), max(round(height * dpr), 1), QImage.Format_RGBA64_Premultiplied)
    image.setDevicePixelRatio(dpr)
    image.fill(Qt.black)
    p = QPainter(image)
    p.setRenderHint(QPainter.Antialiasing)
    paint(p)
    p.end()
    image.setDevicePixelRatio(1.0)  # el ruido se suma en píxeles de verdad
    p = QPainter(image)
    p.setCompositionMode(QPainter.CompositionMode_Plus)
    grain = tile()
    for y in range(0, image.height(), SIDE):
        for x in range(0, image.width(), SIDE):
            p.drawImage(QPoint(x, y), grain)
    p.end()
    out = image.convertToFormat(QImage.Format_RGB32)
    out.setDevicePixelRatio(dpr)
    return out
