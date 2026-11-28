"""Los aros grandes y el pendiente de barra."""
from kyora.ui.avatar.art.spec import (
    INK,
    LIME,
    MINT,
    PINK,
    VIOLET,
    Group,
    Shape,
    alpha,
    curve,
    ellipse,
    line,
)


def _hoop(cx, cy, rx, ry, light):
    ring = ellipse(cx, cy, rx, ry)
    return (
        Shape(ring, None, ink=12, color=INK),
        Shape(ring, None, ink=6.5, color=VIOLET),
        line(curve(light), 0.5, 4.5, 0.5, color=LIME),
    )


LEFT = (
    *_hoop(361, 543, 22, 65, "346,505 340,530 340,560 350,590"),
    line(curve("378,500 384,530 383,560"), 0.3, 3, 0.3, color=alpha(PINK, 0.9)),
    line(curve("362,478 368,482 366,492"), 3, 5, 3, color=INK),
)
RIGHT = (
    *_hoop(677, 543, 23, 65, "688,498 698,525 699,558 690,588"),
    line(curve("661,510 655,540 658,572"), 0.3, 3, 0.3, color=alpha(MINT, 0.7)),
    line(curve("684,478 676,480 678,488"), 3, 5, 3, color=INK),
)

GROUPS = (
    Group("earring_left", LEFT, motion="ear_left", pivot=(366, 480)),
    Group("earring_right", RIGHT, motion="ear_right", pivot=(678, 480)),
)
