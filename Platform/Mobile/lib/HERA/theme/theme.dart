/// El estilo de HERA: claro, crema y vino, tarjetas redondeadas y letra legible (como los bocetos de la iniciativa).
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Los colores de HERA.
abstract final class Hc {
  static const bgTop = Color(0xFFFEF9F0);
  static const bgBottom = Color(0xFFF2E8E3);

  /// El fondo de las tarjetas blancas.
  static const surface = Color(0xFFFFFDF9);

  /// Las tarjetas y fichas de arena.
  static const sand = Color(0xFFF2E4C6);
  static const sandLine = Color(0xFFE0CFA8);
  static const line = Color(0xFFEBE0CD);

  static const wine = Color(0xFF560B18);
  static const ink = Color(0xFF221714);
  static const muted = Color(0xFF6F625B);
  static const pink = Color(0xFFFDEBEA);
  static const dark = Color(0xFF1B1A04);
  static const onWine = Color(0xFFFFF8EE);
  static const ok = Color(0xFF2E6B3F);
  static const danger = Color(0xFFA3121F);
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
TextStyle hTitle(double size, {Color color = Hc.ink, double weight = 700, double? height}) => _variable('Outfit', size, weight, color, height: height);

/// El texto corriente (Hanken Grotesk).
TextStyle hBody(double size, {Color color = Hc.ink, double weight = 450, double? height}) => _variable('Hanken Grotesk', size, weight, color, height: height);

/// Las horas, los pesos y las rutas (IBM Plex Mono).
TextStyle hMono(double size, {Color color = Hc.muted, FontWeight weight = FontWeight.w400}) =>
    TextStyle(fontFamily: 'IBM Plex Mono', fontSize: size, color: color, fontWeight: weight);

/// Las barras de Android: transparentes y con los iconos oscuros (el fondo es crema).
const heraOverlay = SystemUiOverlayStyle(
  statusBarColor: Color(0x00000000),
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarColor: Hc.bgBottom,
  systemNavigationBarIconBrightness: Brightness.dark,
);

ThemeData heraTheme() {
  const scheme = ColorScheme.light(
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
    colorScheme: scheme,
    scaffoldBackgroundColor: Hc.bgTop,
    fontFamily: 'Hanken Grotesk',
    splashFactory: InkRipple.splashFactory,
    textSelectionTheme: const TextSelectionThemeData(cursorColor: Hc.wine, selectionColor: Color(0x33560B18), selectionHandleColor: Hc.wine),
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
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: Hc.wine),
  );
}
