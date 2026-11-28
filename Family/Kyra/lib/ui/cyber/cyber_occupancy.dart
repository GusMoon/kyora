import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../widgets/section_motion.dart';

/// Qué parte de la retícula del fondo está **ocupada por contenido** (y cuánto se ve). Los bloques de una pantalla (`GridFlow`, `CellOccupant`)
/// apuntan aquí el rectángulo que ocupan, en coordenadas de pantalla, y el fondo (`CyberTiles`) lo lee para que **esos cuadros sean el
/// contenedor**: les pinta el filo y las crucecitas de las esquinas, les quita la textura y los oscurece un poco más que a sus vecinos, para que
/// se lea lo de encima. Así no hace falta dibujar una caja encima.
class CellOccupancy extends ChangeNotifier {
  final Map<Object, ({Rect rect, double amount})> _entries = {};

  /// Lo que hay apuntado ahora.
  Iterable<({Rect rect, double amount})> get entries => _entries.values;

  bool get isEmpty => _entries.isEmpty;

  /// El dueño [owner] ocupa [rect] y se ve en una proporción [amount] (de 0 a 1: se enciende y se apaga con la transición de su pantalla).
  /// Solo avisa si algo cambió.
  void set(Object owner, Rect rect, double amount) {
    final next = (rect: rect, amount: amount.clamp(0.0, 1.0));
    if (_entries[owner] == next) return;
    _entries[owner] = next;
    notifyListeners();
  }

  /// El dueño [owner] ya no ocupa nada.
  void clear(Object owner) {
    if (_entries.remove(owner) != null) notifyListeners();
  }

  /// Cuánto está ocupado el punto [point] (normalmente el centro de un cuadro): lo más que se vea de los bloques que lo cubren, o 0.
  double amountAt(Offset point) {
    var best = 0.0;
    for (final e in _entries.values) {
      if (e.amount > best && e.rect.contains(point)) best = e.amount;
    }
    return best;
  }
}

/// Reparte el [CellOccupancy] de la app (lo pone `AppBackdrop`, encima del fondo y de las pantallas).
class CellOccupancyScope extends InheritedWidget {
  const CellOccupancyScope({super.key, required this.occupancy, required super.child});

  final CellOccupancy occupancy;

  /// Lo ocupado de la app, o `null` si no hay un `CellOccupancyScope` encima (una pantalla suelta, una prueba). No pide reconstruir: quien
  /// lo lee escucha al propio [CellOccupancy].
  static CellOccupancy? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<CellOccupancyScope>()?.occupancy;

  @override
  bool updateShouldNotify(CellOccupancyScope old) => old.occupancy != occupancy;
}

/// Una **ventana** que recorta lo que ocupan los bloques de debajo (en coordenadas de pantalla): la pone `TileMorph` mientras la sección nueva
/// crece desde su ficha, para que sus cuadros del fondo no se enciendan fuera de la ventana que se ve. `null` (o sin `OccupancyClip`): sin recorte.
class OccupancyClip extends InheritedWidget {
  const OccupancyClip({super.key, required this.screenRect, required super.child});

  /// Lo que se ve ahora (lo actualiza quien recorta al pintarse).
  final ValueNotifier<Rect?> screenRect;

  static Rect? rectOf(BuildContext context) => context.getInheritedWidgetOfExactType<OccupancyClip>()?.screenRect.value;

  @override
  bool updateShouldNotify(OccupancyClip old) => old.screenRect != screenRect;
}

/// Cuánto se ve la pantalla en la que va [context] mientras otra se abre encima (1 entera → 0 tapada): la animación secundaria de su ruta.
/// Así sus cuadros del fondo se apagan a la vez que la pantalla se va, en lugar de borrarse de golpe al quedar tapada.
double routeVisibility(BuildContext context) {
  final secondary = ModalRoute.of(context)?.secondaryAnimation;
  if (secondary == null) return 1;
  return (1 - secondary.value).clamp(0.0, 1.0);
}

/// Lo común de quien **apunta en el [CellOccupancy] lo que ocupa**: lo apunta después de cada cuadro en que se pinte, se mueva la transición
/// de su pantalla o se desplace la lista en la que va; lo pasa a coordenadas de pantalla, lo recorta a esa lista (lo que la lista esconde no
/// ocupa nada) y lo borra al irse.
///
/// Quien lo usa da [occupancyBox] (el render en cuyas coordenadas están los rectángulos) y [occupiedRects], y llama a [scheduleOccupancy]
/// cuando algo pudo cambiar (al construirse y al pintarse).
mixin OccupancyPublisher<T extends StatefulWidget> on State<T> {
  CellOccupancy? _occupancy;
  ScrollPosition? _position;
  var _published = 0;
  var _scheduled = false;

  /// Si lo suyo se ve (no está tapado por otra pantalla). Lo pone quien construye (`TickerMode.of`).
  bool occupancyActive = true;

  /// El render en cuyas coordenadas están [occupiedRects] (o `null` si todavía no hay).
  RenderBox? get occupancyBox;

  /// Lo que se ocupa, en coordenadas de [occupancyBox], con su turno en la transición (el de su `FlyIn`).
  Iterable<({Rect rect, int order})> get occupiedRects;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = CellOccupancyScope.maybeOf(context);
    if (next != _occupancy) {
      _clearOccupancy();
      _occupancy = next;
    }
    // al desplazar la lista los bloques no se vuelven a pintar (van en su propia capa): se escucha a la lista
    final position = next == null ? null : Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(scheduleOccupancy);
      _position = position?..addListener(scheduleOccupancy);
    }
    scheduleOccupancy();
  }

  @override
  void dispose() {
    _position?.removeListener(scheduleOccupancy);
    _position = null;
    _clearOccupancy();
    super.dispose();
  }

  void _clearOccupancy() {
    final occupancy = _occupancy;
    if (occupancy != null) {
      for (var i = 0; i < _published; i++) {
        occupancy.clear((this, i));
      }
    }
    _published = 0;
  }

  /// Apunta lo ocupado después del cuadro en curso (el layout y el pintado ya están hechos), una sola vez por cuadro.
  void scheduleOccupancy() {
    if (_scheduled || _occupancy == null) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) _publishOccupancy();
    });
  }

  void _publishOccupancy() {
    final occupancy = _occupancy;
    final box = occupancyBox;
    if (occupancy == null || box == null || !box.attached || !box.hasSize) return;
    if (!occupancyActive) {
      _clearOccupancy();
      return;
    }
    final motion = context.getInheritedWidgetOfExactType<SectionMotion>();
    final morph = OccupancyClip.rectOf(context);
    final visible = routeVisibility(context);
    final toScreen = box.getTransformTo(null);
    // lo que se ve de la lista en la que va (si va en una)
    Rect? clip;
    final scrollable = Scrollable.maybeOf(context);
    final viewport = scrollable?.context.findRenderObject();
    if (viewport is RenderBox && viewport.attached && viewport.hasSize) clip = MatrixUtils.transformRect(viewport.getTransformTo(null), Offset.zero & viewport.size);
    var n = 0;
    for (final block in occupiedRects) {
      var rect = MatrixUtils.transformRect(toScreen, block.rect);
      if (clip != null) {
        if (!rect.overlaps(clip)) continue;
        rect = rect.intersect(clip);
      }
      if (morph != null) {
        if (!rect.overlaps(morph)) continue;
        rect = rect.intersect(morph);
      }
      if (rect.width <= 0 || rect.height <= 0) continue;
      occupancy.set((this, n), rect, SectionMotion.shownOf(motion, block.order) * visible);
      n++;
    }
    for (var i = n; i < _published; i++) {
      occupancy.clear((this, i));
    }
    _published = n;
  }
}

/// Un trozo de contenido que **ocupa los cuadros del fondo que tiene debajo**: apunta su propio rectángulo en el [CellOccupancy] de la app, y
/// el fondo pinta ahí el contenedor (filo, crucecitas y algo más de oscuridad). [order] es su turno en la transición (el de su `FlyIn`): con él
/// se encienden y apagan sus cuadros. Sin un `CellOccupancyScope` encima no hace nada.
///
/// Para que se vea como parte de la retícula, quien lo use debe medir y colocarlo en cuadros enteros (`GridSnap`, `GridFlow`…).
class CellOccupant extends StatefulWidget {
  const CellOccupant({super.key, this.order = 0, required this.child});

  final int order;
  final Widget child;

  @override
  State<CellOccupant> createState() => _CellOccupantState();
}

class _CellOccupantState extends State<CellOccupant> with OccupancyPublisher<CellOccupant> {
  RenderBox? _box;

  @override
  RenderBox? get occupancyBox => _box;

  @override
  Iterable<({Rect rect, int order})> get occupiedRects {
    final box = _box;
    if (box == null || !box.hasSize || box.size.isEmpty) return const [];
    return [(rect: Offset.zero & box.size, order: widget.order)];
  }

  @override
  Widget build(BuildContext context) {
    final motion = SectionMotion.maybeOf(context);
    occupancyActive = TickerMode.valuesOf(context).enabled; // una pantalla tapada por otra no ocupa cuadros
    final secondary = ModalRoute.of(context)?.secondaryAnimation;
    return AnimatedBuilder(
      animation: Listenable.merge([motion?.animation ?? kAlwaysCompleteAnimation, ?secondary]),
      builder: (context, child) {
        // en cada paso de la transición se vuelve a contar cuánto se ve
        scheduleOccupancy();
        return PaintNotifier(onRender: (r) => _box = r, onPaint: scheduleOccupancy, child: child);
      },
      child: widget.child,
    );
  }
}

/// Avisa ([onPaint]) cada vez que su contenido se pinta (al moverse sin reconstruirse), y da su render ([onRender]).
class PaintNotifier extends SingleChildRenderObjectWidget {
  const PaintNotifier({super.key, required this.onRender, required this.onPaint, super.child});

  final ValueChanged<RenderBox> onRender;
  final VoidCallback onPaint;

  @override
  RenderObject createRenderObject(BuildContext context) {
    final render = _RenderPaintNotifier(onPaint);
    onRender(render);
    return render;
  }

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderPaintNotifier).onPaint = onPaint;
    onRender(renderObject);
  }
}

class _RenderPaintNotifier extends RenderProxyBox {
  _RenderPaintNotifier(this.onPaint);

  VoidCallback onPaint;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    onPaint();
  }
}
