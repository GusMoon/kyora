"""Trazos del avatar: un texto corto de órdenes `M L Q C Z` (como el de SVG, pero solo absoluto). Sin Qt ni Windows.

Sirve para escribir el dibujo como datos, comprobarlos en las pruebas e interpolar dos trazos con la misma forma
(el párpado abierto y cerrado, la boca cerrada y abierta).
"""
import re
from functools import cache

ARGS = {"M": 2, "L": 2, "Q": 4, "C": 6, "Z": 0}  # cuántos números pide cada orden
_TOKEN = re.compile(r"[A-Za-z]|-?(?:\d+\.?\d*|\.\d+)")
_JUNK = re.compile(r"[^\sA-Za-z0-9.,\-]")


@cache
def parse(d):
    """`"M 0 0 L 4 0 Z"` -> `(("M", (0.0, 0.0)), ("L", (4.0, 0.0)), ("Z", ()))`.

    Tras una orden pueden venir varios grupos de números (`L 1 1 2 2` son dos líneas). Todo trazo empieza con `M`.
    Lanza `ValueError` si algo no cuadra.
    """
    if _JUNK.search(d):
        raise ValueError(f"carácter no válido en el trazo: {d[:60]!r}")
    tokens = _TOKEN.findall(d)
    commands, index, letter = [], 0, None
    while index < len(tokens):
        token = tokens[index]
        if token.isalpha():
            if token not in ARGS:
                raise ValueError(f"orden no admitida: {token!r}")
            letter = token
            index += 1
        elif letter is None or letter == "Z":
            raise ValueError(f"número sin orden: {token}")
        elif letter == "M":
            letter = "L"  # más pares tras un M son líneas
        count = ARGS[letter]
        numbers = tokens[index:index + count]
        if len(numbers) < count or any(n.isalpha() for n in numbers):
            raise ValueError(f"faltan números tras {letter!r}")
        commands.append((letter, tuple(float(n) for n in numbers)))
        index += count
    if not commands or commands[0][0] != "M":
        raise ValueError("un trazo empieza con M")
    return tuple(commands)


def morph(a, b, t):
    """El trazo intermedio entre `a` (t=0) y `b` (t=1). Los dos deben tener las mismas órdenes en el mismo orden."""
    first, second = parse(a), parse(b)
    if [c for c, _ in first] != [c for c, _ in second]:
        raise ValueError("los trazos no tienen la misma estructura")
    parts = []
    for (letter, start), (_, end) in zip(first, second):
        numbers = (s + (e - s) * t for s, e in zip(start, end))
        parts.append(" ".join([letter, *(f"{n:.2f}" for n in numbers)]))
    return " ".join(parts)


def shift(d, dx, dy):
    """El mismo trazo movido `(dx, dy)`."""
    parts = []
    for letter, numbers in parse(d):
        moved = (n + (dx if i % 2 == 0 else dy) for i, n in enumerate(numbers))
        parts.append(" ".join([letter, *(f"{n:.2f}" for n in moved)]))
    return " ".join(parts)


def bounds(d):
    """(izq, arriba, der, abajo) de todos los puntos del trazo, controles incluidos (la curva queda dentro)."""
    points = [(n[i], n[i + 1]) for _, n in parse(d) for i in range(0, len(n), 2)]
    xs, ys = [x for x, _ in points], [y for _, y in points]
    return min(xs), min(ys), max(xs), max(ys)
