"""Todo el diseño de Kyora: colores, medidas, curvas y tiempos. Es la única fuente de diseño.

Las medidas están en píxeles lógicos de Qt (con la pantalla al 125 % un píxel lógico son 1,25 físicos).
Estilo HUD sci-fi limpio (ver docs/diseno.md): grafito fijo, líneas de 1 px, esquinas rectas y un solo acento, que
sale del fondo de pantalla y se reserva para lo activo, lo seleccionado y lo que tiene el foco.
"""
import colorsys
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


HOLO_GRAY = "#e4eef7"  # el holograma sobre un fondo sin color: un blanco frío


def hologram_tone(color, background="#08090b"):
    """El tono del holograma del Server: el matiz del acento (que sale del fondo de pantalla) encendido, para que se vea
    sobre el fondo oscurecido; con un acento gris, un blanco frío."""
    rgb = color.lstrip("#")[-6:]
    hue, saturation, _value = colorsys.rgb_to_hsv(*(int(rgb[i:i + 2], 16) / 255 for i in (0, 2, 4)))
    if saturation < 0.14:
        return HOLO_GRAY
    parts = colorsys.hsv_to_rgb(hue, min(max(saturation, 0.40), 0.58), 1.0)
    return readable_on("#" + "".join(f"{round(c * 255):02x}" for c in parts), background, 7.0)


@dataclass(frozen=True)
class Theme:
    # ---------- colores (#rrggbb o #aarrggbb, como los entiende QColor) ----------
    frame: str = "#08090b"  # fondo de los paneles (grafito)
    frame_edge: str = "#1fffffff"  # borde fino del buscador que sale del marco
    ink: str = "#f3f4f6"
    dim: str = "#9aa1ac"
    warn: str = "#ff6b6b"  # uso alto (CPU, RAM o disco por encima de `warn_at`)
    hover: str = "#14ffffff"
    field: str = "#cc101216"  # campos
    line: str = "#1fffffff"
    # acento: se sustituye por el color principal del fondo de pantalla (ver with_accent); "gold" es el nombre histórico
    gold: str = "#e3b25a"
    gold_soft: str = "#29e3b25a"
    gold_line: str = "#80e3b25a"
    on_accent: str = "#0a0b0d"  # la letra sobre un relleno del acento (ver with_accent)
    accent_text: str = "#e3b25a"  # el acento para letra pequeña: aclarado hasta contraste 4,5:1
    holo: str = "#ffd38a"  # las líneas y la luz del holograma del Server (ver hologram_tone y with_accent)

    # ---------- el escritorio (kyora/ui/hudscreen.py, deskInfo.py y deskScene.py) ----------
    desk_veil: float = 0.32  # el velo oscuro sobre el fondo de pantalla (0 a 1): poco, se ve el fondo
    clock_px: int = 54  # la hora, en el panel de arriba a la izquierda
    date_px: int = 15  # la fecha, debajo de la hora
    desk_top_room: int = 64  # el aire de arriba: lo emergente va por debajo si cabe
    band_height: int = 0  # sin banda abajo (desde el 11/12/2026 la información va en los paneles de los lados)
    desk_gap: int = 16  # entre lo emergente y el borde de abajo
    model_fps: int = 30  # los fotogramas por segundo del escritorio (deskScene.py), solo mientras se ve
    core_share: float = 1.0  # el tamaño del reactor (deskCore.py) respecto al de la imagen de referencia

    # ---------- el fondo HUD (kyora/ui/hudBackdrop.py) ----------
    desk_style: str = "hud"  # "hud": fondo propio casi negro con el holograma; "wallpaper": el fondo de pantalla
    hud_accent: str = "#1898f0"  # el acento con el fondo HUD: el azul eléctrico de la referencia
    hud_base: str = "#030e20"  # el azul oscuro del centro (detrás del reactor): apenas se distingue del negro
    hud_edge: str = "#01030a"  # casi negro en los bordes
    wall_light: float = 0.22  # lo que se deja ver del fondo de pantalla, oscurecido (0 a 1)
    warm: str = "#ff8a3d"  # el naranja de lo resaltado del edificio y de las etiquetas de los paneles de cristal

    # ---------- los paneles del escritorio (kyora/ui/glass.py; los campos van con `holo_`) ----------
    holo_line: str = "#c21898f0"  # su contorno de 1 px (los paneles son rectos, sin fondo ni halo)

    # ---------- el estilo JARVIS (ver docs/diseno.md, «Estilo JARVIS»): con el fondo HUD, en toda la app ----------
    jv_cyan: str = "#1898f0"  # líneas, valores y lo elegido: el azul vivo de la referencia
    blue_mid: str = "#0868a8"  # los trazos secundarios del escritorio
    blue_deep: str = "#085888"  # los del fondo, los más apagados
    blue_pale: str = "#b4e4ee"  # los contornos claros de las piezas y los números encendidos
    jv_ink: str = "#dff1ff"  # el texto: blanco con un toque cian
    jv_dim: str = "#7ba4c8"  # el texto secundario: cian grisáceo
    jv_fill: str = "#040b16"  # el relleno de los paneles: marino casi negro
    jv_scan: int = 9  # la opacidad (0 a 255) de las líneas de barrido de los paneles

    # ---------- componentes (kyora/ui/hud.py `paint_panel`) ----------
    card_edge: str = "#3dffffff"  # su borde de 1 px
    card_alpha: float = 0.97  # casi opacas: lo de detrás apenas se adivina (más se confunde con el texto)
    card_veil: str = "#0dffffff"  # el velo claro que las separa del fondo
    card_head: int = 56  # alto del título con su subtítulo
    corner_len: int = 14  # las escuadras en L de las esquinas de los componentes y las ventanas
    corner_color: str = "#d9ffffff"
    chamfer: int = 14  # el corte en diagonal de las esquinas de arriba a la derecha y de abajo a la izquierda
    trace_in_ms: int = 180  # lo que tarda un componente en trazarse al aparecer
    trace_out_ms: int = 110  # ...y en recogerse al irse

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

    content_fade_ms: int = 90

    # ---------- panel superior (Win+I/E/T/B/K): Lobby, Archivos, Tareas y Kyora ----------
    hub_width: float = 0.68  # fracción del ancho del hueco
    hub_height: float = 0.74  # fracción del alto del hueco
    card: str = "#14161a"  # tarjeta exterior
    card_inner: str = "#101216"  # fondo de la mini barra de secciones
    card_line: str = "#1fffffff"  # borde fino de las píldoras
    card_radius: float = 0.0
    # placas de cristal (como la referencia): degradado suave, borde casi invisible y un filete de luz arriba
    # placas skeumórficas (ver docs/diseno.md): opacas, degradado suave, filete de luz arriba y sombra corta debajo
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

    # ---------- escuadras de las ventanas (kyora/ui/frame.py) ----------
    focus_color: str = "#e3b25a"
    focus_width: float = 1.2
    focus_gap: float = -1.0  # justo sobre el píxel del borde de la ventana: pegadas, por fuera pisaría a la vecina
    focus_radius: float = 8.0  # esquina de las ventanas de Windows 11 (las ventanas fantasma y la del arrastre)
    focus_rest: float = 0.85  # opacidad final: al aparecer entran con un fundido, sin deslizarse ni destellar
    focus_fade_ms: int = 90

    def with_accent(self, color):
        """Copia del tema con `color` (#rrggbb) como acento en la selección y las escuadras."""
        rgb = color.lstrip("#")
        return replace(
            self, gold=f"#{rgb}", gold_soft=f"#29{rgb}", gold_line=f"#80{rgb}", focus_color=f"#{rgb}",
            on_accent="#0a0b0d" if luminance(color) > 0.18 else "#ffffff",
            accent_text=readable_on(color, self.card), holo=hologram_tone(color, self.frame),
        )

    def with_palette(self, colors):
        """Copia del tema con los colores sacados del fondo de pantalla (ver kyora/ui/accent.py): fondos oscuros
        teñidos, texto claro y el acento. Sin colores, el tema se queda igual."""
        colors = dict(colors or {})
        accent = colors.pop("accent", None)
        theme = self.with_accent(accent) if accent else self
        return replace(theme, **colors)

    def jarvis(self):
        """Copia del tema con el estilo JARVIS: paneles marinos con líneas, valores y selección en cian, texto blanco
        cian y el secundario en cian grisáceo. El holograma (`holo`, el de los modelos y el fondo) no cambia."""
        cyan = self.jv_cyan.lstrip("#")
        return replace(
            self, gold=f"#{cyan}", gold_soft=f"#2e{cyan}", gold_line=f"#99{cyan}", focus_color=f"#{cyan}",
            accent_text=readable_on(f"#{cyan}", self.jv_fill, 7.0), on_accent="#04101c", ink=self.jv_ink, dim=self.jv_dim, frame=self.jv_fill,
            field=f"#cc{self.jv_fill.lstrip('#')}", line=f"#38{cyan}", hover=f"#1a{cyan}", edge_strong=f"#80{cyan}",
            card_edge=f"#8c{cyan}", card_veil=f"#0c{cyan}", corner_color=f"#{cyan}", card=self.jv_fill,
            plate_pick="#123049", glass_hi=f"#24{cyan}", frame_edge=f"#40{cyan}", tracking=1.6,
        )

    def for_desk(self, colors=None):
        """El tema con que arranca el escritorio: con el fondo HUD, el acento fijo `hud_accent` (no se sacan colores
        del fondo de pantalla, que no se ve) y el estilo JARVIS; con "wallpaper", los colores del fondo de pantalla, si
        hay."""
        if self.desk_style == "hud":
            return self.with_accent(self.hud_accent).jarvis()
        return self.with_palette(colors)

    def insets(self):
        """(izquierda, arriba, derecha, abajo) que ocupa el marco alrededor del hueco, en píxeles lógicos."""
        return self.bar_width, self.frame_width, self.frame_width, self.frame_width


THEME = Theme()
