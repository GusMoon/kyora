"""La cabeza quieta: orejas, piel, sombras de color, nariz y las líneas de los párpados que no se mueven."""
from kyora.ui.avatar.art.spec import (
    CORAL,
    INK,
    LIME,
    PINK,
    SKIN,
    SKIN_LIGHT,
    SKIN_ROSE,
    SKIN_SHADE,
    Group,
    Shape,
    alpha,
    blob,
    clear,
    curve,
    line,
    linear,
    radial,
)

# el contorno de la piel: la frente queda por debajo de los mechones delanteros
FACE = blob("548,176 581,187 606,206 638,249 662,291 678,338 682,391 677,438 668,477 652,522 627,558 598,583 "
            "570,597 545,601 522,597 488,584 455,564 426,539 403,502 391,458 384,420 377,377 382,330 392,300 "
            "420,282 446,262 467,232 492,201 516,184")

EAR_LEFT = blob("338,386 352,392 362,412 372,445 378,480 362,490 348,478 332,455 320,425 317,400 325,388")
EAR_RIGHT = blob("688,424 702,430 708,445 703,462 695,484 678,494 668,478 672,450 678,434")


def _soft(x, y, radius, color, amount):
    """Una mancha de color que se apaga hacia fuera, dentro de la cara."""
    return Shape(blob(f"{x - radius},{y} {x},{y - radius} {x + radius},{y} {x},{y + radius}"),
                 radial(x, y, radius, alpha(color, amount), clear(color)), clip=FACE)


def _shade(d, fill, opacity=1.0):
    return Shape(d, fill, clip=FACE, opacity=opacity)


EARS = (
    Shape(EAR_LEFT, linear(318, 390, 376, 485, "#e8946c", PINK, "#d9a288"), ink=4),
    Shape(blob("330,398 345,402 352,420 348,440 340,428 336,414"), alpha(SKIN_SHADE, 0.9)),
    line(curve("332,396 346,408 346,432 358,448 366,468"), 1, 5, 1),
    line(curve("342,446 352,462 366,474"), 1, 3.5, 1),
    Shape(blob("322,438 328,440 325,462 319,459"), "#e8a07c", ink=3.5),
    Shape(EAR_RIGHT, linear(670, 425, 705, 490, PINK, "#d9a288", "#e8946c"), ink=4),
    line(curve("694,434 697,448 686,458 690,466 682,478"), 1, 5, 1),
)

SKIN_BASE = Shape(FACE, linear(380, 250, 680, 560, (0.0, "#d8ad9c"), (0.35, SKIN), (0.7, "#dcb799"), (1.0, SKIN)))

PAINT = (
    # luz verde-amarilla en la frente, el centro y la barbilla
    _soft(545, 262, 105, SKIN_LIGHT, 1.0),
    _soft(548, 400, 60, "#d8c792", 0.8),
    _soft(540, 565, 52, "#c4cc78", 0.95),
    _soft(640, 322, 26, "#c9d77c", 0.9),
    # rubores
    _soft(428, 440, 62, SKIN_ROSE, 0.75),
    _soft(642, 436, 52, SKIN_ROSE, 0.7),
    # borde coral del nacimiento del pelo
    _shade(blob("552,174 590,186 620,214 652,260 672,310 684,350 664,342 650,300 628,260 600,222 576,200 548,190 "
                "520,196 498,214 478,246 456,274 428,300 404,318 396,300 420,276 448,254 470,222 498,192"),
           linear(480, 190, 660, 330, (0.0, alpha(CORAL, 0.75)), (0.5, CORAL), (1.0, alpha(CORAL, 0.8)))),
    # lado izquierdo: coral y, pegado al borde, violeta
    _shade(blob("366,300 400,300 388,345 392,392 398,440 412,490 434,528 468,560 500,578 530,590 540,610 480,600 "
                "420,560 380,500 365,420"), linear(368, 420, 428, 410, CORAL, alpha(CORAL, 0.75), clear(CORAL))),
    _shade(blob("360,300 392,300 380,350 384,400 390,448 402,495 428,535 462,566 500,586 530,598 520,612 460,590 "
                "400,540 370,470"), linear(360, 470, 440, 470, "#6c47c8", "#a864b4", clear(SKIN_SHADE))),
    # lado derecho: franja violeta y coral bajo el pelo, y la luz verde de la mandíbula
    _shade(blob("640,236 670,290 690,350 692,410 680,440 668,420 668,370 660,330 646,292 626,252"),
           linear(646, 330, 692, 330, clear(SKIN_SHADE), "#b062a4", "#7048c4")),
    _shade(blob("664,420 690,380 692,450 672,500 640,550 606,582 570,600 552,604 590,574 622,544 646,510 658,470"),
           linear(612, 520, 664, 550, clear(LIME), alpha(LIME, 0.9), LIME)),
    # cuencas de los ojos y párpados
    _shade(blob("392,336 412,320 450,318 484,332 503,354 505,376 494,368 478,350 450,338 420,338 398,348"),
           linear(450, 316, 450, 346, clear(SKIN_SHADE), alpha(SKIN_SHADE, 0.85))),
    _shade(blob("556,376 558,352 576,332 610,320 650,322 670,338 662,348 640,338 610,338 584,350 568,368"),
           linear(610, 318, 610, 346, clear(SKIN_SHADE), alpha(SKIN_SHADE, 0.8))),
    _soft(494, 356, 20, SKIN_SHADE, 0.45),
    _soft(566, 360, 20, PINK, 0.55),
    _soft(432, 392, 40, "#e4b6b0", 0.7),
    _soft(630, 392, 38, "#e4b6b0", 0.7),
    # nariz: lado en sombra, punta violeta y el reflejo verde del otro lado
    _shade(blob("512,350 520,372 515,400 508,418 498,434 492,446 502,452 512,432 524,412 528,392 524,366"),
           alpha("#c4809c", 0.7)),
    _shade(blob("503,426 514,422 524,436 536,446 546,456 534,464 520,460 506,456 498,444"),
           linear(498, 426, 540, 462, "#8a58b0", "#a868b0", alpha("#a868b0", 0.6))),
    _shade(blob("548,362 557,376 560,400 567,422 572,442 562,454 552,438 545,415 543,390"),
           linear(540, 410, 572, 410, clear(LIME), LIME, alpha(LIME, 0.35))),
    _soft(556, 412, 26, LIME, 0.45),
    # sombra bajo el labio
    _shade(blob("502,533 520,540 540,540 555,533 542,545 520,546"), alpha("#a8589c", 0.7)),
)

LINES = (
    # contorno de la mandíbula
    line(curve("381,352 379,380 386,424 393,462 405,502 428,540 457,566 490,587 522,600 548,603"), 1, 4.5, 3.5),
    line(curve("548,603 575,598 600,583 628,558 653,522 668,478 678,440"), 3.5, 3.5, 1),
    # nariz
    line(curve("519,397 516,408 511,416"), 0.5, 2.5, 0.5),
    line(curve("503,429 499,438 499,447 506,455 511,456"), 0.5, 3.5, 1),
    Shape(blob("509,450 515,445 521,444 526,449 529,455 522,450 516,448"), INK),
    Shape(blob("538,454 542,448 549,443 555,447 549,447 544,450"), INK),
    line(curve("560,442 562,448 558,455"), 0.5, 3, 0.5),
    # pliegue sobre cada ojo
    line(curve("408,340 420,333 440,330 462,334 478,345 489,357"), 0.5, 3, 0.8),
    line(curve("571,355 585,342 604,333 628,332 645,338 656,346"), 0.8, 3, 0.5),
    # puente de la nariz junto a la ceja derecha y la izquierda
    line(curve("490,328 505,343 513,360 516,378"), 0.3, 2.2, 0.3),
    line(curve("568,326 556,340 549,356 548,370"), 0.3, 2.2, 0.3),
)

GROUP = Group("head", (*EARS, SKIN_BASE, *PAINT, *LINES), motion="head", pivot=(536, 600))
