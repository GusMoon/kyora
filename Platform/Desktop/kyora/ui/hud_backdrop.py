"""El fondo HUD del escritorio (ver Docs/DISEÑO.md, «Fondo HUD»): en lugar del fondo de pantalla, un fondo casi negro con
un leve brillo azul detrás del modelo. **Sin marco, sin reglas, sin rótulos y sin cuadrícula**: nada en los bordes de la
pantalla (desde el 13/12/2026). Se pinta en 16 bits y se le suma un ruido finísimo antes de bajar a 8 (dither.py) para que los
degradados no se vean a anillos.

Se pinta una sola vez por tamaño y tema (lo guarda HudScreen), así que no cuesta nada mientras está quieto.
"""
from PySide6.QtCore import QRectF
from PySide6.QtGui import QColor, QLinearGradient, QPainter, QRadialGradient

from kyora.ui import desk_models, dither, hud


def _ink(theme, strength=1.0):
    holo = QColor(theme.holo)
    return lambda alpha: hud.tint(holo, max(0, min(255, round(alpha * strength))))


def paint_hud_backdrop(p, w, h, theme):
    """Pinta el fondo HUD en `p` (un QPainter sobre un lienzo de `w` × `h`). Para tenerlo ya tramado, `hud_backdrop_image`."""
    t = theme
    ink = _ink(t)
    full = QRectF(0, 0, w, h)
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    p.setRenderHint(QPainter.TextAntialiasing)
    # la base: un azul muy oscuro detrás del modelo que se apaga hacia los bordes
    focus = desk_models.model_area(w, h, t).center()
    p.fillRect(full, QColor(t.hud_edge))
    glow = QRadialGradient(focus, max(w, h) * 0.5)
    glow.setColorAt(0.0, QColor(t.hud_base))
    glow.setColorAt(0.5, hud.tint(t.hud_base, 165))
    glow.setColorAt(1.0, hud.tint(t.hud_base, 0))
    p.fillRect(full, glow)
    # la luz del holograma, leve, a su alrededor
    veil = QRadialGradient(focus, min(w, h) * 0.5)
    veil.setColorAt(0.0, ink(round(255 * t.hud_veil_alpha)))
    veil.setColorAt(1.0, ink(0))
    p.fillRect(full, veil)
    # una viñeta suave abajo y arriba, para que los paneles y la hora destaquen
    for top, bottom, at_top in ((0.0, h * 0.18, True), (h * 0.82, h, False)):
        shade = QLinearGradient(0, top, 0, bottom)
        dark = hud.tint(t.hud_edge, 150)
        shade.setColorAt(0.0 if at_top else 1.0, dark)
        shade.setColorAt(1.0 if at_top else 0.0, hud.tint(t.hud_edge, 0))
        p.fillRect(QRectF(0, top, w, bottom - top), shade)
    p.restore()


def hud_backdrop_image(w, h, theme, dpr=1.0):
    """El fondo HUD ya pintado en 16 bits y tramado (dither.py), como QImage de 8 bits con la escala `dpr`."""
    return dither.render(w, h, dpr, lambda p: paint_hud_backdrop(p, w, h, theme))
