import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// La **retícula** del estilo Cyber de KyraAdmin: la pantalla dividida en cuadros iguales. La usan el fondo (`CyberTiles`), que pinta cada
/// cuadro con su propia exposición, y el tablero de Inicio, que coloca sus paneles exactamente sobre esos cuadros: así los paneles se ven
/// como parte del fondo.
///
/// Hay [columns] columnas entre los dos márgenes de [margin] px (los márgenes quedan como franjas estrechas) y las filas son del mismo alto
/// que las columnas (cuadros), contadas desde [top] hacia abajo (y también hacia arriba, para cubrir la barra de estado).
@immutable
class CyberGrid {
  const CyberGrid({required this.width, required this.top, this.columns = defaultColumns, this.margin = defaultMargin});

  /// La retícula de la pantalla: su ancho y, como origen, el borde de arriba del contenido de Inicio (bajo la barra de estado, con su margen).
  factory CyberGrid.of(BuildContext context) =>
      CyberGrid(width: MediaQuery.sizeOf(context).width, top: MediaQuery.paddingOf(context).top + boardTop);

  /// Lo de siempre: cuatro columnas y el margen lateral de las pantallas.
  static const defaultColumns = 4;
  static const defaultMargin = 16.0;

  /// Lo que baja el tablero de Inicio desde el borde de la zona segura (su `padding` de arriba).
  static const boardTop = 14.0;

  final double width;
  final double top;
  final int columns;
  final double margin;

  /// El lado de un cuadro.
  double get cell => math.max(1, (width - margin * 2) / columns);

  /// Dónde empieza la columna [col] y la fila [row] (pueden ser negativas o pasar del final: la retícula sigue).
  double x(int col) => margin + col * cell;
  double y(int row) => top + row * cell;

  /// El rectángulo de [cols] × [rows] cuadros a partir de la columna [col] y la fila [row].
  Rect rect(int col, int row, {int cols = 1, int rows = 1}) => Rect.fromLTWH(x(col), y(row), cols * cell, rows * cell);

  /// Todos los cuadros que tocan una pantalla de [height] px de alto, con su columna y fila (los márgenes cuentan como columnas -1 y
  /// [columns], recortadas a la pantalla).
  Iterable<({int col, int row, Rect rect})> cells(double height) sync* {
    final firstRow = -((top / cell).ceil());
    final lastRow = ((height - top) / cell).ceil();
    for (var row = firstRow; row < lastRow; row++) {
      for (var col = -1; col <= columns; col++) {
        final r = rect(col, row).intersect(Rect.fromLTWH(0, 0, width, height));
        if (r.width > 0 && r.height > 0) yield (col: col, row: row, rect: r);
      }
    }
  }

  /// Un alto [h] redondeado hacia arriba a cuadros enteros (con un poco de holgura para no saltar un cuadro por medio píxel).
  double snap(double h) => math.max(1, ((h - 0.5) / cell).ceil()) * cell;

  @override
  bool operator ==(Object other) => other is CyberGrid && other.width == width && other.top == top && other.columns == columns && other.margin == margin;

  @override
  int get hashCode => Object.hash(width, top, columns, margin);
}

/// Hace que [child] mida **un número entero de cuadros** de alto (de lado [cell]): lo mide con su alto natural y luego lo estira hasta el
/// siguiente múltiplo. Así un panel de alto variable (el reproductor) acaba en una línea de la retícula.
class GridSnap extends SingleChildRenderObjectWidget {
  const GridSnap({super.key, required this.cell, super.child});

  final double cell;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGridSnap(cell);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) => (renderObject as _RenderGridSnap).cell = cell;
}

class _RenderGridSnap extends RenderProxyBox {
  _RenderGridSnap(this._cell);

  double _cell;
  set cell(double value) {
    if (value == _cell) return;
    _cell = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    final width = constraints.maxWidth;
    // primero con su alto natural y después, otra vez, con el alto de cuadros enteros (sin «dry layout»: el contenido puede llevar un
    // `LayoutBuilder`, que no lo admite)
    child.layout(BoxConstraints(minWidth: width, maxWidth: width), parentUsesSize: true);
    final snapped = math.max(1, ((child.size.height - 0.5) / _cell).ceil()) * _cell;
    final h = constraints.constrainHeight(snapped);
    child.layout(BoxConstraints.tightFor(width: width, height: h), parentUsesSize: true);
    size = constraints.constrain(Size(width, h));
  }
}
