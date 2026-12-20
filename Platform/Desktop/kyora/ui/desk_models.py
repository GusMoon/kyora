"""Dónde va cada cosa en el escritorio (ver Docs/DISEÑO.md, «La torre»). Todo son funciones puras: se prueban sin pantalla.

- **La torre sola** (`model_area`): abajo a la izquierda, con el proyector casi tocando el borde. Es lo único que se ve.
- **La pantalla dividida** (`split_layout`), al abrir un nivel, con la organización de la referencia: arriba la cabecera
  (el nivel y, a la derecha, la torre en miniatura y la ✕), a la izquierda el panel grande con el nivel como pieza principal
  y debajo la lista de tarjetas, a la derecha el detalle de la tarjeta elegida y abajo una línea de estado. **Sin marco
  alrededor**: nada pegado a los bordes de la pantalla.
"""
from dataclasses import dataclass

from PySide6.QtCore import QRectF

MODEL_LEFT, MODEL_BOTTOM = 26, 16  # el aire de la torre con los bordes
HEAD_H, FOOT_H, GAP = 84, 38, 14  # la cabecera, el pie y lo que separa los paneles
TOWER_W, TOWER_H = 74, 78  # la torre en miniatura de la cabecera
CLOSE_SIDE = 28
CARD_H, CARD_GAP = 56, 6  # una tarjeta y lo que las separa (se encogen si no caben)
DETAIL_MIN, DETAIL_MAX = 380.0, 1300.0
STAGE_ASPECT, STAGE_PAD = 1.7, 22.0  # lo ancho que es el nivel respecto a lo alto, y el aire con el marco (el panel grande
TAB_RESERVE = 100.0  # lo que se ensancha el panel grande para los textos de las categorías, que no tapen el nivel
HERO_SHARE, HERO_MIN_W = 0.5, 400.0  # se ajusta al modelo); lo que ocupa de alto del cuerpo y lo mínimo de ancho


@dataclass
class SplitLayout:
    area: QRectF  # todo lo que ocupa (la pantalla con su margen)
    head: QRectF  # arriba: el nivel (a la izquierda) y la torre en miniatura con la ✕ (a la derecha)
    tower: QRectF  # la torre en miniatura
    close: QRectF  # la ✕
    hero: QRectF  # el panel grande con el nivel
    stage: QRectF  # dentro del panel grande, donde se pinta el nivel
    caption: QRectF  # dentro del panel grande, abajo: la leyenda
    cards: QRectF  # debajo del panel grande: la lista de tarjetas
    detail: QRectF  # a la derecha: el detalle de la tarjeta elegida
    foot: QRectF  # abajo: la línea de estado


def model_area(width, height, theme):
    """El sitio de la torre sola: la esquina de abajo a la izquierda, con el proyector casi tocando el borde."""
    tall = min(height * theme.model_share, width * 0.5)
    return QRectF(MODEL_LEFT, height - MODEL_BOTTOM - tall, tall, tall)


def margin(width):
    return max(24, min(48, round(width * 0.02)))


def split_layout(width, height, tabbed=False):
    """La pantalla dividida para una pantalla de `width` × `height`. `tabbed`: las tarjetas del nivel son textos en la esquina
    del panel grande (`tab_rects`): el panel es más ancho y el nivel se pinta a la derecha de ellos."""
    m = margin(width)
    area = QRectF(m, m * 0.8, width - 2 * m, height - m * 1.6)
    head = QRectF(area.left(), area.top(), area.width(), HEAD_H)
    foot = QRectF(area.left(), area.bottom() - FOOT_H, area.width(), FOOT_H)
    body = QRectF(area.left(), head.bottom() + GAP, area.width(), max(foot.top() - GAP - head.bottom() - GAP, 200.0))
    hero_h = min(max(body.height() * HERO_SHARE, 220.0), body.height() - 120)
    # el panel grande se ajusta al modelo: el ancho que ocupa el nivel (más alto que ancho no es) y un poco de aire
    reserve = TAB_RESERVE if tabbed else 0.0
    hero_w = max((hero_h - 44) * STAGE_ASPECT * 0.92 + 2 * STAGE_PAD, HERO_MIN_W) + reserve
    hero_w = min(hero_w, body.width() - GAP - DETAIL_MIN)
    detail_w = min(body.width() - GAP - hero_w, DETAIL_MAX)
    detail = QRectF(body.right() - detail_w, body.top(), detail_w, body.height())
    left_w = hero_w
    hero = QRectF(body.left(), body.top(), hero_w, hero_h)
    cards = QRectF(body.left(), hero.bottom() + GAP, left_w, max(body.bottom() - hero.bottom() - GAP, 80.0))
    caption = QRectF(hero.left() + 18, hero.bottom() - 34, hero.width() - 36, 24)
    stage = QRectF(hero.left() + 6 + reserve, hero.top() + 6, hero.width() - 12 - reserve, hero.height() - 44)
    close = QRectF(head.right() - CLOSE_SIDE, head.top() + 4, CLOSE_SIDE, CLOSE_SIDE)
    tower = QRectF(close.left() - 18 - TOWER_W, head.top() + 2, TOWER_W, TOWER_H)
    return SplitLayout(area, head, tower, close, hero, stage, caption, cards, detail, foot)


TAB_W, TAB_H = 132.0, 26.0  # un texto de categoría en la esquina del panel grande


def tab_rects(hero, count):
    """Los textos de las categorías (Imágenes, Audio…): en columna, en la esquina de arriba a la izquierda del panel grande."""
    return [QRectF(hero.left() + 16, hero.top() + 14 + i * TAB_H, TAB_W, TAB_H) for i in range(count)]


def card_rects(cards, count):
    """Un rectángulo por tarjeta dentro de `cards` (apiladas; se encogen hasta 40 px si no caben)."""
    count = max(count, 1)
    each = min(CARD_H, (cards.height() - CARD_GAP * (count - 1)) / count)
    each = max(each, 40.0)
    return [QRectF(cards.left(), cards.top() + i * (each + CARD_GAP), cards.width(), each) for i in range(count)]
