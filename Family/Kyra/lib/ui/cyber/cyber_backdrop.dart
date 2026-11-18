import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme.dart';
import 'cyber_grid.dart';

/// Lo que se oscurece, de media, la imagen de fondo con el estilo Cyber: bastante más que el oscurecido de siempre (`kBackdropDim`), para que
/// lo de encima se lea bien. Cada cuadro varía alrededor de esto ([CyberTiles.minDim] … [CyberTiles.maxDim]).
const kCyberDim = 0.66;

/// El **fondo de cuadros** del estilo Cyber de KyraAdmin (va encima de la imagen de fondo o de la portada que suena, en lugar de las líneas de
/// barrido de siempre). La pantalla se divide en la retícula de `CyberGrid` y **cada cuadro tiene su propia exposición** (más o menos
/// oscuro); unos pocos muestran la imagen en **blanco y negro con contraste** y otros llevan una textura (líneas de barrido, curvas de nivel,
/// puntos o rayado). Encima, la retícula fina con crucecitas en los cruces y algún rótulo técnico muy tenue.
///
/// Todo sale de [seed] (la imagen que hay): el mismo fondo da siempre el mismo dibujo y otro fondo, otro. Es **pintura quieta**: no se mueve
/// ni parpadea (solo se funde al cambiar de imagen, lo hace quien lo pone) y no recibe toques.
class CyberTiles extends StatelessWidget {
  const CyberTiles({super.key, this.image, this.seed = 0});

  /// La imagen que se ve debajo (para los cuadros en blanco y negro). Sin imagen, los cuadros solo varían un poco de gris.
  final ImageProvider? image;

  final int seed;

  /// Lo más claro y lo más oscuro que queda un cuadro sobre la imagen.
  static const minDim = 0.52;
  static const maxDim = 0.80;

  /// Qué parte de los cuadros se ve en blanco y negro.
  static const featuredShare = 0.14;

  /// Un número «al azar» entre 0 y 1, siempre el mismo para la misma semilla, cuadro y uso.
  static double noise(int seed, int col, int row, int salt) {
    var x = (seed * 374761393 + (col + 7) * 668265263 + (row + 101) * 2246822519 + salt * 3266489917) & 0x7fffffff;
    x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff;
    x = (x ^ (x >> 16)) & 0x7fffffff;
    return (x & 0xffff) / 0xffff;
  }

  /// Lo que se oscurece el cuadro ([col], [row]) sobre una imagen.
  static double dimOf(int seed, int col, int row) => minDim + (maxDim - minDim) * noise(seed, col, row, 1);

  /// Si el cuadro se ve en blanco y negro (nunca en los márgenes).
  static bool featured(int seed, int col, int row, int columns) => col >= 0 && col < columns && noise(seed, col, row, 2) < featuredShare;

  /// El filtro de los cuadros en blanco y negro: gris, con contraste y oscuro (para que se lea lo de encima).
  static const _mono = ColorFilter.matrix([
    0.19, 0.64, 0.07, 0, -18, //
    0.19, 0.64, 0.07, 0, -18,
    0.19, 0.64, 0.07, 0, -18,
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final grid = CyberGrid.of(context);
    final size = MediaQuery.sizeOf(context);
    final accent = context.colors.accent;
    final image = this.image;
    final featured = <Rect>[
      if (image != null)
        for (final c in grid.cells(size.height))
          if (CyberTiles.featured(seed, c.col, c.row, grid.columns)) c.rect,
    ];
    return IgnorePointer(
      child: RepaintBoundary(
        child: Stack(
          key: const Key('cyber-tiles'),
          fit: StackFit.expand,
          children: [
            CustomPaint(key: const Key('cyber-shade'), painter: _ShadePainter(grid: grid, seed: seed, overImage: image != null), size: Size.infinite),
            if (featured.isNotEmpty)
              ClipPath(
                key: const Key('cyber-featured'),
                clipper: _RectsClipper(featured),
                child: ColorFiltered(
                  colorFilter: _mono,
                  child: Image(image: image!, width: size.width, height: size.height, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                ),
              ),
            CustomPaint(key: const Key('cyber-grid'), painter: _GridPainter(grid: grid, seed: seed, accent: accent), size: Size.infinite),
          ],
        ),
      ),
    );
  }
}

/// La exposición de cada cuadro: sobre una imagen, un negro distinto en cada uno; sin imagen, un velo blanco muy tenue distinto en cada uno.
class _ShadePainter extends CustomPainter {
  const _ShadePainter({required this.grid, required this.seed, required this.overImage});

  final CyberGrid grid;
  final int seed;
  final bool overImage;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final c in grid.cells(size.height)) {
      if (overImage) {
        // los de blanco y negro llevan su propio oscurecido (en el filtro): debajo, un negro casi entero por si la imagen tarda
        final dim = CyberTiles.featured(seed, c.col, c.row, grid.columns) ? 0.9 : CyberTiles.dimOf(seed, c.col, c.row);
        paint.color = Colors.black.withValues(alpha: dim);
      } else {
        paint.color = Colors.white.withValues(alpha: 0.008 + 0.03 * CyberTiles.noise(seed, c.col, c.row, 1));
      }
      canvas.drawRect(c.rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ShadePainter old) => old.grid != grid || old.seed != seed || old.overImage != overImage;
}

class _RectsClipper extends CustomClipper<Path> {
  const _RectsClipper(this.rects);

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

/// Las texturas de algunos cuadros, la retícula, las crucecitas de los cruces, unas marcas del acento y los rótulos técnicos.
class _GridPainter extends CustomPainter {
  const _GridPainter({required this.grid, required this.seed, required this.accent});

  final CyberGrid grid;
  final int seed;
  final Color accent;

  static const _labels = ['/SCN_01', 'X_36.17', 'NODE_0x2F', 'SYS.GRID', 'Z_46.68', 'LNK//OK'];

  @override
  void paint(Canvas canvas, Size size) {
    final cells = grid.cells(size.height).toList();
    for (final c in cells) {
      final t = CyberTiles.noise(seed, c.col, c.row, 3);
      canvas.save();
      canvas.clipRect(c.rect);
      if (t < 0.10) {
        _scan(canvas, c.rect);
      } else if (t < 0.17) {
        _contour(canvas, c.rect, CyberTiles.noise(seed, c.col, c.row, 4));
      } else if (t < 0.23) {
        _dots(canvas, c.rect);
      } else if (t < 0.27) {
        _hatch(canvas, c.rect);
      }
      canvas.restore();
    }

    // la retícula
    final line = Paint()..strokeWidth = 1..color = Colors.white.withValues(alpha: 0.075);
    for (var col = 0; col <= grid.columns; col++) {
      final x = grid.x(col).roundToDouble() + 0.5;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    final firstRow = -((grid.top / grid.cell).ceil());
    final lastRow = ((size.height - grid.top) / grid.cell).ceil();
    for (var row = firstRow; row <= lastRow; row++) {
      final y = grid.y(row).roundToDouble() + 0.5;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }

    // las crucecitas, en un cruce de cada dos
    final plus = Paint()..strokeWidth = 1..color = Colors.white.withValues(alpha: 0.32);
    const arm = 3.5;
    for (var col = 0; col <= grid.columns; col += 2) {
      for (var row = firstRow; row <= lastRow; row++) {
        if (row.isOdd) continue;
        final o = Offset(grid.x(col).roundToDouble() + 0.5, grid.y(row).roundToDouble() + 0.5);
        canvas.drawLine(o.translate(-arm, 0), o.translate(arm, 0), plus);
        canvas.drawLine(o.translate(0, -arm), o.translate(0, arm), plus);
      }
    }

    // unas marcas del acento (cuadritos en la esquina de algún cuadro)
    final mark = Paint()..color = accent.withValues(alpha: 0.55);
    for (final c in cells) {
      if (c.col < 0 || c.col >= grid.columns || CyberTiles.noise(seed, c.col, c.row, 5) > 0.05) continue;
      canvas.drawRect(Rect.fromLTWH(c.rect.left + 1, c.rect.top + 1, 5, 5), mark);
    }

    // los rótulos técnicos, muy tenues, en la esquina de abajo de algunos cuadros
    var placed = 0;
    for (final c in cells) {
      if (placed >= 3 || c.col < 0 || c.col >= grid.columns || c.rect.height < grid.cell * 0.9) continue;
      if (CyberTiles.noise(seed, c.col, c.row, 6) > 0.06) continue;
      final text = _labels[(CyberTiles.noise(seed, c.col, c.row, 7) * _labels.length).floor() % _labels.length];
      final tp = TextPainter(
        text: TextSpan(text: text, style: TextStyle(fontFamily: monoFont, fontSize: 10, letterSpacing: 1, color: Colors.white.withValues(alpha: 0.24))),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: c.rect.width - 8);
      tp.paint(canvas, Offset(c.rect.left + 5, c.rect.bottom - tp.height - 4));
      placed++;
    }
  }

  /// Líneas de barrido (una raya oscura y un hilo de luz).
  void _scan(Canvas canvas, Rect r) {
    final dark = Paint()..strokeWidth = 1.4..color = Colors.black.withValues(alpha: 0.4);
    final light = Paint()..strokeWidth = 1..color = Colors.white.withValues(alpha: 0.05);
    for (var y = r.top + 1; y < r.bottom; y += 4) {
      canvas.drawLine(Offset(r.left, y), Offset(r.right, y), dark);
      canvas.drawLine(Offset(r.left, y + 2), Offset(r.right, y + 2), light);
    }
  }

  /// Curvas de nivel: ondas horizontales finas, como un mapa topográfico.
  void _contour(Canvas canvas, Rect r, double phase) {
    final p = Paint()..style = PaintingStyle.stroke..strokeWidth = 0.8..color = Colors.white.withValues(alpha: 0.09);
    for (var y = r.top + 4; y < r.bottom; y += 5) {
      final path = Path()..moveTo(r.left, y);
      for (var x = r.left; x <= r.right; x += 4) {
        final k = (x - r.left) / r.width;
        path.lineTo(x, y + math.sin(k * math.pi * 3 + phase * 6 + y * 0.09) * 2.4);
      }
      canvas.drawPath(path, p);
    }
  }

  /// Una rejilla de puntos.
  void _dots(Canvas canvas, Rect r) {
    final p = Paint()..color = Colors.white.withValues(alpha: 0.10);
    for (var y = r.top + 4; y < r.bottom; y += 6) {
      for (var x = r.left + 4; x < r.right; x += 6) {
        canvas.drawRect(Rect.fromLTWH(x, y, 1.2, 1.2), p);
      }
    }
  }

  /// Un rayado en diagonal.
  void _hatch(Canvas canvas, Rect r) {
    final p = Paint()..strokeWidth = 1..color = Colors.white.withValues(alpha: 0.06);
    for (var d = -r.height; d < r.width; d += 7) {
      canvas.drawLine(Offset(r.left + d, r.bottom), Offset(r.left + d + r.height, r.top), p);
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter old) => old.grid != grid || old.seed != seed || old.accent != accent;
}
