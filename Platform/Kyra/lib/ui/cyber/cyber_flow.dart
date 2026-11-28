import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../theme.dart' show cyberStyle;
import '../widgets/section_motion.dart';
import 'cyber_grid.dart';
import 'cyber_occupancy.dart';

/// Un bloque de contenido de un [GridFlow]: dice entre cuántas **columnas** de la retícula puede ocupar ([minCols] a [maxCols]) y, como
/// mínimo, cuántas filas ([minRows]); el resto lo decide su contenido. [order] es su turno en la transición de la pantalla (el mismo de su
/// `FlyIn`): con él se encienden los cuadros que ocupa.
///
/// Su contenido recibe el ancho exacto de sus columnas y, como máximo, el alto de sus filas (así lo que se estire —una cabecera arriba y el
/// resto abajo— llena el bloque); y **si el contenido cambia de tamaño, el reparto se rehace** (el bloque avisa a su [GridFlow]).
class GridBlock extends SingleChildRenderObjectWidget {
  const GridBlock({super.key, this.minCols = 1, this.maxCols = CyberGrid.defaultColumns, this.minRows = 1, this.order = 0, required Widget super.child});

  final int minCols;
  final int maxCols;
  final int minRows;
  final int order;

  @override
  RenderGridBlock createRenderObject(BuildContext context) => RenderGridBlock(minCols: minCols, maxCols: maxCols, minRows: minRows, order: order);

  @override
  void updateRenderObject(BuildContext context, RenderGridBlock renderObject) {
    renderObject
      ..minCols = minCols
      ..maxCols = maxCols
      ..minRows = minRows
      ..order = order;
  }
}

/// El render de un [GridBlock]: pasa a su contenido el ancho fijado por su [GridFlow] y, como máximo, el alto fijado (o ninguno al medirlo).
class RenderGridBlock extends RenderBox with RenderObjectWithChildMixin<RenderBox> {
  RenderGridBlock({required this.minCols, required this.maxCols, required this.minRows, required this.order});

  int minCols;
  int maxCols;
  int minRows;
  int order;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! BoxParentData) child.parentData = BoxParentData();
  }

  /// Un bloque con alto fijado por su flujo es una «frontera» de re-layout y el aviso de que su contenido cambió no pasaría de aquí: se le
  /// pasa al flujo para que lo vuelva a medir.
  @override
  void markNeedsLayout() {
    super.markNeedsLayout();
    parent?.markNeedsLayout();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    assert(debugCannotComputeDryLayout(reason: 'GridBlock no admite el cálculo en seco.'));
    return Size.zero;
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.constrain(Size(constraints.maxWidth, 0));
      return;
    }
    child.layout(BoxConstraints(minWidth: constraints.maxWidth, maxWidth: constraints.maxWidth, maxHeight: constraints.maxHeight), parentUsesSize: true);
    size = constraints.constrain(Size(constraints.maxWidth, child.size.height));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => child?.hitTest(result, position: position) ?? false;

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child != null) context.paintChild(child, offset);
  }
}

/// Lo que cada [GridBlock] recibe de su [GridFlow]: dónde y de qué tamaño va.
class GridFlowParentData extends ContainerBoxParentData<RenderGridBlock> {
  /// El lugar que se le dio, en cuadros; `cols` y `rows` son 0 si no ocupa nada (su contenido mide 0).
  int col = 0;
  int row = 0;
  int cols = 0;
  int rows = 0;
}

/// Reparte bloques ([GridBlock]) **sobre los cuadros de la retícula del fondo** y hace que se adapten a su contenido: cada uno se mide con el
/// ancho de cada número de columnas que admite y se queda con el que ocupa **menos cuadros** (ancho × alto, redondeando el alto hacia arriba a
/// cuadros enteros); después se coloca en el primer hueco libre, por filas y en orden. Un bloque cuyo contenido mide 0 no ocupa nada.
///
/// El ancho es el de las [columns] columnas (cuadros cuadrados de `ancho / columns`). Además cuenta al [CellOccupancy] de la app qué
/// rectángulos ocupan los bloques, para que **el fondo** pinte esos cuadros como su contenedor (sin una caja encima) y los encienda a la vez que
/// el contenido entra o sale.
class GridFlow extends StatefulWidget {
  const GridFlow({super.key, required this.children, this.columns = CyberGrid.defaultColumns});

  /// Los bloques: [GridBlock] directamente.
  final List<GridBlock> children;
  final int columns;

  @override
  State<GridFlow> createState() => _GridFlowState();
}

class _GridFlowState extends State<GridFlow> with OccupancyPublisher<GridFlow> {
  RenderGridFlow? _render;

  @override
  RenderBox? get occupancyBox => _render;

  @override
  Iterable<({Rect rect, int order})> get occupiedRects => _render?.placed ?? const [];

  @override
  Widget build(BuildContext context) {
    final motion = SectionMotion.maybeOf(context);
    occupancyActive = TickerMode.valuesOf(context).enabled; // una pantalla tapada por otra no ocupa cuadros
    final secondary = ModalRoute.of(context)?.secondaryAnimation;
    return AnimatedBuilder(
      animation: Listenable.merge([motion?.animation ?? kAlwaysCompleteAnimation, ?secondary]),
      builder: (context, _) {
        // en cada paso de la transición (y cada vez que se rehace) se vuelve a contar qué se ve
        scheduleOccupancy();
        return _GridFlowBody(
          columns: widget.columns,
          onRender: (r) => _render = r,
          onPaint: scheduleOccupancy, // también al moverse sin rehacerse (el desplazamiento de la lista)
          children: widget.children,
        );
      },
    );
  }
}

class _GridFlowBody extends MultiChildRenderObjectWidget {
  const _GridFlowBody({required super.children, required this.columns, required this.onRender, required this.onPaint});

  final int columns;
  final ValueChanged<RenderGridFlow> onRender;
  final VoidCallback onPaint;

  @override
  RenderGridFlow createRenderObject(BuildContext context) {
    final render = RenderGridFlow(columns: columns, onPaint: onPaint);
    onRender(render);
    return render;
  }

  @override
  void updateRenderObject(BuildContext context, RenderGridFlow renderObject) {
    renderObject
      ..columns = columns
      ..onPaint = onPaint;
    onRender(renderObject);
  }
}

/// El render de [GridFlow].
class RenderGridFlow extends RenderBox with ContainerRenderObjectMixin<RenderGridBlock, GridFlowParentData>, RenderBoxContainerDefaultsMixin<RenderGridBlock, GridFlowParentData> {
  RenderGridFlow({required int columns, this.onPaint}) : _columns = columns; // ignore: prefer_initializing_formals

  int _columns;
  int get columns => _columns;
  set columns(int value) {
    if (value == _columns) return;
    _columns = value;
    markNeedsLayout();
  }

  /// Avisa de que se pintó (para volver a apuntar lo ocupado).
  VoidCallback? onPaint;

  /// Lo que ocupa cada bloque con contenido, en coordenadas de este render, con su turno.
  List<({Rect rect, int order})> placed = const [];

  @override
  void setupParentData(RenderGridBlock child) {
    if (child.parentData is! GridFlowParentData) child.parentData = GridFlowParentData();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    assert(debugCannotComputeDryLayout(reason: 'GridFlow mide a sus hijos con varios anchos y no admite el cálculo en seco.'));
    return Size.zero;
  }

  @override
  void performLayout() {
    assert(constraints.hasBoundedWidth, 'GridFlow necesita un ancho acotado.');
    final width = constraints.maxWidth;
    final cell = width / _columns;
    final taken = <List<bool>>[]; // lo ocupado, por fila y columna
    bool free(int row, int col, int cols, int rows) {
      for (var r = row; r < row + rows; r++) {
        if (r >= taken.length) continue;
        for (var c = col; c < col + cols; c++) {
          if (taken[r][c]) return false;
        }
      }
      return true;
    }

    void take(int row, int col, int cols, int rows) {
      while (taken.length < row + rows) {
        taken.add(List.filled(_columns, false));
      }
      for (var r = row; r < row + rows; r++) {
        for (var c = col; c < col + cols; c++) {
          taken[r][c] = true;
        }
      }
    }

    var cursorRow = 0;
    var cursorCol = 0;
    var usedRows = 0;
    final out = <({Rect rect, int order})>[];
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as GridFlowParentData;
      final low = child.minCols.clamp(1, _columns);
      final high = child.maxCols.clamp(low, _columns);
      // medirlo con cada ancho posible y quedarse con el que ocupa menos cuadros (a igualdad, el más estrecho)
      var bestCols = 0;
      var bestRows = 0;
      var bestArea = double.infinity;
      for (var cols = low; cols <= high; cols++) {
        child.layout(BoxConstraints.tightFor(width: cols * cell), parentUsesSize: true);
        final h = child.size.height;
        if (h <= 0) break;
        final rows = math.max(child.minRows, ((h - 0.5) / cell).ceil());
        if (cols * rows < bestArea) {
          bestArea = (cols * rows).toDouble();
          bestCols = cols;
          bestRows = rows;
        }
      }
      if (bestCols == 0) {
        // su contenido no mide nada: no ocupa ningún cuadro
        child.layout(BoxConstraints.tightFor(width: low * cell, height: 0), parentUsesSize: true);
        data
          ..offset = Offset.zero
          ..cols = 0
          ..rows = 0;
        continue;
      }
      // el primer hueco libre desde el cursor, por filas
      var row = cursorRow;
      var col = cursorCol;
      while (true) {
        if (col + bestCols > _columns) {
          row++;
          col = 0;
          continue;
        }
        if (free(row, col, bestCols, bestRows)) break;
        col++;
      }
      take(row, col, bestCols, bestRows);
      cursorRow = row;
      cursorCol = col + bestCols;
      child.layout(BoxConstraints.tightFor(width: bestCols * cell, height: bestRows * cell), parentUsesSize: true);
      data
        ..offset = Offset(col * cell, row * cell)
        ..col = col
        ..row = row
        ..cols = bestCols
        ..rows = bestRows;
      usedRows = math.max(usedRows, row + bestRows);
      out.add((rect: Rect.fromLTWH(col * cell, row * cell, bestCols * cell, bestRows * cell), order: child.order));
    }
    placed = out;
    size = constraints.constrain(Size(width, usedRows * cell));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) {
    defaultPaint(context, offset);
    onPaint?.call();
  }
}

/// El interior de un bloque de Inicio: la [header] (la cabecera) **arriba** y el resto ([children]) **abajo**, con el hueco que sobre entre las
/// dos. Es lo que antes hacía un `Spacer`, pero sin él se puede medir el alto natural del bloque (`GridFlow` lo mide sin límite de alto); con el
/// bloque ya a su alto de cuadros, la cabecera queda arriba y el resto abajo.
class GridTileBody extends StatelessWidget {
  const GridTileBody({super.key, required this.header, required this.children, this.crossAxisAlignment = CrossAxisAlignment.start});

  final Widget header;
  final List<Widget> children;
  final CrossAxisAlignment crossAxisAlignment;

  /// El hueco mínimo entre la cabecera y lo de abajo.
  static const gap = 8.0;

  @override
  Widget build(BuildContext context) {
    // CyberKyora: sin cabecera; solo el contenido, centrado en sus cuadros (el cuadro del fondo es su contenedor)
    if (cyberStyle) return Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: crossAxisAlignment, children: children);
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: crossAxisAlignment,
      children: [
        header,
        Padding(
          padding: const EdgeInsets.only(top: gap),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: crossAxisAlignment, children: children),
        ),
      ],
    );
  }
}

/// Una fila de [children] que, si su alto está fijado (el bloque ya tiene sus cuadros), los **estira** a todo ese alto y, si no (cuando
/// `GridFlow` la mide), los deja a su alto natural.
class GridFillRow extends StatelessWidget {
  const GridFillRow({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => Row(crossAxisAlignment: box.hasBoundedHeight ? CrossAxisAlignment.stretch : CrossAxisAlignment.start, children: children),
    );
  }
}
