"""Ojos y cejas. Cambian con la pose: el párpado baja, la mirada se mueve y las cejas suben o bajan."""
from kyora.core.avatar_path import morph, shift
from kyora.ui.avatar.art.spec import (
    INK,
    MINT,
    Group,
    Shape,
    blob,
    curve,
    ellipse,
    line,
    linear,
)

# ---- ojo izquierdo (a la izquierda de quien mira) ----
# la abertura: arriba de fuera a dentro y abajo de dentro a fuera; cerrada, el borde de arriba baja al de abajo
OPEN_L = blob("397,364! 408,356 421,349 442,346 463,350 476,358 488,369! 470,373 450,377 430,378 413,374")
SHUT_L = blob("397,367! 408,371 421,374 442,375 463,374 476,372 488,371! 470,373 450,377 430,378 413,375")
# la raya gruesa del párpado de arriba, con la punta alargada
LINER_L = blob("373,355! 388,352 397,348 404,343 420,337 440,336 460,340 476,350 489,369! 474,360 460,353 442,349 "
               "424,352 411,359 401,367 395,371 394,364 383,361")
SHUT_LINER_L = blob("373,361! 388,364 397,367 404,370 420,374 440,376 460,374 476,371 489,370! 474,377 460,381 442,383 "
                    "424,382 411,379 401,374 395,375 394,370 383,366")
LASHES_L = ("398,350 390,345 384,346", "405,343 401,337 395,334", "420,338 416,332 411,330")
LOW_L = "392,367 405,373 420,378 440,379 458,375"
LOW_LASHES_L = ("404,373 400,377 398,381", "413,376 411,380 410,383", "424,378 423,382 422,385")

OPEN_R = blob("570,369! 582,358 596,350 616,346 636,349 650,356 662,364! 648,373 630,378 608,379 588,374")
SHUT_R = blob("570,371! 582,373 596,374 616,375 636,374 650,371 662,367! 648,374 630,378 608,379 588,375")
LINER_R = blob("569,368! 582,350 598,340 618,336 640,337 654,343 662,348 671,353 687,356! 676,361 664,364 663,371 "
               "657,367 647,359 634,352 616,349 598,352 584,359")
SHUT_LINER_R = blob("569,370! 582,377 598,381 618,383 640,381 654,377 662,374 671,368 687,361! 676,366 664,370 663,375 "
                    "657,375 647,378 634,380 616,379 598,376 584,372")
LASHES_R = ("660,350 668,345 674,346", "653,343 658,337 663,335", "638,338 643,332 648,330")
LOW_R = "667,365 654,372 640,378 618,380 598,376"
LOW_LASHES_R = ("655,372 659,376 661,380", "646,376 648,380 649,383", "635,379 636,383 637,386")

BROW_L = blob("381,324! 391,310 404,302 426,295 448,297 466,303 482,311 497,327! 483,320 464,313 446,308 424,305 "
              "406,308 392,315")
BROW_R = blob("561,326! 576,309 594,301 618,296 640,295 654,301 664,309 672,324! 658,312 640,306 620,307 598,311 "
              "580,318")
BROW_HAIRS = ("478,308 488,316 496,328", "580,308 570,316 563,327")

IRIS_RADIUS = 21


def _eye(open_d, shut_d, liner, shut_liner, lashes, low, low_lashes, iris_x, lid, gaze_x, gaze_y, high_x):
    opening = morph(open_d, shut_d, lid)
    x, y = iris_x + gaze_x, 361 + gaze_y
    drop = 28 * lid  # las pestañas de arriba bajan con el párpado
    shapes = [
        Shape(opening, linear(x - 40, 345, x + 40, 380, "#c9c98e", "#dcdd9c", "#d9a6b0")),
        Shape(blob("380,340 500,340 500,356 440,350 380,360") if iris_x < 500 else
              blob("560,340 680,340 680,360 620,350 560,356"), "#80805090", clip=opening),
        Shape(ellipse(x, y, IRIS_RADIUS, IRIS_RADIUS + 1), linear(x, y - 22, x, y + 22, "#15102c", "#4a3c60"),
              ink=3.5, clip=opening),
        Shape(ellipse(x, y - 1, 10, 11), "#120c26", clip=opening),
        Shape(ellipse(x + 3, y + 12, 10, 5), "#6a5a7a80", clip=opening),
        # los reflejos
        Shape(blob(f"{x + high_x - 1},{y - 6} {x + high_x + 7},{y - 7} {x + high_x + 14},{y - 3} "
                   f"{x + high_x + 7},{y - 1} {x + high_x},{y - 2}"), MINT, clip=opening),
        Shape(ellipse(x + 13, y + 7, 2.4, 2.4), "#d8d8f0c0", clip=opening),
        Shape(morph(liner, shut_liner, lid), INK),
        line(curve(low), 0.8, 3.6, 0.8),
    ]
    shapes += [line(shift(curve(d), 0, drop * 0.8), 3, 2.4, 0.4) for d in lashes]
    shapes += [line(curve(d), 2.4, 1.8, 0.3) for d in low_lashes]
    return shapes


def shapes(pose):
    left = _eye(OPEN_L, SHUT_L, LINER_L, SHUT_LINER_L, LASHES_L, LOW_L, LOW_LASHES_L, 441, pose.lid, pose.gaze_x,
                pose.gaze_y, 7)
    right = _eye(OPEN_R, SHUT_R, LINER_R, SHUT_LINER_R, LASHES_R, LOW_R, LOW_LASHES_R, 610, pose.lid, pose.gaze_x,
                 pose.gaze_y, 7)
    brows = [Shape(shift(BROW_L, 0, pose.brow_l), INK), Shape(shift(BROW_R, 0, pose.brow_r), INK),
             line(shift(curve(BROW_HAIRS[0]), 0, pose.brow_l), 1, 3, 0.3),
             line(shift(curve(BROW_HAIRS[1]), 0, pose.brow_r), 1, 3, 0.3)]
    return (*left, *right, *brows)


GROUP = Group("eyes", shapes, motion="head", silhouette=False)
