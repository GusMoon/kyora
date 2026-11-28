"""La chaqueta abierta de cuello alto, con su pin, la cruz, las franjas, el parche de letras y el parche redondo."""
from kyora.ui.avatar.art.spec import (
    CORAL,
    INK,
    LIME,
    NIGHT,
    OLIVE,
    PINK,
    VIOLET,
    Group,
    Shape,
    alpha,
    blob,
    curve,
    ellipse,
    line,
    linear,
)

# ---- lado izquierdo: hombro y solapa ----
LEFT = blob("0,1030! 0,943! 9,913 23,881 44,848 65,805 90,770! 115,744! 177,709 215,695! 222,684! 219,670 212,642 "
            "203,622! 232,599 273,582 298,576 315,584! 330,606 342,655 350,706 358,760 366,800 374,850 373,905 "
            "369,960 364,1030!")
# ---- lado derecho: solapa con el interior oscuro y hombro ----
RIGHT = blob("742,566! 790,585 836,614! 848,640 824,684 798,734! 830,708! 857,722 894,747 899,768 908,764! "
             "944,822 963,830 982,876 1002,930 1024,972! 1024,1030! 680,1030! 700,960! 720,900 745,815 770,755 "
             "792,710 815,668 836,632 822,617 780,595 745,578")
FRONT = blob("612,806! 640,815 668,850 702,900 734,968 748,1030! 628,1030! 652,962 664,892 640,845")

INNER = blob("745,578! 780,595 822,618! 815,650 792,700 762,760 730,830 700,880 690,780 715,690 735,620")

PATCH = blob("-5,922! 5,922! 107,966! 100,990 94,1022 92,1030! -5,1030!")
STRIPES = blob("313,843! 357,905! 355,1030! 318,988!")


def _l(d, fill, opacity=1.0):
    return Shape(d, fill, clip=LEFT, opacity=opacity)


def _r(d, fill, opacity=1.0):
    return Shape(d, fill, clip=RIGHT, opacity=opacity)


def _glint(d, x1, y1, x2, y2, clip):
    """Un reflejo iridiscente: borde coral que se funde con el verde."""
    return Shape(d, linear(x1, y1, x2, y2, (0.0, CORAL), (0.22, OLIVE), (0.8, OLIVE), (1.0, CORAL)), clip=clip)


LEFT_SHAPES = (
    Shape(LEFT, linear(0, 900, 370, 700, (0.0, VIOLET), (0.75, VIOLET), (1.0, "#5c40d8")), ink=5),
    # filo verde de la solapa y del frente
    line(curve("207,622 232,603 272,586 300,581 316,590"), 1, 11, 4, color=OLIVE),
    line(curve("212,632 240,612 280,596 304,592"), 1, 7, 1, color=alpha(CORAL, 0.85)),
    line(curve("300,582 322,598 336,650 348,710 362,780 372,840 371,920 366,1030"), 4, 19, 12, color=OLIVE),
    line(curve("300,600 322,650 336,710 350,780 358,850 358,1030"), 1, 9, 6, color=alpha(CORAL, 0.75)),
    line(curve("306,586 325,610 340,670 352,730 364,790 372,860 368,950 364,1030"), 2, 4, 3),
    line(curve("376,850 374,920 370,1030"), 2, 3.5, 3),
    # reflejos del hombro y la manga
    line(curve("168,772 190,748 218,730 245,716"), 2, 22, 2, color=alpha(PINK, 0.9)),
    _glint(blob("171,768! 200,790 228,800 245,830 265,878 276,915! 250,885 224,850 196,808"), 190, 770, 260, 900, LEFT),
    _glint(blob("118,808! 140,812 180,842 205,885 222,925 249,956! 215,930 200,908 215,962! 180,935 150,898 130,862"),
           110, 830, 240, 940, LEFT),
    line(curve("108,934 132,968 162,1004 188,1030"), 1, 17, 8, color=CORAL),
    line(curve("116,938 146,975 180,1012 200,1030"), 1, 10, 6, color=OLIVE),
    # pliegues y costuras
    line(curve("115,758 145,762 170,772 195,797 208,828 214,845"), 1, 8, 0.5),
    line(curve("220,684 250,697 275,716 288,740 300,765 305,789"), 3, 8, 0.5),
    line(curve("220,686 238,689 247,694"), 1, 3.5, 0.5),
    line(curve("268,702 278,716 281,724"), 1, 4, 0.5),
    line(curve("292,745 298,756 299,762"), 0.5, 3.5, 0.5),
    line(curve("224,883 245,912 256,945 262,990 256,1022 250,1030"), 0.5, 11, 1),
    line(curve("96,982 130,985 165,1012 192,1024"), 0.5, 4, 0.5),
    line(curve("316,840 306,900 300,950 296,1000 290,1030"), 0.5, 4.5, 1),
    line(curve("322,842 326,880 316,940 308,1000 305,1030"), 0.5, 3, 1),
    line(curve("115,744 92,772 66,806"), 1, 4.5, 1),
    # franjas
    Shape(STRIPES, NIGHT, ink=3),
    Shape(blob("318,890! 335,870 344,882 318,915"), VIOLET, clip=STRIPES),
    Shape(blob("318,940! 355,895 355,918 318,966"), VIOLET, clip=STRIPES),
    Shape(blob("322,990! 355,948 355,972 334,1000"), VIOLET, clip=STRIPES),
    line(curve("306,835 306,900 309,990 320,1002 350,1030"), 1, 3.5, 2),
    # la cruz
    Shape(blob("21,860! 45,848! 38,824! 55,815! 66,838! 90,826! 100,844! 76,856! 86,884! 67,896! 56,868! 31,882!"),
          NIGHT),
    # parche de letras (dibujado, no es una fuente)
    Shape(PATCH, VIOLET, ink=5),
    line(curve("-5,933 4,934 96,972 85,1030"), 2.5, 2.5, 2.5),
    Shape("M 72 970 L 54 964 L 44 976 L 36 1006 L 40 1020 L 56 1028 L 70 1022 L 78 996 L 60 990 L 57 1002 "
          "L 64 1004 L 61 1013 L 53 1015 L 49 1009 L 55 983 L 60 978 L 69 981 Z", NIGHT),
    Shape("M -5 954 L 20 962 L 17 978 L 6 975 L -5 1020 Z M -5 1000 L 8 1003 L 4 1018 L -5 1016 Z", NIGHT),
    # pin de carita
    Shape(ellipse(275, 647, 24, 31), linear(252, 625, 300, 670, VIOLET, "#7458e8"), ink=4),
    Shape(ellipse(274, 647, 18, 24), None, ink=2),
    line(curve("288,626 296,645 292,664 284,674"), 0.5, 5, 0.5, color=alpha("#d8c890", 0.9)),
    Shape(ellipse(264, 640, 2.2, 3.8), INK),
    Shape(ellipse(281, 636, 2.2, 3.8), INK),
    line(curve("262,652 267,660 275,662 283,657 287,649"), 1, 3.2, 1),
)

RIGHT_SHAPES = (
    # el frente derecho, entre el escote y la manga
    Shape(FRONT, linear(640, 860, 730, 960, (0.0, "#2b37a4"), (0.45, "#4440c0"), (1.0, VIOLET)), ink=4),
    line(curve("668,884 668,930 656,985 640,1030"), 1, 4.5, 2),
    line(curve("690,900 684,945 676,990 668,1030"), 0.5, 3, 1),
    Shape(RIGHT, linear(700, 800, 1010, 940, (0.0, VIOLET), (0.62, VIOLET), (0.85, "#76d048"), (1.0, LIME)), ink=5),
    # solapa
    line(curve("746,572 790,592 832,617 840,636 824,672 798,722 770,775 740,830"), 3, 20, 4, color=LIME),
    line(curve("840,632 818,665 790,718 762,768 735,825"), 1, 11, 2, color=alpha(CORAL, 0.85)),
    line(curve("848,642 832,668 800,730 778,758"), 1, 5, 1, color=LIME),
    # hombro
    _r(blob("830,712! 894,748 897,768 876,830 858,872 866,830 868,800 840,788 815,782 806,800 812,765"),
       linear(815, 725, 870, 850, LIME, LIME, OLIVE)),
    line(curve("808,792 822,770 845,780 868,798 872,820"), 1, 11, 1, color=alpha(CORAL, 0.95)),
    line(curve("912,775 935,815 958,870 972,920 985,960"), 4, 40, 10, color=LIME),
    _r(blob("905,770 930,815 900,850 884,880 868,905 880,840 892,800"), LIME),
    line(curve("862,880 885,840 898,815 912,830 935,880 962,945 985,1000"), 1, 14, 3, color=alpha(CORAL, 0.8)),
    _r(blob("720,990! 770,968 820,925 850,920 890,962 905,970 940,992 975,1030 760,1030"),
       linear(790, 930, 890, 1030, LIME, OLIVE, "#8cd048")),
    line(curve("748,1005 790,1000 828,1012 850,1030"), 1, 18, 8, color=alpha(CORAL, 0.8)),
    # interior oscuro del cuello
    Shape(INNER, NIGHT, ink=4),
    # tinta
    line(curve("836,614 848,638 815,695 780,755 755,800 735,850"), 3, 5.5, 1),
    line(curve("798,734 830,708 862,725 894,748 900,768"), 3, 5, 3),
    line(curve("899,768 890,800 878,842 862,878 855,905"), 3, 6, 0.5),
    line(curve("862,880 872,905 888,945 905,970 940,992 958,1012 972,1030"), 1, 7, 2),
    # puño de la manga
    Shape(blob("810,899! 830,896 843,900 842,915 828,935 808,950 780,968 752,992 722,1004 700,1006! 712,975 740,950 "
               "775,922"), NIGHT, ink=4),
    line(curve("845,898 868,920 885,945 892,958 884,985 878,1010 880,1030"), 2, 6.5, 2),
    line(curve("700,1006 706,1022 715,1030"), 3, 4, 2),
    # parche redondo
    Shape(ellipse(992, 938, 22, 48), LIME, ink=4),
    Shape(ellipse(992, 940, 14, 36), None, ink=3.5),
    line(curve("986,925 994,940 1002,946"), 1, 5, 1),
)

GROUP_LEFT = Group("jacket", (*LEFT_SHAPES, *RIGHT_SHAPES), motion="torso", pivot=(512, 1024))
