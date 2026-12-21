"""La distribución del escritorio (ver docs/design/designSystem.md, «Una sola pantalla»): el reactor en el centro y una columna a
cada lado. Aquí está solo la cuenta, que se prueba sin pantalla.

- **Izquierda**: la fecha con los accesos, el Server y las carpetas de la PC.
- **Derecha**: el rótulo «Kyora Ecosystem», la música y la familia.

Todo crece con la pantalla: `k` es cuánto, respecto a una de 1536 × 864 (la letra y los huecos de los paneles van con ella).
"""
from dataclasses import dataclass

from PySide6.QtCore import QRectF

BASE_W, BASE_H = 1536.0, 864.0
SMALL, LARGE = 0.86, 1.75  # lo que se encoge o crece la letra como mucho
MARGIN, GAP = 22.0, 14.0  # al borde de la pantalla y entre paneles
SHARE, NARROW = 0.212, 272.0  # el ancho de una columna: su parte de la pantalla y lo mínimo que se lee
TITLE_RATIO = 1045 / 70  # el rótulo: ancho entre alto de la imagen
DATE_H, FOLDERS_H, FAMILY_SHARE = 154.0, 216.0, 0.5  # los altos fijos (a escala 1) y la parte de la familia


@dataclass(frozen=True)
class Grid:
    k: float  # la escala de la letra
    title: QRectF
    date: QRectF
    server: QRectF
    folders: QRectF
    music: QRectF
    family: QRectF


def scale(width, height):
    return max(SMALL, min(LARGE, width / BASE_W, height / BASE_H))


def side_width(width):
    """El ancho de cada columna."""
    return max(width * SHARE, min(NARROW, width * 0.3))


def free_half(width, height):
    """Lo que queda libre a cada lado del centro, sin tocar las columnas."""
    k = scale(width, height)
    return width / 2 - side_width(width) - (MARGIN + GAP) * k


def grid(width, height):
    k = scale(width, height)
    margin, gap, wide = MARGIN * k, GAP * k, side_width(width)
    left, right, bottom = margin, width - margin - wide, height - margin
    date = QRectF(left, margin, wide, DATE_H * k)
    folders = QRectF(left, bottom - FOLDERS_H * k, wide, FOLDERS_H * k)
    server = QRectF(left, date.bottom() + gap, wide, folders.top() - date.bottom() - 2 * gap)
    title = QRectF(right, margin, wide, wide / TITLE_RATIO + 16 * k)
    top = title.bottom() + gap
    tall = bottom - top - gap
    family = QRectF(right, bottom - tall * FAMILY_SHARE, wide, tall * FAMILY_SHARE)
    music = QRectF(right, top, wide, tall * (1 - FAMILY_SHARE))
    return Grid(k, title, date, server, folders, music, family)


def window(width, height):
    """La ventana grande del centro (el mapa de la familia): entre las dos columnas, sin taparlas."""
    k = scale(width, height)
    half, top = free_half(width, height), MARGIN * k
    return QRectF(round(width / 2 - half), round(top), round(2 * half), round(height - 2 * top))
