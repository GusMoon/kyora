"""Las letras de Kyora (ver Docs/DISEÑO.md): Space Grotesk para lo que se lee e IBM Plex Mono para los rótulos
técnicos. Van dentro del paquete (`assets/fonts`, licencia OFL); si faltaran, Qt usa Segoe UI.

Tres papeles: `text` (contenido, `theme.text_px`), `label` (rótulos cortos en mayúsculas, `theme.label_px`) y
`display` (cifras grandes). Las mayúsculas se ponen en el propio texto (`upper`), no en la letra, para que lo que se
mide sea lo que se pinta.
"""
import logging
from pathlib import Path

from PySide6.QtGui import QFont, QFontDatabase

log = logging.getLogger("kyora.ui")

FOLDER = Path(__file__).parent / "assets" / "fonts"
FALLBACK = "Segoe UI"
_loaded = []  # las familias registradas (vacío: aún no se ha hecho)


def ensure():
    """Registra las letras del paquete (una sola vez). True si están disponibles."""
    if _loaded:
        return True
    for path in sorted(FOLDER.glob("*.[ot]tf")):
        number = QFontDatabase.addApplicationFont(str(path))
        if number < 0:
            log.warning("No se pudo cargar la letra %s", path.name)
            continue
        _loaded.extend(QFontDatabase.applicationFontFamilies(number))
    return bool(_loaded)


def _font(family, px, weight):
    ensure()
    f = QFont()
    f.setFamilies([family, FALLBACK])
    f.setPixelSize(round(px))
    f.setWeight(QFont.Weight(weight))
    return f


def text(theme, px=None, bold=False):
    """Contenido: nombres, descripciones, filas. `bold`: seminegrita."""
    return _font(theme.font_family, px or theme.text_px, QFont.DemiBold if bold else QFont.Normal)


def mono(theme, px=None, bold=False):
    """Letra de ancho fijo, sin separar: teclas, horas, código."""
    return _font(theme.mono_family, px or theme.label_px, QFont.Bold if bold else QFont.Normal)


def label(theme, bold=False, px=None):
    """Rótulo técnico: mono pequeña con las letras algo separadas. El texto se pasa por `upper`."""
    f = mono(theme, px, bold)
    f.setLetterSpacing(QFont.AbsoluteSpacing, theme.tracking)
    return f


def display(theme, px):
    """Cifras y títulos grandes: seminegrita y con las letras un poco juntas."""
    f = _font(theme.font_family, px, QFont.DemiBold)
    f.setLetterSpacing(QFont.AbsoluteSpacing, -0.02 * px)
    return f


def upper(words):
    return str(words).upper()


def qss(theme, role="text", weight=400, px=None):
    """El valor de `font:` para una hoja de estilo: qss(t) -> "400 15px 'Space Grotesk'"."""
    ensure()
    family = theme.mono_family if role == "label" else theme.font_family
    size = px or (theme.label_px if role == "label" else theme.text_px)
    return f"{weight} {size}px '{family}'"
