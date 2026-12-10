import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'ui/widgets/app_backdrop.dart';
import 'ui/widgets/cut_border.dart';

/// El azul del holograma: el acento de la app cuando no suena nada.
const holoBlue = Color(0xFF4FB4FF);

/// El color de acento con el que se viste la app y el texto que va encima: el azul del holograma o, mientras suena una canción, el de su portada.
@immutable
class AppPalette {
  const AppPalette({required this.accent, this.extras = const []});

  /// El acento: el color de lo elegido, de los botones principales y de las tarjetas destacadas.
  final Color accent;

  /// Otros colores del fondo (los que no son el predominante): el primero es el de las tareas, el segundo el de los recordatorios y el tercero
  /// el de los hábitos. Los que falten quedan con los de siempre.
  final List<Color> extras;

  /// El texto que va sobre el acento: casi negro, o blanco si el acento es muy oscuro.
  Color get onAccent => accent.computeLuminance() > 0.18 ? const Color(0xFF0A0B0D) : const Color(0xFFFFFFFF);

  /// El de siempre: el azul del holograma.
  static const standard = AppPalette(accent: holoBlue);
}

/// Los colores de la app: el azul marino del holograma, tarjetas translúcidas, texto blanco azulado y **un acento** (el azul o el de la portada
/// que suena) para los filos, lo activo y lo destacado. Se leen con `context.colors`.
@immutable
class KyoraColors extends ThemeExtension<KyoraColors> {
  const KyoraColors({
    required this.background,
    required this.surface,
    required this.plate,
    required this.field,
    required this.pick,
    required this.edge,
    required this.ink,
    required this.dim,
    required this.accent,
    required this.onAccent,
    required this.warn,
    required this.ok,
    required this.reminders,
    required this.tasks,
    required this.habits,
  });

  /// El fondo de las pantallas.
  final Color background;

  /// Las tarjetas, otra más clara para lo que va dentro de ellas (`plate`), los campos de escribir (`field`) y lo elegido (`pick`).
  final Color surface;
  final Color plate;
  final Color field;
  final Color pick;

  /// El filo fino de las tarjetas y los separadores (blanco muy tenue).
  final Color edge;

  /// El texto normal y el secundario.
  final Color ink;
  final Color dim;

  /// Lo activo o elegido y el texto que va encima.
  final Color accent;
  final Color onAccent;

  /// Avisos (lo vencido, los errores) y lo cumplido.
  final Color warn;
  final Color ok;

  /// Los colores de los recordatorios, las tareas y los hábitos (en sus iconos y cifras).
  final Color reminders;
  final Color tasks;
  final Color habits;

  /// Mis burbujas del chat: claras, con texto oscuro.
  Color get mine => ink;

  /// El texto sobre `mine`.
  Color get onMine => background;

  /// Los colores con un acento.
  factory KyoraColors.of(AppPalette palette) => KyoraColors(
        // el holograma: azul marino translúcido, filos del acento y texto blanco azulado
        background: const Color(0xFF040A16),
        surface: const Color(0xFF0A1830),
        plate: const Color(0xFF10223F),
        field: const Color(0xFF071226),
        pick: const Color(0xFF173158),
        edge: palette.accent.withValues(alpha: 0.28),
        ink: const Color(0xFFE6F3FF),
        dim: const Color(0xFF8FAACA),
        accent: palette.accent,
        onAccent: palette.onAccent,
        warn: const Color(0xFFFF6B6B),
        ok: const Color(0xFF7CE38B),
        tasks: palette.extras.isNotEmpty ? palette.extras[0] : const Color(0xFF5BC8FF),
        reminders: palette.extras.length > 1 ? palette.extras[1] : const Color(0xFFFFD166),
        habits: palette.extras.length > 2 ? palette.extras[2] : const Color(0xFF7CE38B),
      );

  /// Los de siempre (el naranja de acento).
  factory KyoraColors.classic() => KyoraColors.of(AppPalette.standard);

  @override
  KyoraColors copyWith({
    Color? background,
    Color? surface,
    Color? plate,
    Color? field,
    Color? pick,
    Color? edge,
    Color? ink,
    Color? dim,
    Color? accent,
    Color? onAccent,
    Color? warn,
    Color? ok,
    Color? reminders,
    Color? tasks,
    Color? habits,
  }) =>
      KyoraColors(
        background: background ?? this.background,
        surface: surface ?? this.surface,
        plate: plate ?? this.plate,
        field: field ?? this.field,
        pick: pick ?? this.pick,
        edge: edge ?? this.edge,
        ink: ink ?? this.ink,
        dim: dim ?? this.dim,
        accent: accent ?? this.accent,
        onAccent: onAccent ?? this.onAccent,
        warn: warn ?? this.warn,
        ok: ok ?? this.ok,
        reminders: reminders ?? this.reminders,
        tasks: tasks ?? this.tasks,
        habits: habits ?? this.habits,
      );

  @override
  KyoraColors lerp(ThemeExtension<KyoraColors>? other, double t) {
    if (other is! KyoraColors) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return KyoraColors(
      background: mix(background, other.background),
      surface: mix(surface, other.surface),
      plate: mix(plate, other.plate),
      field: mix(field, other.field),
      pick: mix(pick, other.pick),
      edge: mix(edge, other.edge),
      ink: mix(ink, other.ink),
      dim: mix(dim, other.dim),
      accent: mix(accent, other.accent),
      onAccent: mix(onAccent, other.onAccent),
      warn: mix(warn, other.warn),
      ok: mix(ok, other.ok),
      reminders: mix(reminders, other.reminders),
      tasks: mix(tasks, other.tasks),
      habits: mix(habits, other.habits),
    );
  }
}

/// El contraste entre dos colores (1 = ninguno, 21 = blanco sobre negro): 4,5 es lo mínimo para leer un texto.
double contrastRatio(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

extension KyoraColorsContext on BuildContext {
  /// Los colores de la app en este momento.
  KyoraColors get colors => Theme.of(this).extension<KyoraColors>() ?? KyoraColors.classic();
}

/// La letra de toda la app: una grotesca moderna (títulos, cifras y texto) y, para lo técnico (etiquetas, códigos, datos), una monoespaciada.
const appFont = 'Space Grotesk';
const monoFont = 'IBM Plex Mono';

/// La letra de los títulos y cifras grandes con el estilo Cyber: condensada (estrecha).
const displayFont = 'Bebas Neue';

/// El **estilo Cyber** de Kyora Mobile: fondo de cuadros (`CyberTiles`), títulos condensados (Bebas Neue) con texto monoespaciado (IBM Plex
/// Mono) y transiciones de bloques que corren con desenfoque. Lo enciende `main()`; apagado (solo en pruebas) queda el estilo anterior.
bool get cyberStyle => _cyberStyle;
bool _cyberStyle = false;

/// Enciende o apaga el estilo Cyber. Se llama una vez al arrancar (y en las pruebas).
void useCyberStyle(bool on) {
  _cyberStyle = on;
  _accentThemes.clear();
}

/// La misma dentro de las pantallas.
const screenFont = appFont;

/// Una etiqueta técnica: monoespaciada, en mayúsculas (se escriben así) y con las letras algo separadas.
TextStyle hudLabel({double size = 15, Color? color}) =>
    TextStyle(fontFamily: monoFont, fontSize: size, fontWeight: FontWeight.w500, letterSpacing: cyberStyle ? 1.4 : 1.1, color: color);

/// Un título o una cifra grande: la grotesca, en seminegrita y con las letras algo juntas. Con el estilo Cyber, la condensada (Bebas Neue,
/// un poco más grande porque es estrecha), como sus títulos.
TextStyle display({double size = 32, Color? color, FontWeight weight = FontWeight.w600}) => cyberStyle
    // ronda 18 (HUD): cifras y títulos grandes delgados, de números del mismo ancho (como «11:34» de la referencia)
    ? TextStyle(fontFamily: appFont, fontSize: size * cyberDisplayScale, fontWeight: FontWeight.w300, letterSpacing: size * 0.01, height: 1.0, color: color, fontFeatures: const [FontFeature.tabularFigures()])
    : TextStyle(fontFamily: appFont, fontSize: size, fontWeight: weight, letterSpacing: -size * 0.03, height: 1.05, color: color);

/// Cuánto más grande va la condensada que la grotesca a la que sustituye (para que ocupe un alto parecido).
const cyberDisplayScale = 1.0;

/// Títulos de un grupo y botones: seminegrita. Con el estilo Cyber, monoespaciada con las letras separadas.
TextStyle lcdLabel({double size = 15, Color? color}) => cyberStyle
    ? TextStyle(fontFamily: monoFont, fontSize: size, fontWeight: FontWeight.w500, letterSpacing: 0.8, color: color)
    : TextStyle(fontFamily: appFont, fontSize: size, fontWeight: FontWeight.w600, letterSpacing: 0.3, color: color);

/// Un mensaje de estado («cargando…», «sin conexión»): atenuado (nunca por debajo de 15 px).
TextStyle lcdStatus({double size = 15, Color? color}) => TextStyle(fontFamily: cyberStyle ? monoFont : appFont, fontSize: size, color: color);

/// La letra del texto corrido: la grotesca o, con el estilo Cyber, la monoespaciada.
String get bodyFont => cyberStyle ? monoFont : appFont;

/// El tema para esos colores: oscuro, con tarjetas de esquinas cortadas y el acento de la paleta.
ThemeData buildTheme([KyoraColors? colors]) {
  final c = colors ?? KyoraColors.classic();
  final scheme = ColorScheme.fromSeed(seedColor: c.accent, brightness: Brightness.dark, surface: c.background).copyWith(
    primary: c.accent,
    onPrimary: c.onAccent,
    secondary: c.accent,
    onSecondary: c.onAccent,
    error: c.warn,
    onError: c.background,
    surface: c.background,
    onSurface: c.ink,
    onSurfaceVariant: c.dim,
    outline: c.edge,
    outlineVariant: c.edge,
    surfaceTint: Colors.transparent,
    surfaceContainerHighest: c.pick,
    surfaceContainerHigh: c.plate,
    surfaceContainer: c.surface,
    surfaceContainerLow: c.surface,
    surfaceContainerLowest: c.field,
    inverseSurface: c.ink,
    onInverseSurface: c.background,
    shadow: Colors.transparent,
  );
  final base = TextStyle(fontFamily: bodyFont, color: c.ink, fontSize: cyberStyle ? 15 : 16);
  final line = BorderSide(color: c.edge, width: 1);
  const round = CutBorder(cut: 12);
  const pill = CutBorder(cut: 10);
  return ThemeData(
    useMaterial3: true,
    fontFamily: bodyFont,
    brightness: Brightness.dark,
    colorScheme: scheme,
    extensions: [c],
    scaffoldBackgroundColor: Colors.transparent, // el fondo lo pinta `AppBackdrop`
    canvasColor: c.background,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    splashColor: Colors.transparent,
    hoverColor: Colors.transparent,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: c.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: display(size: 20, color: c.ink),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: LayerPageTransitions(),
        TargetPlatform.iOS: LayerPageTransitions(),
        TargetPlatform.windows: LayerPageTransitions(),
        TargetPlatform.macOS: LayerPageTransitions(),
        TargetPlatform.linux: LayerPageTransitions(),
      },
    ),
    textTheme: TextTheme(
      bodyLarge: base,
      bodyMedium: base,
      bodySmall: base.copyWith(color: c.dim, fontSize: 15),
      titleMedium: display(size: 18, color: c.ink),
      labelLarge: base.copyWith(fontWeight: FontWeight.w600),
    ),
    iconTheme: IconThemeData(color: c.ink),
    dividerTheme: DividerThemeData(color: c.edge, thickness: 1, space: 1),
    inputDecorationTheme: cyberStyle
        // ronda 18 (HUD): un campo es una franja oscura con un **subrayado** fino que se enciende del acento al escribir; la etiqueta, en mono
        ? InputDecorationTheme(
            filled: true,
            fillColor: Colors.black.withValues(alpha: 0.55),
            hintStyle: TextStyle(fontFamily: bodyFont, color: c.dim, fontSize: 15),
            labelStyle: TextStyle(fontFamily: monoFont, color: c.dim, fontSize: 15, letterSpacing: 1.4),
            floatingLabelStyle: TextStyle(fontFamily: monoFont, color: c.accent, fontSize: 15, letterSpacing: 1.4),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            border: UnderlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.28))),
            enabledBorder: UnderlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.28))),
            focusedBorder: UnderlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: c.accent, width: 2)),
            errorBorder: UnderlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: c.warn)),
            focusedErrorBorder: UnderlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: c.warn, width: 2)),
          )
        : InputDecorationTheme(
            // de cristal: un velo del acento sobre lo que haya detrás (el fondo se ve), no un bloque negro
            filled: true,
            fillColor: c.accent.withValues(alpha: 0.07),
            hintStyle: TextStyle(fontFamily: bodyFont, color: c.dim, fontSize: 16),
            contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            border: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: c.accent.withValues(alpha: 0.3))),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: c.accent.withValues(alpha: 0.3))),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: c.accent, width: 1.5)),
          ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.accent,
        foregroundColor: c.onAccent,
        disabledBackgroundColor: c.plate,
        disabledForegroundColor: c.dim,
        minimumSize: const Size.fromHeight(52),
        elevation: 0,
        shape: pill,
        textStyle: lcdLabel(size: 16),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: c.accent, shape: pill, textStyle: lcdLabel(size: 16))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(foregroundColor: c.ink, shape: pill, side: line, textStyle: lcdLabel(size: 16))),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: c.ink)),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.pick,
      contentTextStyle: base,
      actionTextColor: c.accent,
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: round,
    ),
    dialogTheme: DialogThemeData(backgroundColor: c.surface, elevation: 0, shape: CutBorder(cut: 18, all: true, side: line)),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      modalBackgroundColor: c.surface,
      elevation: 0,
      modalElevation: 0,
      shape: CutBorder(cut: 22, side: line),
      dragHandleColor: c.dim,
    ),
    popupMenuTheme: PopupMenuThemeData(color: c.plate, elevation: 0, shape: round),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent, linearTrackColor: c.plate, circularTrackColor: Colors.transparent),
    checkboxTheme: CheckboxThemeData(
      shape: const RoundedRectangleBorder(),
      side: BorderSide(color: c.dim, width: 1.5),
      fillColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? c.accent : Colors.transparent),
      checkColor: WidgetStatePropertyAll(c.onAccent),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? c.onAccent : c.dim),
      trackColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? c.accent : c.pick),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    sliderTheme: SliderThemeData(activeTrackColor: c.accent, inactiveTrackColor: c.pick, thumbColor: c.accent, overlayColor: Colors.transparent),
  );
}

/// Cómo se comportan los desplazamientos: sin el estiramiento en los extremos.
class MobileScrollBehavior extends MaterialScrollBehavior {
  const MobileScrollBehavior();

  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) => child;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => const ClampingScrollPhysics();
}

final _accentThemes = <int, ThemeData>{};

/// El tema de la app para un color de acento (`null` = el azul de siempre). Se guarda lo ya calculado.
ThemeData buildAccentTheme(Color? accent, [List<Color> extras = const []]) {
  final palette = accent == null ? AppPalette.standard : AppPalette(accent: accent, extras: extras);
  final key = Object.hash(palette.accent.toARGB32(), Object.hashAll([for (final e in palette.extras) e.toARGB32()]));
  return _accentThemes[key] ??= buildTheme(KyoraColors.of(palette));
}
