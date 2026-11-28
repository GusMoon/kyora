"""El cuerpo bajo la chaqueta: el fondo oscuro, el cuello, el escote, la prenda de abajo y la gargantilla."""
from kyora.ui.avatar.art.spec import (
    BLUE,
    CORAL,
    LIME,
    NIGHT,
    OLIVE,
    PINK,
    RED,
    SKIN,
    SKIN_ROSE,
    SKIN_SHADE,
    TOP,
    VIOLET,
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

BACKING = blob("320,590! 440,560 600,560 700,580 760,570! 840,615! 848,640 800,740 740,860 720,1030! 330,1030! "
               "340,860 320,720")
NECK = blob("436,520! 628,515! 616,570 612,612 626,660 560,690 470,680 424,620 430,575")
CHEST = blob("388,700! 480,730 560,720 608,760! 612,801 634,850 662,892 660,943 633,959 600,988 576,1030! "
             "508,1030! 470,982 428,952 384,925 380,880 381,820 379,776")

BAND = blob("383,606! 392,601 412,610 450,624 492,640 530,652 575,650 618,640 640,646 634,690 600,725 560,744 "
            "525,750 492,746 458,731 410,706 385,680! 382,645")
BAND_UP = blob("428,572! 440,580 470,612 520,640 560,650 540,652 500,646 455,628 428,612!")
BAND_LOW = blob("384,694! 420,715 470,738 502,749! 484,760 478,796! 430,786 390,774 368,765! 374,730")
STRAP = blob("526,818! 552,800 585,790 625,772! 628,792 600,800 566,804 545,812")
BAND_LOW_LIGHT = blob("377,749! 400,729 440,745 483,758 440,764 400,758")


def _chest(d, fill):
    return Shape(d, fill, clip=CHEST)


def _band(d, fill):
    return Shape(d, fill, clip=BAND)


SHAPES = (
    Shape(BACKING, NIGHT),
    # cuello
    Shape(NECK, linear(430, 540, 630, 660, (0.0, "#2b2468"), (0.3, "#8c54a4"), (0.6, "#c87898"), (1.0, "#8cc050"))),
    Shape(blob("440,540 520,600 600,590 628,540 625,600 560,622 490,615 445,580"), alpha("#2c1550", 0.7), clip=NECK),
    # escote
    Shape(CHEST, linear(380, 760, 660, 900, (0.0, CORAL), (0.16, SKIN_ROSE), (0.42, SKIN), (0.78, SKIN_ROSE),
                        (1.0, CORAL))),
    _chest(blob("460,720 560,720 590,790 530,830 480,820 450,780"), radial(512, 780, 70, SKIN, clear(SKIN))),
    # sombras de la clavícula y de las dos curvas
    _chest(blob("470,806 500,826 530,818 520,832 495,832"), alpha(SKIN_SHADE, 0.8)),
    _chest(blob("430,850 470,872 505,920 530,962 522,990 505,950 475,905 440,872"),
           linear(440, 860, 530, 980, clear(PINK), alpha(PINK, 0.9))),
    _chest(blob("600,850 574,882 548,925 538,965 548,992 566,945 592,902 615,875"),
           linear(610, 855, 540, 975, clear(PINK), alpha(PINK, 0.9))),
    _chest(blob("522,968 537,945 546,975 548,1030 522,1030"), linear(522, 960, 548, 1030, "#a85ca8", CORAL)),
    _chest(blob("508,982 524,1000 532,1030 505,1030 480,996"), alpha(CORAL, 0.85)),
    # reflejos verdes
    _chest(blob("448,884 472,896 498,925 512,972 490,965 466,930"),
           linear(450, 885, 512, 972, alpha(LIME, 0.95), alpha(LIME, 0.65))),
    _chest(blob("628,897 622,915 603,938 595,930 605,908"), alpha("#b8e070", 0.8)),
    _chest(blob("379,776 400,790 398,880 420,945 384,925 378,850"), alpha(VIOLET, 0.8)),
    _chest(blob("608,760 640,850 668,892 662,950 640,940 640,885 612,830 596,790"), alpha(BLUE, 0.9)),
    # líneas del pecho y la clavícula
    line(curve("487,893 503,915 520,945 534,975 537,1000 537,1026"), 0.5, 5, 3),
    line(curve("581,896 566,915 550,938 541,962 537,990"), 0.5, 4, 2.5),
    line(curve("478,748 484,772 490,785 497,798"), 0.5, 3, 0.5),
    line(curve("496,815 506,824 518,826 527,822"), 0.5, 4.5, 0.5),
    # prenda de abajo
    Shape(blob("362,915! 384,925 428,952 470,982 508,1016! 520,1030! 340,1030!"), TOP, ink=3),
    Shape(blob("690,935! 633,959 600,988 570,1020! 560,1030! 720,1030!"), TOP, ink=3),
    line(curve("402,945 435,962 470,985 495,1006 515,1030"), 0.5, 7, 1, color=alpha(LIME, 0.9)),
    line(curve("660,956 633,975 605,997 582,1024"), 0.5, 6, 1, color=alpha(LIME, 0.9)),
    # gargantilla: la tira de abajo
    Shape(BAND_LOW, BLUE, ink=3.5),
    Shape(BAND_LOW_LIGHT, linear(377, 745, 483, 760, CORAL, "#ee7864"), clip=BAND_LOW),
    line(curve("385,768 425,783 460,792 478,798"), 0.5, 3.5, 0.5),
    line(curve("430,790 455,805 475,815"), 0.5, 4.5, 0.5, color=alpha(LIME, 0.85)),
    Shape(STRAP, BLUE, ink=2.5),
    line(curve("532,820 558,806 590,797"), 0.5, 5, 0.5, color=alpha(LIME, 0.8)),
    # la franja coral entre el cuello y la gargantilla
    Shape(BAND_UP, linear(430, 580, 540, 650, CORAL, "#ee6a68", "#a870b0")),
    line(curve("430,573 450,598 485,625 525,643"), 0.5, 3, 0.5),
    # la gargantilla
    Shape(BAND, linear(383, 670, 640, 690, (0.0, BLUE), (0.1, BLUE), (0.13, VIOLET), (0.34, VIOLET), (0.46, RED),
                       (0.56, RED), (0.63, OLIVE), (1.0, OLIVE)), ink=4),
    _band(blob("383,606 420,616 412,640 410,706 385,680 382,645"), BLUE),
    _band(blob("420,622 460,636 500,650 560,656 640,640 640,652 560,668 495,660 450,646"),
          linear(430, 630, 640, 650, "#2c2478", "#c85878", OLIVE)),
    _band(blob("558,668 568,668 560,720 548,742 556,710"), alpha("#f09050", 0.9)),
    line(curve("411,622 440,634 475,646 510,652 545,653 580,648 612,638"), 0.5, 4.5, 0.5),
    line(curve("414,622 450,636 495,649 530,651"), 0.3, 1.8, 0.3, color=alpha("#f0c878", 0.8)),
    line(curve("388,603 386,640 390,675"), 0.5, 3, 0.5),
    line(curve("385,683 410,704 458,729 492,744 525,749"), 2, 5, 2),
)

GROUP = Group("torso", SHAPES, motion="torso", pivot=(512, 1024))
