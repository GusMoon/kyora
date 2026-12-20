import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'section_motion.dart' show GlassReveal, SectionMotion;

/// El cambio de pantalla (del inicio a una sección, o de una sección a otra) para lo que va **dentro** de cada pantalla. Al cambiar, los
/// componentes de la que se va **dejan su sitio hacia el borde más cercano** (los de la izquierda por la izquierda, los de arriba por arriba…)
/// apagándose, y después los de la que llega **vienen desde sus bordes** hasta su sitio. Los textos se descifran (`HackText`) y los modelos se
/// proyectan como un holograma ([HoloMaterialize]).
///
/// [animation] va de 0 (todo en los bordes, oculto) a 1 (todo en su sitio). Al entrar recorre [total] con una espera inicial ([enterStart],
/// mientras se va la otra); al salir, [exit] sin espera. [run] cuenta las veces que la pantalla ha entrado: los textos se vuelven a escribir
/// cada vez.
class PaneMotion extends InheritedWidget {
  const PaneMotion({super.key, required this.animation, required this.run, required super.child});

  final Animation<double> animation;
  final int run;

  /// Lo que tarda en irse la pantalla que se deja y en llegar la nueva (con su espera dentro).
  static const exit = Duration(milliseconds: 200);
  static const total = Duration(milliseconds: 460);

  /// La parte de [total] que la pantalla nueva espera antes de empezar a llegar (lo que tarda en despejarse la otra).
  static const enterStart = 0.36;

  /// La fracción del recorrido que un componente espera según lo cerca que esté del centro (los del centro, los últimos).
  static const stagger = 0.28;

  static PaneMotion? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<PaneMotion>();

  /// Lo que le falta (en ms) a una pantalla que entra para que empiecen a llegar sus componentes; 0 si ya están o se está yendo.
  static double waitMs(Animation<double> animation) {
    if (animation.status != AnimationStatus.forward) return 0;
    return math.max(0, (enterStart - animation.value) * total.inMilliseconds);
  }

  /// Lo que lleva hecho un componente con la pantalla en [value]: 0 en su borde, 1 en su sitio. [lag] (de 0 a 1) es lo que se retrasa
  /// (los del centro, más). Al entrar se espera además [enterStart].
  static double progressOf(double value, double lag, {required bool entering}) {
    final start = (entering ? enterStart : 0.0) + stagger * lag.clamp(0.0, 1.0) * (entering ? 1 - enterStart : 1);
    if (value >= 1) return 1;
    if (start >= 1) return 0;
    return ((value - start) / (1 - start)).clamp(0.0, 1.0);
  }

  /// Hacia dónde se va (y de dónde viene) un componente con el centro en [center] dentro de una pantalla de [screen]: el borde más cercano en
  /// proporción, y lo que tiene que recorrer para salir del todo ([rect], su caja en la pantalla).
  static Offset travelOf(Rect rect, Size screen) {
    if (screen.isEmpty) return Offset.zero;
    final c = rect.center;
    final nx = (c.dx - screen.width / 2) / (screen.width / 2);
    final ny = (c.dy - screen.height / 2) / (screen.height / 2);
    if (nx.abs() >= ny.abs() * 0.9) {
      return nx >= 0 ? Offset(screen.width - rect.left, 0) : Offset(-rect.right, 0);
    }
    return ny >= 0 ? Offset(0, screen.height - rect.top) : Offset(0, -rect.bottom);
  }

  /// Lo cerca del centro de la pantalla que está [center]: 1 en el centro, 0 en una esquina.
  static double centrality(Offset center, Size screen) {
    if (screen.isEmpty) return 0;
    final nx = (center.dx - screen.width / 2) / (screen.width / 2);
    final ny = (center.dy - screen.height / 2) / (screen.height / 2);
    return (1 - math.max(nx.abs(), ny.abs())).clamp(0.0, 1.0).toDouble();
  }

  @override
  bool updateShouldNotify(PaneMotion old) => old.animation != animation || old.run != run;
}

/// Un **componente** de una pantalla (una ficha, un panel, una tarjeta): en un cambio de pantalla se va hacia su borde más cercano y vuelve
/// desde él (ver [PaneMotion]). Fuera de una pantalla, o dentro de otro componente (que ya lo mueve), no hace nada.
class EdgeSlot extends StatelessWidget {
  const EdgeSlot({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = PaneMotion.maybeOf(context);
    if (motion == null || context.getInheritedWidgetOfExactType<_InsideSlot>() != null) return child;
    return _InsideSlot(
      child: _EdgeFly(animation: motion.animation, screen: MediaQuery.sizeOf(context), child: child),
    );
  }
}

class _InsideSlot extends InheritedWidget {
  const _InsideSlot({required super.child});

  @override
  bool updateShouldNotify(_InsideSlot old) => false;
}

class _EdgeFly extends SingleChildRenderObjectWidget {
  const _EdgeFly({required this.animation, required this.screen, super.child});

  final Animation<double> animation;
  final Size screen;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderEdgeFly(animation, screen);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderEdgeFly)
      ..animation = animation
      ..screen = screen;
  }
}

class _RenderEdgeFly extends RenderProxyBox {
  _RenderEdgeFly(this._animation, this._screen);

  Animation<double> _animation;
  set animation(Animation<double> value) {
    if (value == _animation) return;
    if (attached) _animation.removeListener(markNeedsPaint);
    _animation = value;
    if (attached) _animation.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  Size _screen;
  set screen(Size value) {
    if (value == _screen) return;
    _screen = value;
    markNeedsPaint();
  }

  /// Lo desplazado en el último pintado (los toques lo siguen) y si se pintó algo.
  Offset _shift = Offset.zero;
  bool _hidden = false;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _animation.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _animation.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (_hidden) return false;
    return result.addWithPaintOffset(offset: _shift, position: position, hitTest: (result, transformed) => child?.hitTest(result, position: transformed) ?? false);
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    transform.multiply(Matrix4.translationValues(_shift.dx, _shift.dy, 0));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    final value = _animation.value;
    if (value >= 1) {
      _shift = Offset.zero;
      _hidden = false;
      layer = null;
      context.paintChild(child, offset);
      return;
    }
    final rect = localToGlobal(Offset.zero) & size;
    final entering = _animation.status == AnimationStatus.forward || _animation.status == AnimationStatus.completed;
    final p = PaneMotion.progressOf(value, PaneMotion.centrality(rect.center, _screen), entering: entering);
    if (p <= 0) {
      _hidden = true;
      layer = null;
      return;
    }
    _hidden = false;
    final travel = PaneMotion.travelOf(rect, _screen);
    final away = entering ? 1 - Curves.easeOutCubic.transform(p) : 1 - Curves.easeInCubic.transform(p);
    _shift = travel * away;
    final alpha = (Curves.easeOut.transform(p) * 255).round().clamp(0, 255);
    layer = context.pushOpacity(offset, alpha, (context, offset) => context.paintChild(child, offset + _shift), oldLayer: layer as OpacityLayer?);
  }
}

/// Un **modelo** (un holograma sobre su suelo): en un cambio de pantalla se proyecta como un holograma —una línea del acento lo va
/// revelando, un destello lo cruza y parpadea un poco hasta quedar fijo— y al irse se apaga igual, al revés. Fuera de una pantalla, quieto.
class HoloMaterialize extends StatelessWidget {
  const HoloMaterialize({super.key, required this.child});

  final Widget child;

  /// Cada cuánto cambia el parpadeo (ms).
  static const flicker = 45;

  /// Lo visible que está el modelo con la pantalla en [value]: sube (o baja) a saltos cortos, como una proyección que se enciende.
  static double flickerOf(double value) {
    if (value >= 1) return 1;
    if (value <= 0) return 0;
    final tick = (value * PaneMotion.total.inMilliseconds / flicker).floor();
    final jitter = SectionMotion.noise(7, tick);
    return (0.55 + 0.45 * jitter) * Curves.easeOut.transform(value);
  }

  @override
  Widget build(BuildContext context) {
    final motion = PaneMotion.maybeOf(context);
    final accent = Theme.of(context).colorScheme.primary;
    final animation = motion?.animation ?? kAlwaysCompleteAnimation;
    // siempre la misma estructura: si cambiara a mitad, el modelo perdería su estado
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, body) {
        final entering = animation.status != AnimationStatus.reverse;
        final shown = PaneMotion.progressOf(animation.value, 0, entering: entering);
        return Opacity(
          opacity: flickerOf(shown),
          child: GlassReveal(shown: shown, accent: accent, child: body),
        );
      },
    );
  }
}
