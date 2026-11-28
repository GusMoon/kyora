"""El dibujo completo: las capas de atrás hacia delante. Cada parte vive en su módulo, solo como datos."""
from kyora.ui.avatar.art import (
    accessories,
    eyes,
    face,
    hair_back,
    hair_front,
    hand,
    jacket,
    mouth,
    torso,
)

# en este orden se pueden recargar en caliente desde la vista previa
MODULES = ("hair_back", "torso", "jacket", "face", "eyes", "mouth", "hair_front", "accessories", "hand")

GROUPS = (
    *hair_back.GROUPS,
    torso.GROUP,
    jacket.GROUP_LEFT,
    face.GROUP,
    eyes.GROUP,
    mouth.GROUP,
    *accessories.GROUPS,
    *hair_front.GROUPS,
    hand.GROUP,
)
