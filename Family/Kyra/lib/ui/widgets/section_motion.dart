import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../theme.dart' show cyberStyle;

/// Por qué borde de la pantalla sale y entra un bloque.
enum MotionEdge { top, bottom, left, right }

/// El cambio de sección que está en marcha, para los bloques (`FlyIn`) de una sección. Es un efecto de **glitch / holograma**: los bloques de
/// la sección que se va se rompen y desaparecen muy rápido, todos a la vez, y los de la que llega se materializan uno tras otro (escalonados),
/// con saltos, parpadeo y franjas de interferencia hasta quedar nítidos en su sitio.
class SectionMotion extends InheritedWidget {
  const SectionMotion({super.key, required this.animation, required this.leaving, required this.moving, required super.child});

  /// El avance del cambio, de 0 a 1 y sin curva: cada bloque le aplica su propio tiempo. Lo dura `total`.
  final Animation<double> animation;

  /// Esta sección es la que se va.
  final bool leaving;

  /// Hay un cambio en curso.
  final bool moving;

  /// Lo que tarda un bloque en irse y en aparecer, la espera entre que empieza la salida y empieza la entrada, y la separación entre un
  /// bloque y el siguiente de la misma sección.
  static const exitTime = Duration(milliseconds: 210);
  static const enterTime = Duration(milliseconds: 240);
  static const enterDelay = Duration(milliseconds: 120);
  static const step = Duration(milliseconds: 45);

  /// El `order` más alto que se tiene en cuenta.
  static const maxOrder = 5;

  /// Lo que dura el cambio entero.
  static const total = Duration(milliseconds: 585);

  /// Cuánto salta como mucho un bloque (px) mientras se materializa o se rompe, y lo que se desplaza desde su borde.
  static const jitter = 14.0;
  static const drift = 10.0;

  /// Cuántos saltos da el glitch a lo largo de una aparición.
  static const ticks = 9;

  static double _phase(double t, Duration start, Duration length) =>
      ((t * total.inMilliseconds - start.inMilliseconds) / length.inMilliseconds).clamp(0.0, 1.0);

  /// Lo que lleva recorrido de su salida un bloque: 0 en su sitio, 1 ido. Salen todos a la vez (`order` no cuenta).
  static double exitProgress(double t, [int order = 0]) => _phase(t, Duration.zero, exitTime);

  /// Lo que lleva recorrido de su aparición un bloque: 0 oculto, 1 en su sitio.
  static double enterProgress(double t, int order) => Curves.easeOut.transform(_phase(t, enterDelay + step * order.clamp(0, maxOrder), enterTime));

  /// La espera (en milisegundos) que le queda a un bloque de turno `order` para empezar a aparecer, estando el cambio en `t`; 0 si ya empezó.
  static double waitFor(double t, int order) => math.max(0.0, (enterDelay + step * order.clamp(0, maxOrder)).inMilliseconds - t * total.inMilliseconds);

  /// Un número «al azar» entre 0 y 1, siempre el mismo para la misma semilla y el mismo paso (así el glitch salta a saltos, no a cada cuadro).
  static double noise(int seed, int tick) {
    var x = (seed * 374761393 + tick * 668265263) & 0x7fffffff;
    x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff;
    return (x & 0xffff) / 0xffff;
  }

  /// Lo visible que está un bloque con el avance `shown` (0 oculto → 1 entero): sube con el avance pero **parpadea** (en algunos saltos casi se
  /// apaga).
  static double glitchOpacity(double shown, int seed) {
    if (shown <= 0) return 0;
    if (shown >= 1) return 1;
    if (cyberStyle) return shown; // KyraAdmin: sube continuo, sin parpadeo
    final tick = (shown * ticks).floor();
    return noise(seed, tick) < 0.3 ? shown * 0.3 : shown;
  }

  /// Lo visible que está algo que **se apaga** (un panel que se cierra) con el avance `shown` (1 entero → 0 ido): baja de forma continua, sin
  /// parpadeo. Es la versión sutil del glitch para las salidas: rápida y limpia.
  static double quietOpacity(double shown) => Curves.easeIn.transform(shown.clamp(0.0, 1.0));

  /// Dónde está algo que se apaga: un temblor leve de lado a lado (3 px como mucho) que se acaba al quedar entero.
  static Offset quietShift(double shown, int seed) {
    if (shown >= 1) return Offset.zero;
    final g = 1 - shown.clamp(0.0, 1.0);
    return Offset((noise(seed, (shown * 6).floor()) - 0.5) * 6 * g, 0);
  }

  /// Dónde está un bloque con el avance `shown`: salta de lado a saltos (más cuanto menos se ve) y viene un poco desde su borde.
  static Offset glitchShift(double shown, int seed, MotionEdge edge) {
    if (shown >= 1) return Offset.zero;
    final g = 1 - shown;
    if (cyberStyle) return FlyIn.driftFor(edge) * g; // KyraAdmin: solo llega desde su borde, sin saltos
    final tick = (shown * ticks).floor();
    final jump = (noise(seed + 11, tick) - 0.5) * 2 * jitter * g;
    return Offset(jump, 0) + FlyIn.driftFor(edge) * g;
  }

  /// **Estilo Cyber** (KyraAdmin): al salir los bloques también van **uno por uno** (como en KyraFamily), cada uno empezando [cyberExitStep]
  /// después del anterior y todos dentro de [exitTime].
  static const cyberExitStep = Duration(milliseconds: 20);

  /// Cuánto ha salido un bloque con el estilo Cyber (0 en su sitio → 1 ido), según su turno.
  static double cyberExitProgress(double t, int order) {
    final start = cyberExitStep * order.clamp(0, maxOrder);
    return Curves.easeIn.transform(_phase(t, start, exitTime - cyberExitStep * maxOrder));
  }

  /// Lo que corre un bloque con el estilo Cyber al entrar o salir: una parte del ancho de la pantalla (de lado) o unos px (de arriba/abajo).
  static const cyberRun = 0.32;
  static const cyberRise = 28.0;

  /// El desenfoque más fuerte (px) mientras un bloque corre.
  static const cyberBlur = 12.0;

  static SectionMotion? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SectionMotion>();

  /// ¿Hay un cambio de sección en curso? Fuera de una sección, nunca.
  static bool movingOf(BuildContext context) => maybeOf(context)?.moving ?? false;

  @override
  bool updateShouldNotify(SectionMotion oldWidget) => oldWidget.animation != animation || oldWidget.leaving != leaving || oldWidget.moving != moving;
}

/// Un bloque de una sección (un título, una tarjeta, una lista, una barra…): en la sección nueva **se materializa** en su turno (`order`) con
/// un efecto de glitch / holograma —salta de lado, parpadea y lo cruzan franjas de interferencia del color de la app— hasta quedar nítido; al
/// cambiar de sección se rompe igual y desaparece en un instante. Se pinta una vez en su propia capa. Fuera de una sección (pantallas
/// empujadas, pruebas sueltas) se queda quieto.
class FlyIn extends StatelessWidget {
  const FlyIn({super.key, required this.edge, this.order = 0, required this.child});

  /// El borde desde el que llega (un poco) y hacia el que se va.
  final MotionEdge edge;

  /// Su turno dentro de la sección (de 0 a `maxOrder`): cada turno empieza un poco después del anterior.
  final int order;

  final Widget child;

  /// De dónde viene el bloque al aparecer (y adonde se va), por su borde.
  static Offset driftFor(MotionEdge edge) => switch (edge) {
    MotionEdge.top => const Offset(0, -SectionMotion.drift),
    MotionEdge.bottom => const Offset(0, SectionMotion.drift),
    MotionEdge.left => const Offset(-SectionMotion.drift, 0),
    MotionEdge.right => const Offset(SectionMotion.drift, 0),
  };

  @override
  Widget build(BuildContext context) {
    if (cyberStyle) return _cyber(context);
    final motion = SectionMotion.maybeOf(context);
    final accent = Theme.of(context).colorScheme.primary;
    final seed = order * 7 + edge.index * 3 + 1;
    // siempre la misma estructura, también sin sección alrededor: si cambiara a mitad, el bloque perdería su estado
    return AnimatedBuilder(
      animation: motion?.animation ?? kAlwaysCompleteAnimation,
      child: RepaintBoundary(child: child),
      builder: (context, body) {
        var shown = 1.0; // 0 oculto, 1 en su sitio
        if (motion != null) {
          final t = motion.animation.value;
          shown = motion.leaving ? 1 - SectionMotion.exitProgress(t, order) : SectionMotion.enterProgress(t, order);
        }
        return Opacity(
          opacity: SectionMotion.glitchOpacity(shown, seed),
          child: Transform.translate(
            offset: SectionMotion.glitchShift(shown, seed, edge),
            child: CustomPaint(
              foregroundPainter: _GlitchPainter(amount: shown >= 1 ? 0 : 1 - shown, seed: seed, tick: (shown * SectionMotion.ticks).floor(), color: accent),
              child: body,
            ),
          ),
        );
      },
    );
  }

  /// El estilo Cyber (KyraAdmin), como el cambio de pantalla de KyraFamily: el bloque **corre** desde su borde (o hacia él al irse) en su
  /// turno, **borroso** mientras se mueve y nítido al llegar, con un **holograma sutil** encima (un velo del acento con líneas finas y una
  /// línea de luz que lo recorre) que se apaga **de forma continua**: nada parpadea ni salta. Quieto, sin filtros.
  Widget _cyber(BuildContext context) {
    final motion = SectionMotion.maybeOf(context);
    final route = RouteCover.maybeOf(context);
    final accent = Theme.of(context).colorScheme.primary;
    final width = MediaQuery.sizeOf(context).width;
    // siempre la misma estructura (si cambiara a mitad, el bloque perdería su estado)
    return AnimatedBuilder(
      animation: Listenable.merge([motion?.animation ?? kAlwaysCompleteAnimation, ?route?.animation, ?route?.secondary]),
      child: RepaintBoundary(child: _InsideFlyIn(child: child)),
      builder: (context, body) {
        var shown = 1.0; // 0 fuera, 1 en su sitio
        if (motion != null) {
          final t = motion.animation.value;
          shown = motion.leaving ? 1 - SectionMotion.cyberExitProgress(t, order) : Curves.easeOutCubic.transform(SectionMotion.enterProgress(t, order));
        }
        // y además lo de su pantalla empujada (o la de encima que la tapa): entra al abrirse, se va al cerrarse o al taparla
        if (route != null) shown *= route.shown(order);
        final away = 1 - shown;
        final horizontal = edge == MotionEdge.left || edge == MotionEdge.right;
        final offset = switch (edge) {
          MotionEdge.left => Offset(-width * SectionMotion.cyberRun * away, 0),
          MotionEdge.right => Offset(width * SectionMotion.cyberRun * away, 0),
          MotionEdge.top => Offset(0, -SectionMotion.cyberRise * away),
          MotionEdge.bottom => Offset(0, SectionMotion.cyberRise * away),
        };
        final blur = SectionMotion.cyberBlur * math.sin(math.pi / 2 * math.min(away * 1.4, 1));
        return Opacity(
          opacity: shown.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: offset,
            child: ImageFiltered(
              enabled: blur > 0.05,
              imageFilter: ui.ImageFilter.blur(sigmaX: horizontal ? blur : blur * 0.25, sigmaY: horizontal ? blur * 0.15 : blur),
              child: CustomPaint(foregroundPainter: SoftHologramPainter(amount: away, color: accent), child: body),
            ),
          ),
        );
      },
    );
  }
}

/// Marca lo que ya va dentro de un bloque (`FlyIn`), para que un bloque automático (`AutoFlyIn`) no se mueva dos veces.
class _InsideFlyIn extends InheritedWidget {
  const _InsideFlyIn({required super.child});

  @override
  bool updateShouldNotify(_InsideFlyIn old) => false;
}

/// Un bloque **automático** para piezas que se repiten en muchas pantallas (una fila de datos…): con el estilo CyberKyora es un `FlyIn`
/// salvo que ya esté dentro de otro (entonces se mueve con él); sin el estilo, nada.
class AutoFlyIn extends StatelessWidget {
  const AutoFlyIn({super.key, this.edge = MotionEdge.left, this.order = 2, required this.child});

  final MotionEdge edge;
  final int order;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!cyberStyle || context.getInheritedWidgetOfExactType<_InsideFlyIn>() != null) return child;
    return FlyIn(edge: edge, order: order, child: child);
  }
}

/// El cambio de una **pantalla empujada** (una subsección: Configuración, un chat, una carpeta, un visor…) con el estilo CyberKyora, para sus
/// bloques (`FlyIn`): la pantalla que se abre los trae uno por uno; al cerrarla se van uno por uno; y la de **debajo** hace lo mismo al
/// quedar tapada (se van) y al volver a verse (llegan). Usa la misma línea de tiempo que el cambio de sección (`SectionMotion.total`).
class RouteCover extends InheritedWidget {
  const RouteCover({super.key, required this.animation, required this.secondary, required super.child});

  /// La de la propia pantalla (0 → 1 al abrirse; 1 → 0 al cerrarse) y la de la que se pone encima (0 → 1 al taparla; 1 → 0 al volver).
  final Animation<double> animation;
  final Animation<double> secondary;

  static RouteCover? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<RouteCover>();

  /// Lo que se ve de un bloque de turno [order] (0 fuera → 1 en su sitio).
  double shown(int order) => RouteCover.shownFor(animation, secondary, order);

  /// Lo que se ve de un bloque de turno [order] con estas dos animaciones. Siempre en un solo sentido mientras dura cada cambio.
  static double shownFor(Animation<double> animation, Animation<double> secondary, int order) {
    final sec = secondary.value;
    if (sec > 0 || secondary.status == AnimationStatus.forward) {
      // tapada por otra: al taparse se va; al destaparse vuelve
      return secondary.status == AnimationStatus.reverse
          ? Curves.easeOutCubic.transform(SectionMotion.enterProgress(1 - sec, order))
          : 1 - SectionMotion.cyberExitProgress(sec, order);
    }
    final v = animation.value;
    return animation.status == AnimationStatus.reverse
        ? 1 - SectionMotion.cyberExitProgress(1 - v, order)
        : Curves.easeOutCubic.transform(SectionMotion.enterProgress(v, order));
  }

  @override
  bool updateShouldNotify(RouteCover old) => old.animation != animation || old.secondary != secondary;
}

/// El cambio de una pantalla empujada con el estilo CyberKyora (lo pone `LayerPageTransitions`): da a sus bloques el `RouteCover` y,
/// además, la pantalla entera aparece y se va **de forma continua** con el holograma sutil encima (así también las pantallas sin bloques
/// tienen su efecto). Sin fondo propio: detrás está el de la app, y mientras dura el cambio se ven las dos pantallas (una se va, otra llega).
class RouteMotion extends StatelessWidget {
  const RouteMotion({super.key, required this.animation, required this.secondary, required this.child});

  final Animation<double> animation;
  final Animation<double> secondary;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return RouteCover(
      animation: animation,
      secondary: secondary,
      child: AnimatedBuilder(
        animation: Listenable.merge([animation, secondary]),
        child: child,
        builder: (context, body) {
          // la pantalla entera: llega con el primer bloque y se va con el último (así el escalonado de los bloques se ve)
          final covering = secondary.value > 0 || secondary.status == AnimationStatus.forward;
          final leaving = covering ? secondary.status != AnimationStatus.reverse : animation.status == AnimationStatus.reverse;
          final shown = RouteCover.shownFor(animation, secondary, leaving ? SectionMotion.maxOrder : 0).clamp(0.0, 1.0);
          return IgnorePointer(
            ignoring: shown < 1 && leaving,
            child: Opacity(
              opacity: shown,
              child: CustomPaint(foregroundPainter: SoftHologramPainter(amount: 1 - shown, color: accent), child: body),
            ),
          );
        },
      ),
    );
  }
}

/// Cambia entre las **pestañas** de una pantalla (Nube, Reloj…) con el efecto CyberKyora: los bloques de la que se ve se van uno por uno y
/// después llegan los de la nueva, igual que al cambiar de sección. [builder] recibe la pestaña que hay que **enseñar** (la nueva solo cuando la
/// anterior ya se fue), y puede usar un `IndexedStack` para conservar el estado. En reposo deja pasar el cambio de sección de alrededor.
class CyberSwitch extends StatefulWidget {
  const CyberSwitch({super.key, required this.index, required this.builder});

  final int index;
  final Widget Function(BuildContext context, int shown) builder;

  @override
  State<CyberSwitch> createState() => _CyberSwitchState();
}

class _CyberSwitchState extends State<CyberSwitch> with TickerProviderStateMixin {
  late int _shown = widget.index;
  late final AnimationController _out = AnimationController(vsync: this, duration: SectionMotion.exitTime);
  late final AnimationController _in = AnimationController(vsync: this, duration: SectionMotion.total);
  late final Animation<double> _outTime = _out.drive(Tween(begin: 0.0, end: SectionMotion.exitTime.inMilliseconds / SectionMotion.total.inMilliseconds));
  Animation<double>? _motion;
  bool _leaving = false;
  int _run = 0;

  @override
  void didUpdateWidget(CyberSwitch old) {
    super.didUpdateWidget(old);
    if (widget.index == old.index) return;
    if (!cyberStyle) {
      _shown = widget.index; // sin el estilo CyberKyora, al instante (como siempre)
      return;
    }
    // (ya se va a construir: no hace falta `setState`)
    _leaving = true;
    _motion = _outTime;
    unawaited(_go(widget.index, ++_run));
  }

  Future<void> _go(int to, int run) async {
    await _out.forward(from: 0);
    if (!mounted || run != _run) return;
    setState(() {
      _shown = to;
      _leaving = false;
      _motion = _in;
    });
    await _in.forward(from: 0);
    if (!mounted || run != _run) return;
    setState(() => _motion = null);
  }

  @override
  void dispose() {
    _out.dispose();
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final outer = SectionMotion.maybeOf(context);
    final motion = _motion;
    // siempre un `SectionMotion` (aunque en reposo repita el de fuera), para que nada pierda su estado al empezar o acabar
    return SectionMotion(
      animation: motion ?? outer?.animation ?? kAlwaysCompleteAnimation,
      leaving: motion != null ? _leaving : (outer?.leaving ?? false),
      moving: motion != null || (outer?.moving ?? false),
      child: IgnorePointer(ignoring: motion != null, child: widget.builder(context, _shown)),
    );
  }
}

/// El **holograma sutil** del estilo Cyber: un velo del acento con líneas finas de barrido y una línea de luz que baja por el bloque mientras
/// se materializa. Todo depende solo de [amount] (1 recién empezando → 0 nítido) y baja de forma continua: no parpadea. Con 0 no pinta nada.
class SoftHologramPainter extends CustomPainter {
  const SoftHologramPainter({required this.amount, required this.color});

  final double amount;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (amount <= 0.001 || size.isEmpty) return;
    final a = amount.clamp(0.0, 1.0);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = color.withValues(alpha: 0.10 * a));
    final scan = Paint()..strokeWidth = 1..color = color.withValues(alpha: 0.16 * a);
    for (var y = 0.5; y < size.height; y += 3) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), scan);
    }
    // la línea de luz: baja de arriba abajo a medida que el bloque se materializa
    final y = size.height * (1 - a);
    canvas.drawRect(Rect.fromLTWH(0, y - 1, size.width, 2), Paint()..color = color.withValues(alpha: 0.55 * a));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant SoftHologramPainter old) => old.amount != amount || old.color != color;
}

/// El efecto de holograma de un cambio **dentro de una pantalla** (de una vista a otra, o al abrir una pantalla empujada): lo de dentro se
/// materializa con saltos, parpadeo y franjas de interferencia del color de la app según el avance de [animation] (0 oculto → 1 nítido), y al
/// revés al irse. Es el mismo glitch que el de los bloques de una sección (`FlyIn`), pero movido por la animación que se le da. Se pinta una vez
/// en su propia capa; con la animación completa no hace nada.
class HologramReveal extends StatelessWidget {
  const HologramReveal({super.key, required this.animation, this.edge = MotionEdge.bottom, this.seed = 3, required this.child});

  final Animation<double> animation;
  final MotionEdge edge;
  final int seed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return AnimatedBuilder(
      animation: animation,
      child: RepaintBoundary(child: child),
      builder: (context, body) {
        final shown = Curves.easeOut.transform(animation.value.clamp(0.0, 1.0));
        if (cyberStyle) {
          // KyraAdmin: sin parpadeo ni saltos; llega desde su borde con el holograma sutil
          return Opacity(
            opacity: shown,
            child: Transform.translate(
              offset: FlyIn.driftFor(edge) * (1 - shown),
              child: CustomPaint(foregroundPainter: SoftHologramPainter(amount: 1 - shown, color: accent), child: body),
            ),
          );
        }
        return Opacity(
          opacity: SectionMotion.glitchOpacity(shown, seed),
          child: Transform.translate(
            offset: SectionMotion.glitchShift(shown, seed, edge),
            child: CustomPaint(
              foregroundPainter: _GlitchPainter(amount: shown >= 1 ? 0 : 1 - shown, seed: seed, tick: (shown * SectionMotion.ticks).floor(), color: accent),
              child: body,
            ),
          ),
        );
      },
    );
  }
}

/// Las franjas de interferencia del holograma: unas cuantas bandas horizontales del color de la app y otras oscuras, de alto y sitio al azar
/// (cambian a saltos), y líneas de barrido. Sin glitch (`amount` 0) no pinta nada.
class _GlitchPainter extends CustomPainter {
  const _GlitchPainter({required this.amount, required this.seed, required this.tick, required this.color});

  final double amount;
  final int seed;
  final int tick;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (amount <= 0 || size.isEmpty) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final band = Paint()..color = color.withValues(alpha: 0.35 * amount);
    final cut = Paint()..color = Colors.black.withValues(alpha: 0.55 * amount);
    for (var i = 0; i < 4; i++) {
      final y = SectionMotion.noise(seed + i * 5, tick) * size.height;
      final h = 2 + SectionMotion.noise(seed + i * 9, tick) * size.height * 0.08;
      final x = (SectionMotion.noise(seed + i * 13, tick) - 0.5) * size.width * 0.3 * amount;
      canvas.drawRect(Rect.fromLTWH(x, y, size.width, h), i.isEven ? band : cut);
    }
    final scan = Paint()..strokeWidth = 1..color = color.withValues(alpha: 0.18 * amount);
    for (var y = 0.0; y < size.height; y += 3) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), scan);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GlitchPainter old) => old.amount != amount || old.tick != tick || old.color != color || old.seed != seed;
}

/// Un `FlyIn` para la barra de arriba de un `Scaffold`: aparece y se va por el borde de arriba.
class FlyInBar extends StatelessWidget implements PreferredSizeWidget {
  const FlyInBar({super.key, required this.child});

  final PreferredSizeWidget child;

  @override
  Size get preferredSize => child.preferredSize;

  @override
  Widget build(BuildContext context) => FlyIn(edge: MotionEdge.top, child: child);
}
