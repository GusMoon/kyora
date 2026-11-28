"""Las letras de Kyora van dentro del paquete y se usan por papeles (ver Docs/DISEÑO.md)."""
from PySide6.QtGui import QFont, QFontInfo, QFontMetrics
from PySide6.QtWidgets import QApplication

from kyora.ui import fonts
from kyora.ui.theme import THEME

app = QApplication.instance() or QApplication([])


def test_the_fonts_and_their_license_travel_with_kyora():
    names = {p.name for p in fonts.FOLDER.iterdir()}
    assert {"SpaceGrotesk-Regular.otf", "SpaceGrotesk-SemiBold.otf", "IBMPlexMono-Regular.ttf",
            "IBMPlexMono-Bold.ttf", "LICENCIA-OFL.txt"} <= names
    assert fonts.ensure()


def test_each_role_resolves_to_its_family_and_size():
    text, label = fonts.text(THEME), fonts.label(THEME)
    assert QFontInfo(text).family() == "Space Grotesk" and text.pixelSize() == 15
    assert QFontInfo(label).family() == "IBM Plex Mono" and label.pixelSize() == 12
    assert label.letterSpacing() > 0
    assert fonts.display(THEME, 40).pixelSize() == 40


def test_bold_uses_the_real_semibold_and_monospace_keeps_its_width():
    strong = QFontInfo(fonts.text(THEME, bold=True))
    assert strong.styleName() == "SemiBold" and strong.weight() == QFont.DemiBold  # la letra de verdad, no engordada
    metrics = QFontMetrics(fonts.mono(THEME))
    assert metrics.horizontalAdvance("iiii") == metrics.horizontalAdvance("MMMM")


def test_the_style_sheet_value_names_the_family():
    assert fonts.qss(THEME) == "400 15px 'Space Grotesk'"
    assert fonts.qss(THEME, "label", 600) == "600 12px 'IBM Plex Mono'"
