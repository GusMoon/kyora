"""Todo el diseño de Kyora: colores, medidas, curvas y tiempos. Es la única fuente de diseño.

Las medidas están en píxeles lógicos de Qt (con la pantalla al 125 % un píxel lógico son 1,25 físicos).
Estilo HUD sci-fi limpio (ver Docs/DISEÑO.md): grafito fijo, líneas de 1 px, esquinas rectas y un solo acento, que
sale del fondo de pantalla y se reserva para lo activo, lo seleccionado y lo que tiene el foco.
"""
from dataclasses import dataclass, replace


def luminance(color):
    """Luminancia relativa (0 a 1, la de WCAG) de un color "#rrggbb"."""
    rgb = color.lstrip("#")[-6:]
    parts = [int(rgb[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    r, g, b = (c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4 for c in parts)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    """Contraste (1 a 21) entre dos colores "#rrggbb"."""
    light, dark = sorted((luminance(a), luminance(b)), reverse=True)
    return (light + 0.05) / (dark + 0.05)


def readable_on(color, background, ratio=4.5):
    """`color` mezclado con blanco lo justo para que se lea sobre `background` con ese contraste."""
    rgb = color.lstrip("#")[-6:]
    parts = [int(rgb[i:i + 2], 16) for i in (0, 2, 4)]
    for step in range(21):
        mixed = "#" + "".join(f"{round(c + (255 - c) * step / 20):02x}" for c in parts)
        if contrast(mixed, background) >= ratio:
            return mixed
    return "#ffffff"


@dataclass(frozen=True)
class Theme:
    # ---------- colores (#rrggbb o #aarrggbb, como los entiende QColor) ----------
    frame: str = "#08090b"  # fondo de los paneles (grafito); encima va la cuadrícula
    frame_edge: str = "#1fffffff"  # borde fino del buscador que sale del marco
    ink: str = "#f3f4f6"
    dim: str = "#9aa1ac"
    warn: str = "#ff6b6b"  # uso alto (CPU, RAM o disco por encima de `warn_at`)
    hover: str = "#14ffffff"
    field: str = "#cc101216"  # campos: se adivina la cuadrícula
    line: str = "#1fffffff"
    # acento: se sustituye por el color principal del fondo de pantalla (ver with_accent); "gold" es el nombre histórico
    gold: str = "#e3b25a"
    gold_soft: str = "#29e3b25a"
    gold_line: str = "#80e3b25a"
    on_accent: str = "#0a0b0d"  # la letra sobre un relleno del acento (ver with_accent)
    accent_text: str = "#e3b25a"  # el acento para letra pequeña: aclarado hasta contraste 4,5:1

    # ---------- cuadrícula del fondo (kyora/ui/hud.py) ----------
    grid_cell: int = 128  # lado de cada cuadro
    grid_step: int = 32  # separación de los puntitos de dentro (nunca caen sobre una línea) y paso de las ventanas
    grid_line: str = "#09ffffff"
    grid_dot: str = "#18ffffff"
    hud_line: str = "#10ffffff"  # la cuadrícula sobre el fondo de pantalla (el escritorio de Kyora)
    hud_dot: str = "#26ffffff"

    # ---------- ventanas emergentes (kyora/ui/hud.py `paint_card`) ----------
    card_edge: str = "#3dffffff"  # su borde de 1 px
    card_alpha: float = 0.97  # casi opacas: lo de detrás apenas se adivina (más se confunde con el texto)
    card_veil: str = "#0dffffff"  # el velo claro que las separa del fondo
    card_head: int = 56  # alto del título con su subtítulo

    # ---------- piezas HUD ----------
    radius: int = 0  # esquinas rectas en todo (salvo diales, botones circulares y la ventana activa)
    edge_strong: str = "#57ffffff"  # borde de lo que está bajo el ratón
    bracket_len: int = 12  # corchetes de las esquinas
    bracket_inset: int = 5
    bracket_w: int = 2
    seg_gap: int = 2  # separación de las barras segmentadas

    # ---------- marco ----------
    bar_width: int = 0  # sin marco: las ventanas usan toda la pantalla (los paneles salen de los bordes)
    frame_width: int = 0
    hole_radius: int = 16  # esquinas de las pantallas completas (fondos, apagar) y de las ventanas fantasma

    # ---------- ventanas dentro del hueco ----------
    window_gap: int = 6  # separación pequeña entre ventanas del mosaico (≈ 8 px a 125 %)
    window_margin_single: int = 12  # margen con el marco con una sola ventana (15 px reales a 125 %; el doble de su sombra)
    window_margin_multi: int = 12  # y con varias: el mosaico se separa del marco, pero no entre ventanas

    # ---------- relieve del marco (skeuomorfismo moderno) ----------
    frame_light: str = "#101216"  # parte alta del marco (le da la luz): siempre gris muy oscuro
    frame_dark: str = "#101216"  # parte baja
    # el hueco y las piezas que sobresalen (buscador, cápsulas, paneles) llevan el mismo borde; el interior, con sombra
    edge_dark: str = "#b3000000"  # línea oscura fina por fuera: más oscura que el filete aunque el fondo sea claro
    edge_light: str = "#40ffffff"  # filete de luz por dentro, igual en todo el contorno
    edge_shadow_size: float = 6.0  # sombra corta y suave que el borde interior proyecta sobre el fondo
    edge_shadow_alpha: float = 0.35  # su opacidad pegada al borde; igual en los 4 lados
    edge_width: float = 1.6
    capsule: str = "#1d2025"  # fondo de las cápsulas (escritorios): algo más claro que el panel
    panel_radius: float = 0.0  # esquinas rectas
    capsule_pressed: str = "#101216"  # píldora hundida del elemento activo
    dots_pill: str = "#08090b"  # píldora de los escritorios
    dot_busy: str = "#d6d6d6"  # escritorio con ventanas
    dot_empty: str = "#3a3a3a"  # escritorio vacío
    dot_active: str = "#ffffff"  # círculo grande del escritorio activo (con su número en `dots_pill`)

    # ---------- barra lateral ----------
    font_family: str = "Space Grotesk"  # contenido (ver kyora/ui/fonts.py)
    mono_family: str = "IBM Plex Mono"  # rótulos técnicos
    font_px: int = 12  # el único tamaño de letra de toda la aplicación (solo cambia la negrita)
    small_px: int = 12
    text_px: int = 15  # contenido
    label_px: int = 12  # rótulos en mayúsculas
    tracking: float = 1.1  # separación de las letras de los rótulos (px)
    icon_px: int = 18  # el único tamaño de los iconos (glifos e iconos de apps de los paneles)
    item_size: int = 32  # alto y ancho de cada botón de la barra
    item_radius: int = 0
    bar_icon: int = 18  # todos los iconos de la barra miden lo mismo
    value_h: int = 46  # alto de un icono con su valor debajo (CPU, RAM, batería, clima)
    raised_top: str = "#1d2025"  # el icono en uso sobresale en relieve: degradado claro arriba
    raised_bottom: str = "#14161a"
    gauge_size: int = 30  # anillos de CPU, RAM y disco
    warn_at: int = 90  # % a partir del cual un anillo se pinta con `warn`

    # ---------- buscador: sale del borde superior del marco ----------
    search_width: int = 640
    search_rows: int = 6  # opciones que caben a la vez encima del campo de escritura
    search_start_width: float = 1.0  # ancho al nacer, como fracción del final: sale ya con su tamaño real
    joint_radius: int = 0  # el panel nace recto del borde
    corner_radius: int = 0  # esquinas rectas
    search_padding: int = 16
    open_ms: int = 190  # con OutQuint: arranca con soltura y se asienta despacio, sin rebote
    close_ms: int = 130  # con InOutCubic: suave al empezar y al terminar
    morph_ms: int = 200  # el panel de arriba se transforma de una página a otra
    top_width: int = 420  # ancho del panel superior con solo la fila de estado
    dock_corner: int = 0  # esquinas de los paneles de los bordes (arriba, izquierda y buscador)
    dock_tab: int = 0  # sin pestañitas: la pieza cuelga recta del borde
    dock_shadow_size: float = 4.0  # la única sombra de los paneles: pegada al borde y sutil
    dock_shadow_alpha: float = 0.3
    scrim_alpha: float = 0.38  # cuánto se oscurece la pantalla cuando sale un panel
    scrim_ms: int = 150
    content_fade_ms: int = 90

    # ---------- panel superior (Win+I/E/T/B/K): Lobby, Archivos, Tareas, Segundo Cerebro y Kyora ----------
    hub_width: float = 0.68  # fracción del ancho del hueco
    hub_height: float = 0.74  # fracción del alto del hueco
    card: str = "#14161a"  # tarjeta exterior
    card_inner: str = "#101216"  # fondo de la mini barra de secciones
    card_line: str = "#1fffffff"  # borde fino de las píldoras
    card_radius: float = 0.0
    # placas de cristal (como la referencia): degradado suave, borde casi invisible y un filete de luz arriba
    # placas skeumórficas (ver Docs/DISEÑO.md): opacas, degradado suave, filete de luz arriba y sombra corta debajo
    plate_top: str = "#14161a"
    plate_bottom: str = "#14161a"
    plate_pick: str = "#282c33"  # la placa elegida, más clara
    plate_hi: str = "#30ffffff"  # el filete de luz (con un toque del segundo color del fondo)
    second: str = "#e3b25a"  # el segundo color que más ocupa el fondo de pantalla
    third: str = "#c98f4a"  # el tercero (legible sobre gris oscuro)
    fourth: str = "#a8754a"  # y el cuarto
    wall_colors: tuple = ()  # los 4 colores que más se repiten del fondo de pantalla, tal cual (no se tocan)
    glass_top: str = "#14161a"
    glass_bottom: str = "#101216"
    glass_edge: str = "#1fffffff"
    glass_hi: str = "#24ffffff"  # resaltado suave (la hora de AHORA, lo elegido en las listas)
    pick_bg: str = "#f2f2f2"  # lo elegido en claro con tinta oscura (hoy, la tarea abierta, la sección activa)
    pick_ink: str = "#0a0b0d"
    positive: str = "#7ce38b"  # cambios a mejor (como el +12 % de la referencia)
    nav_active_top: str = "#282c33"  # píldora en relieve de la sección activa
    nav_active_bottom: str = "#282c33"
    bar_chart: str = "#4a4d52"  # barras de la gráfica; la actual va más clara
    # estados de las tareas: el círculo de cada fila (con su halo) y la pestaña
    status_pending: str = "#8f9bb3"
    status_doing: str = "#e8b04a"
    status_review: str = "#58c47e"
    status_done: str = "#9b7bea"
    ring_track: str = "#0affffff"  # pista de los anillos de RAM y CPU
    explorer_font_px: int = 15  # el resto de la interfaz usa 15 px como mínimo (la barra es la excepción)
    explorer_icon: int = 48  # iconos de la vista en cuadrícula
    explorer_sidebar: int = 230  # lugares y árbol de carpetas
    explorer_preview: int = 340  # vista previa (Espacio)

    # ---------- contorno de la ventana activa ----------
    focus_color: str = "#e3b25a"
    focus_width: float = 1.2  # la línea fina de luz
    focus_glow: float = 7.0  # halo de la luz neón alrededor del borde
    focus_core: str = "#f4f0ff"  # núcleo casi blanco de la luz neón (se tiñe un poco del acento)
    focus_glow_alpha: float = 0.45  # intensidad de esa luz pegada al borde
    focus_draw_ms: int = 15000  # lo que tarda la luz en dar sus vueltas y llenar el borde de la ventana nueva (luego se para)
    focus_gap: float = -1.0  # justo sobre el píxel del borde de la ventana: pegadas, por fuera pisaría a la vecina
    focus_radius: float = 8.0  # esquina de las ventanas de Windows 11 (Kyora deja su borde como lo dibuja Windows)
    focus_rest: float = 0.85  # opacidad final: al cambiar de ventana aparece con un fundido, sin deslizarse ni destellar
    focus_fade_ms: int = 90

    # ---------- resaltado del hueco destino al arrastrar ----------
    drop_color: str = "#4fe3b25a"
    drop_line: str = "#c0e3b25a"
    drop_radius: float = 0.0

    def with_accent(self, color):
        """Copia del tema con `color` (#rrggbb) como acento en la selección, el contorno y el arrastre."""
        rgb = color.lstrip("#")
        return replace(
            self, gold=f"#{rgb}", gold_soft=f"#29{rgb}", gold_line=f"#80{rgb}", focus_color=f"#{rgb}",
            drop_color=f"#4f{rgb}", drop_line=f"#c0{rgb}",
            on_accent="#0a0b0d" if luminance(color) > 0.18 else "#ffffff",
            accent_text=readable_on(color, self.card),
        )

    def with_palette(self, colors):
        """Copia del tema con los colores sacados del fondo de pantalla (ver kyora/ui/accent.py): fondos oscuros
        teñidos, texto claro y el acento. Sin colores, el tema se queda igual."""
        colors = dict(colors or {})
        accent = colors.pop("accent", None)
        theme = self.with_accent(accent) if accent else self
        return replace(theme, **colors)

    def margins(self):
        """(separación entre ventanas, margen con una ventana, margen con varias), en píxeles lógicos."""
        return self.window_gap, self.window_margin_single, self.window_margin_multi

    def insets(self):
        """(izquierda, arriba, derecha, abajo) que ocupa el marco alrededor del hueco, en píxeles lógicos."""
        return self.bar_width, self.frame_width, self.frame_width, self.frame_width


THEME = Theme()
