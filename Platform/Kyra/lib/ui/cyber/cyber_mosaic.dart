import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/painting.dart';

import 'cyber_grid.dart';

/// Un número «al azar» entre 0 y 1, siempre el mismo para la misma semilla y las mismas claves.
double cyberNoise(int seed, int a, int b, int salt) {
  var x = (seed * 374761393 + (a + 7) * 668265263 + (b + 101) * 2246822519 + salt * 3266489917) & 0x7fffffff;
  x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff;
  x = (x ^ (x >> 16)) & 0x7fffffff;
  return (x & 0xffff) / 0xffff;
}

/// Un bloque del **mosaico** del fondo (ronda 20): su [rect], lo que oscurece la imagen de debajo ([dim], 0 a 1), si se ve en blanco y negro
/// con contraste ([mono]) y su textura tenue ([texture], 0 a [Mosaic.textureKinds] - 1, o `null`).
@immutable
class MosaicTile {
  const MosaicTile({required this.rect, required this.dim, this.mono = false, this.texture});

  final Rect rect;
  final double dim;
  final bool mono;
  final int? texture;
}

/// Una capa translúcida del mosaico (un rectángulo más claro o más oscuro encima de los bloques, como en la referencia).
@immutable
class MosaicLayer {
  const MosaicLayer({required this.rect, required this.color});

  final Rect rect;
  final Color color;
}

/// El **mosaico** del fondo del estilo Cyber: bloques de **tamaños y tonos muy distintos** que cubren la pantalla **de borde a borde**, sin
/// huecos ni solapes, con bordes duros. Todo sale de `seed`: el mismo fondo da siempre el mismo mosaico.
@immutable
class Mosaic {
  const Mosaic({required this.tiles, required this.layers});

  final List<MosaicTile> tiles;
  final List<MosaicLayer> layers;

  /// Cuántas texturas hay.
  static const textureKinds = 5;

  /// Los tamaños de bloque (columnas × filas de la retícula) y su peso; lo que falte para 1 es un bloque de 1 × 1.
  static const _spans = [(1, 1, 0.46), (2, 1, 0.16), (1, 2, 0.12), (2, 2, 0.08), (3, 1, 0.06), (1, 3, 0.04)];

  /// Qué parte de los bloques es casi negra, cuál es clara, cuál se ve en blanco y negro con la imagen, cuál lleva textura y cuál se parte.
  static const voidShare = 0.12;
  static const lightShare = 0.15;
  static const monoShare = 0.10;
  static const texturedShare = 0.18;
  static const splitShare = 0.2;

  /// Las líneas de la retícula **de borde a borde**: las columnas de los lados llegan hasta el borde de la pantalla, la primera fila sube hasta
  /// `y = 0` y lo que sobra de abajo se une a la última fila (o forma una fila propia si pasa de medio cuadro).
  static ({List<double> xs, List<double> ys}) edges(CyberGrid grid, Size size) {
    final xs = <double>[0, for (var c = 1; c < grid.columns; c++) grid.x(c), size.width];
    final rows = grid.wholeRows(size.height);
    final ys = <double>[0];
    for (var r = 1; r < rows; r++) {
      ys.add(grid.y(r));
    }
    if (rows >= 1 && size.height - grid.y(rows) >= grid.cell / 2) ys.add(grid.y(rows));
    ys.add(size.height);
    return (xs: xs, ys: ys);
  }

  static MosaicTile _tile(int seed, Rect rect, int a, int b, int salt) {
    final n = cyberNoise(seed, a, b, 30 + salt);
    final v = cyberNoise(seed, a, b, 31 + salt);
    final double dim;
    var isVoid = false;
    if (n < voidShare) {
      dim = 0.88 + 0.06 * v;
      isVoid = true;
    } else if (n < voidShare + lightShare) {
      dim = 0.54 + 0.08 * v;
    } else {
      dim = 0.60 + 0.16 * v;
    }
    final mono = !isVoid && cyberNoise(seed, a, b, 40 + salt) < monoShare;
    final textured = !mono && cyberNoise(seed, a, b, 41 + salt) < texturedShare;
    final kind = textured ? (cyberNoise(seed, a, b, 42 + salt) * textureKinds).floor().clamp(0, textureKinds - 1) : null;
    return MosaicTile(rect: rect, dim: dim, mono: mono, texture: kind);
  }

  /// El mosaico de una pantalla de [size] sobre la retícula [grid].
  factory Mosaic.of({required int seed, required CyberGrid grid, required Size size}) {
    final e = edges(grid, size);
    final cols = e.xs.length - 1, rows = e.ys.length - 1;
    final taken = List.generate(rows, (_) => List.filled(cols, false));
    final tiles = <MosaicTile>[];
    bool free(int c, int r, int w, int h) {
      if (c + w > cols || r + h > rows) return false;
      for (var j = r; j < r + h; j++) {
        for (var i = c; i < c + w; i++) {
          if (taken[j][i]) return false;
        }
      }
      return true;
    }

    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        if (taken[r][c]) continue;
        // el tamaño: se elige al azar y se encoge hasta que quepa en lo que queda libre
        final pick = cyberNoise(seed, c, r, 10);
        var acc = 0.0, w = 1, h = 1;
        for (final s in _spans) {
          acc += s.$3;
          if (pick < acc) {
            w = s.$1;
            h = s.$2;
            break;
          }
        }
        while (!free(c, r, w, h)) {
          if (w >= h && w > 1) {
            w--;
          } else if (h > 1) {
            h--;
          } else {
            w = 1;
            h = 1;
            break;
          }
        }
        for (var j = r; j < r + h; j++) {
          for (var i = c; i < c + w; i++) {
            taken[j][i] = true;
          }
        }
        final rect = Rect.fromLTRB(e.xs[c], e.ys[r], e.xs[c + w], e.ys[r + h]);
        if (cyberNoise(seed, c, r, 11) < splitShare && rect.height > 48) {
          // partido en dos franjas de alturas distintas, cada una con su tono
          final cut = rect.top + rect.height * (0.3 + 0.4 * cyberNoise(seed, c, r, 12));
          tiles.add(_tile(seed, Rect.fromLTRB(rect.left, rect.top, rect.right, cut), c, r, 0));
          tiles.add(_tile(seed, Rect.fromLTRB(rect.left, cut, rect.right, rect.bottom), c, r, 10));
        } else {
          tiles.add(_tile(seed, rect, c, r, 0));
        }
      }
    }

    // las capas translúcidas: de 3 a 5 rectángulos de 1 a 3 cuadros, alineados a medio cuadro
    final layers = <MosaicLayer>[];
    final count = 3 + (cyberNoise(seed, 0, 0, 50) * 3).floor().clamp(0, 2);
    final half = grid.cell / 2;
    final screen = Offset.zero & size;
    for (var i = 0; i < count; i++) {
      final x = grid.margin + ((cyberNoise(seed, i, 1, 51) * (grid.columns * 2 - 1)).floor() - 1) * half;
      final y = grid.top + ((cyberNoise(seed, i, 2, 52) * (rows * 2)).floor() - 1) * half;
      final w = (2 + (cyberNoise(seed, i, 3, 53) * 4).floor()) * half;
      final h = (2 + (cyberNoise(seed, i, 4, 54) * 4).floor()) * half;
      final rect = Rect.fromLTWH(x, y, w, h).intersect(screen);
      if (rect.isEmpty) continue;
      final dark = cyberNoise(seed, i, 5, 55) < 0.6;
      layers.add(
        MosaicLayer(
          rect: rect,
          color: dark ? Color(0xFF000000).withValues(alpha: 0.10 + 0.10 * cyberNoise(seed, i, 6, 56)) : Color(0xFFFFFFFF).withValues(alpha: 0.04 + 0.04 * cyberNoise(seed, i, 6, 57)),
        ),
      );
    }
    return Mosaic(tiles: tiles, layers: layers);
  }
}
