/// El estilo de HERA: tarjetas redondeadas y letra legible, en **claro** (crema y vino) y en **oscuro** (café-vino y carmesí), como los
/// bocetos de la iniciativa.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Los colores de un modo.
class HeraPalette {
  const HeraPalette({
    required this.brightness,
    required this.bgTop,
    required this.bgBottom,
    required this.surface,
    required this.sand,
    required this.sandLine,
    required this.line,
    required this.wine,
    required this.ink,
    required this.muted,
    required this.pink,
    required this.dark,
    required this.onWine,
    required this.ok,
    required this.danger,
    required this.shadow,
    required this.glass,
    required this.glassEdge,
  });

  final Brightness brightness;
  final Color bgTop, bgBottom;

  /// El fondo de las tarjetas.
  final Color surface;

  /// Las tarjetas y fichas de arena.
  final Color sand, sandLine, line;

  /// El color de acento.
  final Color wine;
  final Color ink, muted;

  /// El acento muy suave (fondos de iconos, fila elegida).
  final Color pink;

  /// El color que más contrasta con el fondo (el icono del control).
  final Color dark;
  final Color onWine, ok, danger;
  final Color shadow;

  /// La hoja de cristal de las acciones.
  final Color glass, glassEdge;

  static const light = HeraPalette(
    brightness: Brightness.light,
    bgTop: Color(0xFFFEF9F0),
    bgBottom: Color(0xFFF2E8E3),
    surface: Color(0xFFFFFDF9),
    sand: Color(0xFFF2E4C6),
    sandLine: Color(0xFFE0CFA8),
    line: Color(0xFFEBE0CD),
    wine: Color(0xFF560B18),
    ink: Color(0xFF221714),
    muted: Color(0xFF6F625B),
    pink: Color(0xFFFDEBEA),
    dark: Color(0xFF1B1A04),
    onWine: Color(0xFFFFF8EE),
    ok: Color(0xFF2E6B3F),
    danger: Color(0xFFA3121F),
    shadow: Color(0x12560B18),
    glass: Color(0xEBF7F0E4),
    glassEdge: Color(0xFFFFFFFF),
  );

  static const night = HeraPalette(
    brightness: Brightness.dark,
    bgTop: Color(0xFF140B09),
    bgBottom: Color(0xFF351014),
    surface: Color(0xFF1F1410),
    sand: Color(0xFF2B1E16),
    sandLine: Color(0xFF493426),
    line: Color(0xFF382722),
    wine: Color(0xFFD42E49),
    ink: Color(0xFFF8EFE3),
    muted: Color(0xFFBBAB9F),
    pink: Color(0xFF46181E),
    dark: Color(0xFFF2E4C6),
    onWine: Color(0xFFFFF5EA),
    ok: Color(0xFF74C98F),
    danger: Color(0xFFFF7A7A),
    shadow: Color(0x40000000),
    glass: Color(0xF2271914),
    glassEdge: Color(0xFF4A342C),
  );
}

/// Los colores de HERA en el modo que esté puesto. Al cambiar de modo hay que redibujar (lo hace `HeraApp`).
abstract final class Hc {
  static HeraPalette palette = HeraPalette.light;

  static bool get isDark => palette.brightness == Brightness.dark;

  static Color get bgTop => palette.bgTop;
  static Color get bgBottom => palette.bgBottom;
  static Color get surface => palette.surface;
  static Color get sand => palette.sand;
  static Color get sandLine => palette.sandLine;
  static Color get line => palette.line;
  static Color get wine => palette.wine;
  static Color get ink => palette.ink;
  static Color get muted => palette.muted;
  static Color get pink => palette.pink;
  static Color get dark => palette.dark;
  static Color get onWine => palette.onWine;
  static Color get ok => palette.ok;
  static Color get danger => palette.danger;
}

TextStyle _variable(String family, double size, double weight, Color color, {double? height, double? spacing}) => TextStyle(
  fontFamily: family,
  fontSize: size,
  fontWeight: FontWeight.values[(weight ~/ 100 - 1).clamp(0, 8)],
  fontVariations: [FontVariation('wght', weight)],
  color: color,
  height: height,
  letterSpacing: spacing,
);

/// Los títulos (Outfit).
TextStyle hTitle(double size, {Color? color, double weight = 700, double? height}) => _variable('Outfit', size, weight, color ?? Hc.ink, height: height);

/// El texto corriente (Hanken Grotesk).
TextStyle hBody(double size, {Color? color, double weight = 450, double? height}) => _variable('Hanken Grotesk', size, weight, color ?? Hc.ink, height: height);

/// Las horas, los pesos y las rutas (IBM Plex Mono).
TextStyle hMono(double size, {Color? color, FontWeight weight = FontWeight.w400}) =>
    TextStyle(fontFamily: 'IBM Plex Mono', fontSize: size, color: color ?? Hc.muted, fontWeight: weight);

/// Las barras de Android: transparentes, con los iconos que se ven sobre el fondo del modo.
SystemUiOverlayStyle get heraOverlay {
  final icons = Hc.isDark ? Brightness.light : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: const Color(0x00000000),
    statusBarIconBrightness: icons,
    statusBarBrightness: Hc.palette.brightness,
    systemNavigationBarColor: Hc.bgBottom,
    systemNavigationBarIconBrightness: icons,
  );
}

ThemeData heraTheme() {
  final scheme = (Hc.isDark ? const ColorScheme.dark() : const ColorScheme.light()).copyWith(
    primary: Hc.wine,
    onPrimary: Hc.onWine,
    secondary: Hc.wine,
    onSecondary: Hc.onWine,
    surface: Hc.surface,
    onSurface: Hc.ink,
    error: Hc.danger,
  );
  OutlineInputBorder border(Color color) => OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: color));
  return ThemeData(
    useMaterial3: true,
    brightness: Hc.palette.brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: Hc.bgTop,
    fontFamily: 'Hanken Grotesk',
    splashFactory: InkRipple.splashFactory,
    textSelectionTheme: TextSelectionThemeData(cursorColor: Hc.wine, selectionColor: Hc.wine.withValues(alpha: .25), selectionHandleColor: Hc.wine),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Hc.surface,
      hintStyle: hBody(14, color: Hc.muted),
      labelStyle: hBody(14, color: Hc.muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: border(Hc.sandLine),
      enabledBorder: border(Hc.sandLine),
      focusedBorder: border(Hc.wine),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Hc.wine,
      contentTextStyle: hBody(14, color: Hc.onWine),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Hc.surface,
      titleTextStyle: hTitle(18),
      contentTextStyle: hBody(14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? Hc.wine : Hc.sandLine),
      trackOutlineColor: const WidgetStatePropertyAll(Color(0x00000000)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: Hc.wine),
  );
}
