import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../theme.dart';
import 'app_icon_lines.dart';
import 'pixel_glyph.dart';

/// Una opción de la navegación: una función de Kyra (una sección o una acción) o una app del teléfono.
class RadialEntry {
  const RadialEntry({
    required this.id,
    required this.icon,
    required this.label,
    this.glyph,
    this.image,
  });

  final String id;
  final IconData icon;
  final String label;

  /// Su icono de puntos (sin él, `icon`).
  final PixelGlyph? glyph;

  /// El icono de una app del teléfono (PNG). Manda sobre los demás.
  final Uint8List? image;
}

/// El icono de una opción: el de la app, el de puntos o el normal.
Widget entryIcon(RadialEntry entry, double size, Color color, {Key? key, Color? base}) {
  if (entry.image != null) {
    return ClipRect(
      key: key,
      child: ScanlineAppIcon(
        bytes: entry.image!,
        size: size,
        lines: !cyberStyle, // CyberKyora: el icono tal cual, con su diseño original
        errorBuilder: (_, _, _) =>
            LcdIcon(Icons.apps_rounded, size: size, color: color),
      ),
    );
  }
  return entry.glyph == null
      ? LcdIcon(entry.icon, key: key, size: size, color: color)
      : PixelIcon(entry.glyph!, key: key, size: size * 0.82, color: color);
}

/// Si los reactores (el anillo de funciones, la esfera de apps, el de opciones) giran solos mientras están abiertos. Las pruebas lo apagan (una animación sin fin no deja «asentarse» a `pumpAndSettle`).
abstract final class ReactorSpin {
  static bool enabled = true;

  /// Lo que tarda el reactor en dar una vuelta entera (lo más lento; las demás piezas dan vueltas enteras en esto, a su ritmo).
  static const period = Duration(seconds: 12);
}
