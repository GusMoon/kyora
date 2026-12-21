"""El tema: sus medidas casan entre sí y todo lo que la interfaz le pide existe. Y la pila del selector de ventanas."""
from kyora.ui.theme import THEME


def test_theme_is_consistent():
    assert THEME.panel_radius == THEME.card_radius == THEME.radius == 0  # esquinas rectas
    assert THEME.insets() == (0, 0, 0, 0)  # sin marco: las ventanas usan toda la pantalla
    assert (THEME.text_px, THEME.label_px) == (15, 12)  # contenido y rótulos (docs/diseno.md)
    assert THEME.focus_radius == 8  # la ventana activa sigue como Windows 11
    assert 0 < THEME.desk_veil < 0.5  # el fondo de pantalla se ve: el velo es ligero
    assert 24 <= THEME.model_fps <= 30  # el modelo, fluido pero sin gastar de más
    assert THEME.warm != THEME.jv_cyan  # el acento naranja se distingue del cian


def test_every_theme_field_used_by_the_ui_exists():
    """Un campo del tema que se lee y no existe solo fallaba al pintar el contorno: se comprueba todo el código."""
    import re
    from pathlib import Path

    from kyora.ui.theme import Theme

    fields = set(Theme.__dataclass_fields__) | {"insets", "with_accent"}
    used = set()
    for path in (Path(__file__).parent.parent / "kyora" / "ui").glob("*.py"):
        used |= set(re.findall(r"\b(?:theme|t)\.([a-z_]+)\b", path.read_text(encoding="utf-8")))
    assert not (used - fields - {"x", "y", "width", "height"}), sorted(used - fields)


def test_waiting_stack_centers_the_chosen_card_and_narrows_the_rest():
    from itertools import pairwise

    from kyora.ui.switcher import stack_layout

    rects = stack_layout([1.6] * 5, 2, 1000, 800)
    widths = [w for _, _, w, _ in rects]
    assert widths[2] == max(widths) and widths[1] == widths[3] > widths[0] == widths[4]
    _, y, _, h = rects[2]
    assert abs(y + h / 2 - 400) < 1e-6                        # la elegida, centrada en vertical
    assert all(r[0] == 0 for r in rects)                       # alineadas a la izquierda
    for (_, y1, _, h1), (_, y2, _, _) in pairwise(rects):
        assert abs(y1 + h1 - y2) < 1e-6                       # sin hueco entre tarjetas
    assert stack_layout([], 0, 1000, 800) == []
