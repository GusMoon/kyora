import 'package:flutter/material.dart';

import '../../theme.dart';

/// Lo común del **diseño HUD** de Kyora Mobile (ronda 18): el negro profundo con la retícula y las curvas de nivel del fondo, líneas de 1 px,
/// esquinas en corchete, títulos en mayúsculas con las letras muy separadas, datos en mono y cifras grandes y delgadas. Un solo acento, el
/// que sale del fondo de pantalla (o de la portada que suena); sin fondo, lima.
///
/// Los colores se leen del tema (`context.colors`): aquí solo están las opacidades de las líneas y las letras, para que todo el kit pinte igual.
abstract final class Hud {
  /// Las líneas finas (filos, marcas de regla, separadores) sobre el negro.
  static const line = Color(0x1FFFFFFF);

  /// Las líneas que tienen que leerse (el filo de un botón, la barra vacía).
  static const lineStrong = Color(0x3DFFFFFF);

  /// El velo de un marco sobre el fondo (ronda 19): ninguno, el componente se funde con el fondo.
  static const veil = Color(0x00000000);

  /// El velo de lo que flota (un panel sobre otra cosa): casi opaco, del color base del fondo.
  static const solidVeil = Color(0xF0050607);

  /// El largo de los corchetes de las esquinas.
  static const bracket = 10.0;

  /// Lo que dura una animación del kit (dentro del rango de la rúbrica: 120–260 ms).
  static const quick = Duration(milliseconds: 180);

  /// Un título de sección, como los de la referencia («BUTTONS», «TARGETS»): mayúsculas delgadas con las letras muy separadas, en el acento.
  static TextStyle title(BuildContext context, {double size = 17, Color? color}) => TextStyle(
    fontFamily: appFont,
    fontSize: size,
    fontWeight: FontWeight.w300,
    letterSpacing: size * 0.28,
    height: 1.1,
    color: color ?? context.colors.accent,
  );

  /// Un dato o una etiqueta técnica: monoespaciada, nunca por debajo de 15 px.
  static TextStyle mono({double size = 15, Color? color, FontWeight weight = FontWeight.w400, double spacing = 1.2}) =>
      TextStyle(fontFamily: monoFont, fontSize: size, fontWeight: weight, letterSpacing: spacing, height: 1.25, color: color);

  /// Una cifra grande y delgada («11:34», «325», «87 %»), con los números del mismo ancho para que no bailen.
  static TextStyle number({double size = 48, Color? color, FontWeight weight = FontWeight.w300}) => TextStyle(
    fontFamily: appFont,
    fontSize: size,
    fontWeight: weight,
    letterSpacing: -size * 0.02,
    height: 1,
    color: color,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}
