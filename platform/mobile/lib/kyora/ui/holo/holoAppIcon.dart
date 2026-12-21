import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../theme.dart';

/// El icono de una app del teléfono **pasado a holograma**: monocromo en el acento (sus luces y sombras se conservan como tonos del mismo
/// color), con un brillo debajo y, si [reflection], su reflejo apagado debajo, como los iconos de la barra de la referencia.
class HoloAppIcon extends StatelessWidget {
  const HoloAppIcon({super.key, required this.bytes, this.size = 44, this.reflection = false, this.color, this.translucent = false});

  final Uint8List bytes;
  final double size;
  final bool reflection;
  final Color? color;

  /// Translúcido y con un halo de neón más vivo (los de la barra de abajo, como la referencia).
  final bool translucent;

  /// La matriz que pasa un color a su luminancia y la tiñe con [tint]: el canal alfa se conserva y el brillo del píxel decide cuánto del
  /// acento lleva (con un mínimo para que lo oscuro no desaparezca).
  static ColorFilter tintFilter(Color tint, {double alpha = 1}) {
    final r = tint.r, g = tint.g, b = tint.b;
    // luminancia (Rec. 709) → acento, con un suelo del 35 %
    const lr = 0.2126, lg = 0.7152, lb = 0.0722;
    const floor = 0.35, gain = 0.9;
    List<double> row(double c) => [lr * c * gain, lg * c * gain, lb * c * gain, 0, floor * c * 255];
    return ColorFilter.matrix([...row(r), ...row(g), ...row(b), 0, 0, 0, alpha, 0]);
  }

  @override
  Widget build(BuildContext context) {
    final tint = color ?? context.colors.accent;
    final glyph = ColorFiltered(
      colorFilter: tintFilter(Color.lerp(tint, Colors.white, translucent ? 0.35 : 0.25)!, alpha: translucent ? 0.78 : 1),
      child: Image.memory(bytes, width: size, height: size, cacheWidth: (size * 3).round(), gaplessPlayback: true, filterQuality: FilterQuality.medium, errorBuilder: (_, _, _) => SizedBox.square(dimension: size)),
    );
    if (translucent) return RepaintBoundary(child: neon(glyph: glyph, size: size, tint: tint));
    return decorate(glyph: glyph, size: size, tint: tint, reflection: reflection);
  }

  /// El halo de neón de los iconos translúcidos: una luz redonda detrás, del color del holograma (se pinta una vez: va en su propia capa).
  static Widget neon({required Widget glyph, required double size, required Color tint}) => DecoratedBox(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      boxShadow: [
        BoxShadow(color: tint.withValues(alpha: 0.42), blurRadius: size * 0.42, spreadRadius: -size * 0.16),
        BoxShadow(color: tint.withValues(alpha: 0.18), blurRadius: size * 0.8, spreadRadius: -size * 0.1),
      ],
    ),
    child: glyph,
  );

  /// El brillo de debajo y, si se pide, el reflejo apagado del icono boca abajo (lo comparten los iconos originales y los del paquete).
  static Widget decorate({required Widget glyph, required double size, required Color tint, bool reflection = false}) {
    final lit = DecoratedBox(
      decoration: BoxDecoration(boxShadow: [BoxShadow(color: tint.withValues(alpha: 0.35), blurRadius: size * 0.35, spreadRadius: -size * 0.12)]),
      child: glyph,
    );
    if (!reflection) return lit;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        lit,
        // el reflejo: el mismo icono boca abajo, apagado y cortado a un tercio
        SizedBox(
          height: size * 0.32,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.topCenter,
              maxHeight: size,
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (rect) => LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white.withValues(alpha: 0.28), Colors.white.withValues(alpha: 0)],
                  stops: const [0, 0.32],
                ).createShader(rect),
                child: Transform.flip(flipY: true, child: glyph),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
