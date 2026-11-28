import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';

import '../hud/hud_backdrop.dart';
import 'cyber_grid.dart';
import 'cyber_mosaic.dart';

/// Lo que se oscurece, de media, la imagen de fondo con el estilo Cyber (ronda 19): más oscuro que antes pero **visible**. Cada bloque del
/// mosaico varía mucho alrededor (de casi negro a claro, ver [Mosaic]).
const kCyberDim = 0.68;

/// El **fondo de mosaico** del estilo Cyber de KyraAdmin (va encima de la imagen de fondo o de la portada que suena, en lugar de las líneas
/// de barrido de siempre). Ronda 20, como la fotografía de referencia cubierta de rectángulos:
///
/// * Un **mosaico de bloques de tamaños y tonos muy distintos** ([Mosaic]) que cubre la pantalla **de borde a borde**, sin huecos ni solapes
///   y con bordes duros. Unos bloques son casi negros, otros claros, otros muestran la imagen en **blanco y negro con contraste** y otros llevan
///   una **textura** tenue (rayado, matriz de puntos, barrido, cruces, radar); encima, unas capas translúcidas.
/// * **Sin líneas ni bordes**; solo una **trama de puntos** en toda la pantalla (con un punto algo mayor en cada intersección de la retícula) y
///   una viñeta suave.
/// * Lo **ocupado por contenido** (`CellOccupancy`) **no cambia el tono**: el contenido se pinta sobre el propio fondo y se camufla con él.
///
/// Todo sale de [seed] (la imagen que hay): el mismo fondo da siempre el mismo dibujo y otro fondo, otro. Es **pintura quieta**: no se mueve
/// ni parpadea (solo se funde al cambiar de imagen, lo hace quien lo pone) y no recibe toques.
class CyberTiles extends StatelessWidget {
  const CyberTiles({super.key, this.image, this.seed = 0});

  /// La imagen que se ve debajo (para los bloques en blanco y negro). Sin imagen, los bloques solo varían de gris.
  final ImageProvider? image;

  final int seed;

  /// Lo opaca que es una textura (muy tenue).
  static const textureAlpha = 0.055;

  /// Un número «al azar» entre 0 y 1, siempre el mismo para la misma semilla, cuadro y uso.
  static double noise(int seed, int col, int row, int salt) => cyberNoise(seed, col, row, salt);

  /// El filtro de los bloques en blanco y negro: gris, con contraste y oscuro.
  static const _mono = ColorFilter.matrix([
    0.19, 0.64, 0.07, 0, -22, //
    0.19, 0.64, 0.07, 0, -22,
    0.19, 0.64, 0.07, 0, -22,
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final grid = CyberGrid.of(context);
    final size = MediaQuery.sizeOf(context);
    final image = this.image;
    final mosaic = Mosaic.of(seed: seed, grid: grid, size: size);
    final mono = <Rect>[
      if (image != null)
        for (final t in mosaic.tiles)
          if (t.mono) t.rect,
    ];
    return IgnorePointer(
      child: RepaintBoundary(
        child: Stack(
          key: const Key('cyber-tiles'),
          fit: StackFit.expand,
          children: [
            CustomPaint(key: const Key('cyber-shade'), painter: _ShadePainter(mosaic: mosaic, overImage: image != null), size: Size.infinite),
            if (mono.isNotEmpty)
              ClipPath(
                key: const Key('cyber-featured'),
                clipper: _RectsClipper(mono),
                child: ColorFiltered(
                  colorFilter: _mono,
                  child: Image(image: image!, width: size.width, height: size.height, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                ),
              ),
            CustomPaint(key: const Key('cyber-textures'), painter: _TexturePainter(mosaic: mosaic), size: Size.infinite),
            // las capas translúcidas del mosaico
            CustomPaint(key: const Key('cyber-layers'), painter: _LayerPainter(mosaic: mosaic), size: Size.infinite),
            // los puntos de toda la pantalla (cada cuarto de cuadro; el de cada intersección, mayor) y la viñeta
            HudAmbient(pitch: grid.cell / 4, origin: Offset(grid.margin, grid.top)),
          ],
        ),
      ),
    );
  }
}

/// El tono de cada bloque: sobre una imagen, un negro distinto en cada uno; sin imagen, un velo blanco tenue distinto en cada uno (más claro
/// cuanto menos oscuro sería).
class _ShadePainter extends CustomPainter {
  const _ShadePainter({required this.mosaic, required this.overImage});

  final Mosaic mosaic;
  final bool overImage;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final t in mosaic.tiles) {
      if (overImage) {
        // los de blanco y negro llevan su propio oscurecido (en el filtro): debajo, un negro casi entero por si la imagen tarda
        paint.color = Colors.black.withValues(alpha: t.mono ? 0.9 : t.dim);
      } else {
        final lift = (1 - ((t.dim - 0.54) / 0.40)).clamp(0.0, 1.0);
        paint.color = Colors.white.withValues(alpha: 0.004 + 0.07 * lift);
      }
      canvas.drawRect(t.rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ShadePainter old) => old.mosaic != mosaic || old.overImage != overImage;
}

/// Recorta a los bloques en blanco y negro ([rects]).
class _RectsClipper extends CustomClipper<Path> {
  _RectsClipper(this.rects);

  final List<Rect> rects;

  @override
  Path getClip(Size size) {
    final path = Path();
    for (final r in rects) {
      path.addRect(r);
    }
    return path;
  }

  @override
  bool shouldReclip(covariant _RectsClipper old) => old.rects.length != rects.length || !Iterable.generate(rects.length).every((i) => old.rects[i] == rects[i]);
}

/// Las **texturas** sci-fi de algunos bloques: cinco dibujos muy tenues (rayado fino, matriz de puntos, barrido, cruces y arcos de radar),
/// recortados a su bloque. Pintura quieta.
class _TexturePainter extends CustomPainter {
  const _TexturePainter({required this.mosaic});

  final Mosaic mosaic;

  @override
  void paint(Canvas canvas, Size size) {
    for (final t in mosaic.tiles) {
      final kind = t.texture;
      if (kind != null) paintTexture(canvas, t.rect, kind);
    }
  }

  @override
  bool shouldRepaint(covariant _TexturePainter old) => old.mosaic != mosaic;
}

/// Las capas translúcidas del mosaico.
class _LayerPainter extends CustomPainter {
  const _LayerPainter({required this.mosaic});

  final Mosaic mosaic;

  @override
  void paint(Canvas canvas, Size size) {
    for (final l in mosaic.layers) {
      canvas.drawRect(l.rect, Paint()..color = l.color);
    }
  }

  @override
  bool shouldRepaint(covariant _LayerPainter old) => old.mosaic != mosaic;
}

/// Dibuja la textura [kind] (0 a `Mosaic.textureKinds - 1`) dentro de [r].
void paintTexture(Canvas canvas, Rect r, int kind) {
  final color = Colors.white.withValues(alpha: CyberTiles.textureAlpha);
  final line = Paint()..strokeWidth = 1..color = color;
  canvas.save();
  canvas.clipRect(r);
  switch (kind) {
    case 0: // rayado diagonal fino
      for (var x = r.left - r.height; x < r.right; x += 6) {
        canvas.drawLine(Offset(x, r.bottom), Offset(x + r.height, r.top), line);
      }
    case 1: // matriz de puntos densa
      final points = <Offset>[
        for (var y = r.top + 5; y < r.bottom; y += 7)
          for (var x = r.left + 5; x < r.right; x += 7) Offset(x, y),
      ];
      canvas.drawPoints(PointMode.points, points, Paint()..strokeWidth = 1.3..strokeCap = StrokeCap.round..color = color);
    case 2: // líneas de barrido horizontales
      for (var y = r.top + 4; y < r.bottom; y += 5) {
        canvas.drawLine(Offset(r.left, y), Offset(r.right, y), line);
      }
    case 3: // cruces pequeñas
      for (var y = r.top + 12; y < r.bottom; y += 18) {
        for (var x = r.left + 12; x < r.right; x += 18) {
          canvas.drawLine(Offset(x - 2.5, y), Offset(x + 2.5, y), line);
          canvas.drawLine(Offset(x, y - 2.5), Offset(x, y + 2.5), line);
        }
      }
    default: // arcos de radar desde la esquina de abajo a la izquierda
      final arc = Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = color;
      for (var radius = 14.0; radius < r.longestSide * 1.2; radius += 14) {
        canvas.drawArc(Rect.fromCircle(center: r.bottomLeft, radius: radius), -math.pi / 2, math.pi / 2, false, arc);
      }
  }
  canvas.restore();
}
