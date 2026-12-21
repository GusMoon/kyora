"""Recorta los dibujos holograma de Kyora (la K y el rótulo) de su imagen original y los deja transparentes.

No se redibuja nada: cada píxel sale de la imagen (globalAssets/pictures/hologram). Lo que se hace es quitarle el fondo:

1. Se estima el fondo azul marino con una superficie suave ajustada a lo que está lejos de la figura.
2. Se separa la luz que sobra sobre él («color a alfa»): puesta otra vez sobre ese fondo, la figura queda como estaba.
3. Se quita la cuadrícula (poca luz) y lo suelto (motas y textos), que no toca la figura.
4. Del rótulo se toman solo las letras: «KYORA» y «ECOSYSTEM» quedan seguidas, en una línea y con el mismo alto (`one_line`).

    .venv\\Scripts\\python.exe tools\\recortarHolograma.py [--out carpeta]
"""
import argparse
from collections import deque
from dataclasses import dataclass
from pathlib import Path

from PySide6.QtCore import QRect, QRectF, Qt
from PySide6.QtGui import QImage, QPainter

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT.parents[1] / "globalAssets" / "pictures" / "hologram"
TARGET = ROOT / "kyora" / "ui" / "assets" / "hologram"


LINE_H, LINE_AIR, WORD_GAP, LETTER_GAP = 56, 7, 34, 11  # el rótulo en una línea: alto de letra, aire y huecos


@dataclass(frozen=True)
class Job:
    name: str
    solid: int  # la luz sobrante (0 a 255) a partir de la que un píxel es de la figura
    piece: int  # lo mínimo que mide un trozo de la figura, en píxeles (lo menor es una mota)
    reach: int  # hasta dónde llega su resplandor, en píxeles
    floor: int  # la luz que se descarta (la cuadrícula)
    box: tuple = ()  # (izquierda, arriba, derecha, abajo): solo se busca aquí


JOBS = (
    Job("kyoraMark", 70, 220, 34, 9),
    Job("ecosystem", 80, 30, 26, 16, (165, 395, 862, 765)),
)


def solve(matrix, vector):
    """Un sistema lineal pequeño, por eliminación de Gauss."""
    n = len(vector)
    rows = [[*matrix[i], vector[i]] for i in range(n)]
    for i in range(n):
        pivot = max(range(i, n), key=lambda r: abs(rows[r][i]))
        rows[i], rows[pivot] = rows[pivot], rows[i]
        for r in range(i + 1, n):
            k = rows[r][i] / rows[i][i]
            for c in range(i, n + 1):
                rows[r][c] -= k * rows[i][c]
    out = [0.0] * n
    for i in reversed(range(n)):
        out[i] = (rows[i][n] - sum(rows[i][c] * out[c] for c in range(i + 1, n))) / rows[i][i]
    return out


def terms(x, y):
    xx, yy = x * x, y * y
    return (1.0, x, y, xx, x * y, yy, xx * x, xx * y, x * yy, yy * y, xx * xx, xx * yy, yy * yy)


def background(data, w, h):
    """[r, g, b] -> coeficientes de la superficie suave del fondo. Se ajusta dos veces: la segunda, sin lo que brilla."""
    points = [(x, y) for y in range(4, h, max(h // 90, 1)) for x in range(4, w, max(w // 90, 1))]
    fit = None
    for limit in (70, 12, 7, 6):
        used = []
        for x, y in points:
            i = (y * w + x) * 4
            t = terms(x / w * 2 - 1, y / h * 2 - 1)
            guess = sum(a * b for a, b in zip(fit[1], t)) if fit else 0
            if data[i + 1] - guess < limit:
                used.append((t, data[i + 2], data[i + 1], data[i]))
        n = len(used[0][0])
        matrix = [[sum(u[0][a] * u[0][b] for u in used) for b in range(n)] for a in range(n)]
        fit = [solve(matrix, [sum(u[0][a] * u[1 + ch] for u in used) for a in range(n)]) for ch in range(3)]
    return fit


def pieces(light, w, h, job):
    """Los píxeles de la figura: los trozos brillantes que miden lo suficiente."""
    left, top, right, bottom = job.box or (0, 0, w, h)
    seen, kept = bytearray(w * h), bytearray(w * h)
    for start in range(w * h):
        x, y = start % w, start // w
        if seen[start] or light[start] < job.solid or not (left <= x < right and top <= y < bottom):
            continue
        seen[start] = 1
        group, queue = [start], deque([start])
        while queue:
            at = queue.popleft()
            ax = at % w
            for step in (-1, 1, -w, w, -w - 1, -w + 1, w - 1, w + 1):
                near = at + step
                if 0 <= near < w * h and abs(near % w - ax) <= 1 and not seen[near] and light[near] >= job.solid:
                    seen[near] = 1
                    group.append(near)
                    queue.append(near)
        if len(group) >= job.piece:
            for at in group:
                kept[at] = 1
    return kept


def distances(kept, w, h):
    """La distancia (en tercios de píxel) de cada píxel a la figura, en dos pasadas."""
    far = 10 ** 6
    d = [0 if k else far for k in kept]
    for y in range(h):
        for x in range(w):
            i = y * w + x
            best = d[i]
            if x:
                best = min(best, d[i - 1] + 3)
            if y:
                best = min(best, d[i - w] + 3, d[i - w - 1] + 4 if x else far, d[i - w + 1] + 4 if x < w - 1 else far)
            d[i] = best
    for y in reversed(range(h)):
        for x in reversed(range(w)):
            i = y * w + x
            best = d[i]
            if x < w - 1:
                best = min(best, d[i + 1] + 3)
            if y < h - 1:
                best = min(best, d[i + w] + 3, d[i + w - 1] + 4 if x else far, d[i + w + 1] + 4 if x < w - 1 else far)
            d[i] = best
    return d


def cut(path, job):
    image = QImage(str(path)).convertToFormat(QImage.Format_RGB32)
    w, h = image.width(), image.height()
    data = bytes(image.constBits())
    fit = background(data, w, h)
    base, light = [None] * (w * h), [0] * (w * h)
    for y in range(h):
        for x in range(w):
            i = y * w + x
            t = terms(x / w * 2 - 1, y / h * 2 - 1)
            b = tuple(max(sum(a * c for a, c in zip(fit[ch], t)), 0.0) for ch in range(3))
            base[i] = b
            light[i] = max(data[i * 4 + 2] - b[0], data[i * 4 + 1] - b[1], data[i * 4] - b[2], 0)
    kept = pieces(light, w, h, job)
    away = distances(kept, w, h)
    out = bytearray(w * h * 4)
    left, top, right, bottom = w, h, 0, 0
    for i in range(w * h):
        near = 1.0 - away[i] / 3 / job.reach
        if near <= 0:
            continue
        keep = min(near * 1.6, 1.0)  # el resplandor se va apagando hacia el límite
        gate = 1.0 if away[i] <= 6 else min(max((light[i] - job.floor * 0.5) / job.floor, 0.0), 1.0)
        c = (data[i * 4 + 2], data[i * 4 + 1], data[i * 4])
        alpha = max(max((c[k] - base[i][k]) / (255 - base[i][k]) for k in range(3)), 0.0)
        shown = alpha * keep * gate
        if shown < 1 / 255:
            continue
        color = [min(max((c[k] - base[i][k]) / alpha + base[i][k], 0), 255) for k in range(3)]
        out[i * 4:i * 4 + 4] = bytes((round(color[2]), round(color[1]), round(color[0]), round(shown * 255)))
        if shown > 0.03:
            x, y = i % w, i // w
            left, top, right, bottom = min(left, x), min(top, y), max(right, x), max(bottom, y)
    result = QImage(bytes(out), w, h, w * 4, QImage.Format_ARGB32).copy()
    return result.copy(QRect(left, top, right - left + 1, bottom - top + 1))


def one_line(image):
    """«KYORA ECOSYSTEM» seguido: las letras del rótulo recortado (que va en dos líneas) puestas en una, con el mismo alto y
    sin el adorno ni el lema."""
    def runs(top, bottom):
        """Las letras (izquierda, derecha) que hay entre dos filas."""
        lit = [any(image.pixelColor(x, y).alpha() > 110 for y in range(top, bottom)) for x in range(image.width())]
        found, start = [], None
        for x, on in enumerate([*lit, False]):
            if on and start is None:
                start = x
            elif not on and start is not None:
                found.append([start, x])
                start = None
        joined = found[:1]
        for one in found[1:]:
            if one[0] - joined[-1][1] <= 3:  # una letra partida por la cuadrícula de la imagen
                joined[-1][1] = one[1]
            else:
                joined.append(one)
        return joined

    rows = [any(image.pixelColor(x, y).alpha() > 110 for x in range(0, image.width(), 2)) for y in range(image.height())]
    lines, start = [], None
    for y, on in enumerate([*rows, False]):
        if on and start is None:
            start = y
        elif not on and start is not None:
            if y - start > 20:
                lines.append((start, y))
            start = None
    glyphs, x = [], float(LINE_AIR)
    for (top, bottom), word_gap in zip(lines[:2], (WORD_GAP, 0)):
        scale, letters = LINE_H / (bottom - top), runs(top, bottom)
        for i, (left, right) in enumerate(letters):
            # el resplandor de cada letra, sin pisar la de al lado
            before = min(LINE_AIR / scale, (left - letters[i - 1][1]) / 2) if i else LINE_AIR / scale
            after = min(LINE_AIR / scale, (letters[i + 1][0] - right) / 2) if i + 1 < len(letters) else LINE_AIR / scale
            air = min(LINE_AIR / scale, 9)
            source = QRectF(left - before, top - air, right - left + before + after, bottom - top + 2 * air)
            glyphs.append((source, x - before * scale, LINE_AIR - air * scale, scale))
            own = (letters[i + 1][0] - right) * scale if i + 1 < len(letters) else 0
            x += (right - left) * scale + (min(own, LETTER_GAP) if own else word_gap)
    line = QImage(round(x) + LINE_AIR, LINE_H + 2 * LINE_AIR, QImage.Format_ARGB32_Premultiplied)
    line.fill(Qt.transparent)
    p = QPainter(line)
    p.setRenderHint(QPainter.SmoothPixmapTransform)
    p.setCompositionMode(QPainter.CompositionMode_Lighten)
    for source, left, top, scale in glyphs:
        p.drawImage(QRectF(left, top, source.width() * scale, source.height() * scale), image, source)
    p.end()
    return line.convertToFormat(QImage.Format_ARGB32)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", default=str(TARGET))
    out = Path(parser.parse_args().out)
    out.mkdir(parents=True, exist_ok=True)
    for job in JOBS:
        image = cut(SOURCE / f"{job.name}.png", job)
        if job.name == "ecosystem":
            image = one_line(image)
        image.save(str(out / f"{job.name}.png"))
        print(job.name, image.width(), image.height())


if __name__ == "__main__":
    main()
