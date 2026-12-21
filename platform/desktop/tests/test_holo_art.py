"""Los dibujos holograma (la K y el rótulo): que estén, con fondo transparente, que quepan sin deformarse y que su
vida (respirar, saltar) no les cambie el sitio."""
from PySide6.QtCore import QRectF, QSizeF
from PySide6.QtGui import QImage, QPainter
from PySide6.QtWidgets import QApplication

from kyora.ui import holoArt

app = QApplication.instance() or QApplication([])
ALL = (holoArt.MARK, holoArt.ECOSYSTEM)


def test_the_drawings_are_there_with_a_clear_background():
    for name in ALL:
        image = holoArt.Art(name).source()
        w, h = image.width(), image.height()
        assert w > 300 and h >= 60 and image.hasAlphaChannel(), name
        assert all(image.pixelColor(x, y).alpha() < 40 for x in (0, w - 1) for y in (0, h - 1)), name


def test_it_fits_without_stretching_and_centred():
    box = QRectF(10, 20, 200, 100)
    rect = holoArt.fit(QSizeF(400, 400), box)
    assert (rect.width(), rect.height()) == (100, 100) and rect.center() == box.center()
    assert holoArt.fit(QSizeF(0, 0), box).isEmpty()


def test_the_light_breathes_softly_and_the_jump_is_rare_and_short():
    lights = [holoArt.breath(i * 0.1) for i in range(100)]
    assert min(lights) >= 0.85 and max(lights) <= 1.0
    share = sum(holoArt.glitching(i / 100) for i in range(9000)) / 9000
    assert 0 < share < 0.03


def test_it_paints_inside_its_box_and_keeps_the_scaled_copy():
    art = holoArt.Art(holoArt.MARK)
    box = QRectF(50, 50, 120, 120)
    for now in (0.0, 3.0, holoArt.GLITCH_EVERY - 0.05):
        image = QImage(220, 220, QImage.Format_ARGB32_Premultiplied)
        image.fill(0)
        p = QPainter(image)
        art.paint(p, box, now, boost=0.4)
        p.end()
        assert image.pixelColor(110, 110).alpha() > 0 and image.pixelColor(110, 20).alpha() == 0
    rect = art.rect(box)
    assert art.pixmap(rect, 1.0) is art.pixmap(rect, 1.0)


def test_a_missing_drawing_paints_nothing_and_does_not_break():
    art = holoArt.Art("no-existe")
    image = QImage(20, 20, QImage.Format_ARGB32_Premultiplied)
    image.fill(0)
    p = QPainter(image)
    art.paint(p, QRectF(0, 0, 20, 20), 1.0)
    p.end()
    assert image.pixelColor(10, 10).alpha() == 0


def test_the_title_is_one_long_line():
    image = holoArt.Art(holoArt.ECOSYSTEM).source()
    assert image.width() > 10 * image.height()
