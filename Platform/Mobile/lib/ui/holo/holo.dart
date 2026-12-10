import 'package:flutter/material.dart';

import '../../theme.dart';

/// El **estilo holograma** de Mobile: una pantalla azul marino con líneas de barrido, tarjetas cuadradas de esquinas redondeadas con un filo
/// luminoso, iconos de trazo que brillan y rótulos en mayúsculas anchas (Orbitron). Todo se pinta con **un solo color**, el acento: el azul
/// de siempre ([holoBlue]) o, mientras suena una canción, el de su portada ([holoAccent]).
abstract final class Holo {
  /// El azul del holograma: el acento cuando no suena nada.
  static const blue = holoBlue;

  /// El fondo: casi negro azulado abajo y azul marino arriba.
  static const deep = Color(0xFF02060F);
  static const navy = Color(0xFF0A1B36);

  /// El texto claro (blanco azulado) y el atenuado.
  static const ink = Color(0xFFE6F3FF);
  static const dim = Color(0xFF7F9CBD);

  /// La familia de los rótulos (anchos, en mayúsculas).
  static const labelFont = 'Orbitron';

  /// Un rótulo: Orbitron en mayúsculas con las letras separadas y, si es grande (14 o más), un brillo del mismo color. En los pequeños el
  /// brillo apenas se ve y difuminar el texto cuesta: hay muchos en cada pantalla.
  static TextStyle label({double size = 13, Color? color, double weight = 600, double spacing = 2.0, bool glow = true}) {
    final c = color ?? ink;
    glow = glow && size >= glowFrom;
    return TextStyle(
      fontFamily: labelFont,
      fontSize: size,
      letterSpacing: spacing,
      fontVariations: [FontVariation('wght', weight)],
      color: c,
      height: 1.1,
      shadows: glow ? [Shadow(color: c.withValues(alpha: 0.55), blurRadius: size * 0.7)] : null,
    );
  }

  /// El texto corrido (Space Grotesk).
  static TextStyle text({double size = 15, Color? color, FontWeight weight = FontWeight.w400, double? height}) =>
      TextStyle(fontFamily: appFont, fontSize: size, color: color ?? ink, fontWeight: weight, height: height);

  /// Datos: horas, tamaños, cifras (IBM Plex Mono, cifras del mismo ancho).
  static TextStyle mono({double size = 13, Color? color, FontWeight weight = FontWeight.w400, double spacing = 0.6}) => TextStyle(
    fontFamily: monoFont,
    fontSize: size,
    color: color ?? ink,
    fontWeight: weight,
    letterSpacing: spacing,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  /// El brillo del acento (más claro, para el centro de los trazos).
  static Color glowOf(Color accent) => Color.lerp(accent, Colors.white, 0.5)!;

  /// Desde qué tamaño los rótulos llevan brillo.
  static const glowFrom = 14.0;

  /// Lo que tardan las cosas en encenderse y apagarse.
  static const fast = Duration(milliseconds: 120);
  static const medium = Duration(milliseconds: 180);

  /// Las medidas fijas del contenedor: la barra de arriba y la de las apps de abajo.
  static const topBarHeight = 44.0;
  static const dockHeight = 76.0;
}

/// El acento con el que se pinta la app para un color de portada: el mismo tono, pero **siempre luminoso** (una portada oscura daría un
/// holograma que no se lee). Sin portada (o gris), el azul de siempre.
Color holoAccent(Color? cover) {
  if (cover == null) return holoBlue;
  final hsl = HSLColor.fromColor(cover);
  final lightness = hsl.lightness.clamp(0.58, 0.72);
  final saturation = hsl.saturation.clamp(0.55, 0.95);
  return hsl.withLightness(lightness).withSaturation(saturation).toColor();
}

extension HoloContext on BuildContext {
  /// El acento del holograma en este momento (el del tema).
  Color get holo => colors.accent;
}
