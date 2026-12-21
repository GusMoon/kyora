"""Geometría de ventanas para el gestor. Funciones puras, sin Windows ni UI: el rectángulo, la ventana vecina hacia un
lado (para pasar el foco) y el desplazamiento al cambiar de escritorio. Kyora ya no acomoda ventanas en mosaico: se
manejan como en Windows.
"""
from dataclasses import dataclass


@dataclass(frozen=True)
class Rect:
    left: int
    top: int
    right: int
    bottom: int

    @property
    def width(self):
        return self.right - self.left

    @property
    def height(self):
        return self.bottom - self.top

    @property
    def center(self):
        return (self.left + self.right) / 2, (self.top + self.bottom) / 2

    def contains(self, x, y):
        return self.left <= x < self.right and self.top <= y < self.bottom


def neighbor(slots, index, direction):
    """Índice del slot vecino en la dirección dada (left/right/up/down), o None."""
    here = slots[index]
    cx, cy = here.center
    best, best_score = None, None
    for j, other in enumerate(slots):
        if j == index:
            continue
        beyond = {
            "left": other.right <= here.left,
            "right": other.left >= here.right,
            "up": other.bottom <= here.top,
            "down": other.top >= here.bottom,
        }[direction]
        if not beyond:
            continue
        ox, oy = other.center
        horizontal = direction in ("left", "right")
        score = abs(ox - cx) + 2 * abs(oy - cy) if horizontal else abs(oy - cy) + 2 * abs(ox - cx)
        if best_score is None or score < best_score:
            best, best_score = j, score
    return best


def slide_offset(direction, area):
    """(dx, dy) en píxeles de pantalla que se desplaza todo al pasar al escritorio de abajo (+1) o de arriba (-1):
    lo que sale se va hacia el lado contrario al que llega lo nuevo."""
    return 0, -direction * area.height
