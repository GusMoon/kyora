"""La boca. Con `mouth = 0` es la de la imagen; al hablar baja el labio inferior."""
from kyora.core.avatar_path import morph, shift
from kyora.ui.avatar.art.spec import (
    INK,
    Group,
    Shape,
    blob,
    curve,
    ellipse,
    line,
    linear,
)

UPPER = blob("473,506! 483,499 496,493 508,488 521,483 529,485 534,487! 540,483 550,484 564,491 576,496 589,501! "
             "575,505 560,505 541,500 521,499 500,505 486,507")
# el hueco entre los labios: cerrado como en la imagen y abierto del todo
GAP_SHUT = blob("480,506! 500,503 521,498 541,499 562,503 580,503! 562,507 545,509 525,511 505,508")
GAP_OPEN = blob("480,506! 500,503 521,498 541,499 562,503 580,503! 566,512 549,519 526,521 502,516")
LOWER_SHUT = blob("481,507! 505,508 525,511 545,509 562,506 581,503! 570,516 557,527 540,534 522,535 507,531 494,520")
LOWER_OPEN = blob("481,507! 502,516 526,521 549,519 566,512 581,503! 571,523 558,535 541,543 523,544 507,539 493,525")
TEETH = blob("503,503 521,501 541,502 552,505 545,509 526,511 510,508")
SHINE = blob("521,517 534,514 548,515 552,518 542,522 527,521")
UNDER_SHUT = "498,527 508,533 520,537 540,537 557,530"
UNDER_OPEN = "498,535 508,542 520,546 540,546 557,539"


def shapes(pose):
    k = pose.mouth
    gap = morph(GAP_SHUT, GAP_OPEN, k)
    lower = morph(LOWER_SHUT, LOWER_OPEN, k)
    return (
        Shape(lower, linear(530, 503, 530, 537 + 9 * k, (0.0, "#d4707e"), (0.45, "#dc8e8c"), (1.0, "#b46ca4"))),
        Shape(shift(SHINE, 0, 8 * k), linear(521, 517, 552, 520, "#e6b060", "#e8e070", "#d89c70")),
        Shape(gap, "#2a1034"),
        Shape(TEETH, "#e2dcae", clip=gap),
        Shape(UPPER, linear(530, 484, 530, 508, (0.0, "#dea2a2"), (0.55, "#d47c92"), (1.0, "#ac5890"))),
        line(curve("472,506 486,507 500,504 515,499 529,500 541,499 556,503 570,505 588,501"), 4.5, 4.2, 3),
        Shape(ellipse(474, 506, 4.2, 3.4), INK),
        Shape(ellipse(586.5, 501.5, 3.6, 3.2), INK),
        line(curve("520,483 528,486 534,487 540,484 545,483"), 0.5, 2.6, 0.5),
        line(morph(curve(UNDER_SHUT), curve(UNDER_OPEN), k), 0.6, 4.2, 0.6),
    )


GROUP = Group("mouth", shapes, motion="head", silhouette=False)
