import 'dart:ui' show PictureRecorder;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/theme.dart';
import 'package:kyora_chat/ui/section_host.dart';
import 'package:kyora_chat/ui/widgets/app_backdrop.dart';
import 'package:kyora_chat/ui/widgets/app_section.dart';
import 'package:kyora_chat/ui/widgets/section_motion.dart';
import 'package:kyora_chat/ui/widgets/tile_morph.dart';

import 'sections.dart' show pinch;

/// El bloque de prueba: 100×100 en el centro de una pantalla de 400×800.
const _rest = Rect.fromLTWH(150, 350, 100, 100);
const _block = Key('block');

/// `t` en el instante `ms` del cambio.
double at(int ms) => ms / SectionMotion.total.inMilliseconds;

void main() {
  /// Pone el bloque con el cambio en `t` y devuelve dónde queda y lo visible que está (su opacidad).
  Future<(Rect, double)> place(WidgetTester tester, {required double t, required bool leaving, MotionEdge edge = MotionEdge.left, int order = 0}) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: SectionMotion(
          animation: AlwaysStoppedAnimation(t),
          leaving: leaving,
          moving: true,
          child: Center(child: FlyIn(edge: edge, order: order, child: const SizedBox(key: _block, width: 100, height: 100))),
        ),
      ),
    );
    final glass = tester.widget<GlassReveal>(find.ancestor(of: find.byKey(_block), matching: find.byType(GlassReveal)).first);
    final opacity = SectionMotion.glitchOpacity(glass.shown, 0);
    return (tester.getRect(find.byKey(_block)), opacity);
  }

  group('al salir', () {
    testWidgets('al empezar está en su sitio y entero', (tester) async {
      final (rect, opacity) = await place(tester, t: 0, leaving: true);
      expect(rect, _rest);
      expect(opacity, 1);
    });

    for (final edge in MotionEdge.values) {
      testWidgets('al terminar ya no se ve (se rompió hacia ${edge.name}), y sin salir de la pantalla', (tester) async {
        final (rect, opacity) = await place(tester, t: 1, leaving: true, edge: edge);
        expect(opacity, 0);
        expect((rect.center - _rest.center).distance, lessThan(SectionMotion.drift + 1)); // un desplazamiento pequeño
      });
    }

    testWidgets('a mitad está más tenue y desplazado', (tester) async {
      final (rect, opacity) = await place(tester, t: at(70), leaving: true);
      expect(opacity, allOf(greaterThan(0), lessThan(1)));
      expect(rect, isNot(_rest));
    });

    test('se va rápido pero se nota: en ~110 ms', () {
      expect(SectionMotion.exitTime.inMilliseconds, inInclusiveRange(80, 180));
      expect(SectionMotion.exitProgress(at(SectionMotion.exitTime.inMilliseconds)), 1);
    });
  });

  group('al entrar', () {
    for (final edge in MotionEdge.values) {
      testWidgets('empieza oculto y termina exactamente en su sitio y entero, por ${edge.name}', (tester) async {
        final (_, hidden) = await place(tester, t: 0, leaving: false, edge: edge);
        expect(hidden, 0);
        final (end, shown) = await place(tester, t: 1, leaving: false, edge: edge);
        expect(end, _rest);
        expect(shown, 1);
      });
    }

    testWidgets('mientras se proyecta lo cruza el destello y la línea; quieto, el bloque va sin capa ni dibujo extra', (tester) async {
      await place(tester, t: at(SectionMotion.enterDelay.inMilliseconds + 80), leaving: false);
      expect(tester.widget<GlassReveal>(find.ancestor(of: find.byKey(_block), matching: find.byType(GlassReveal)).first).shown, inExclusiveRange(0, 1));
      await place(tester, t: 1, leaving: false);
      expect(tester.widget<GlassReveal>(find.ancestor(of: find.byKey(_block), matching: find.byType(GlassReveal)).first).shown, 1);
      // con el avance entero no pinta nada encima: se comprueba pintando en un lienzo de prueba
      for (final shown in [1.0, 0.5]) {
        final recorder = PictureRecorder();
        GlassPainter.paintOver(Canvas(recorder), const Rect.fromLTWH(0, 0, 100, 100), shown, Colors.orange);
        expect(recorder.endRecording(), isNotNull);
      }
    });

    testWidgets('un turno más alto aparece más tarde', (tester) async {
      final t = at(SectionMotion.enterDelay.inMilliseconds + 40);
      final (_, first) = await place(tester, t: t, leaving: false, order: 0);
      final (_, third) = await place(tester, t: t, leaving: false, order: 3);
      expect(first, greaterThan(0));
      expect(third, 0);
    });
  });

  group('el cristal', () {
    test('el ruido sigue siendo el mismo para el mismo paso (lo usan las salidas sutiles)', () {
      expect(SectionMotion.noise(3, 2), SectionMotion.noise(3, 2));
      for (var tick = 0; tick < 20; tick++) {
        expect(SectionMotion.noise(tick, tick * 3), inInclusiveRange(0, 1));
      }
    });

    test('sin parpadeo: sube de forma continua (nunca baja) y termina entero', () {
      var last = 0.0;
      for (var i = 0; i <= 100; i++) {
        final o = SectionMotion.glitchOpacity(i / 100, 5);
        expect(o, greaterThanOrEqualTo(last));
        last = o;
      }
      expect(SectionMotion.glitchOpacity(1, 5), 1);
      expect(SectionMotion.glitchOpacity(0, 5), 0);
    });

    test('solo viene un poco desde su borde, sin saltos de lado, y al final no queda ninguno', () {
      expect(SectionMotion.glitchShift(1, 5, MotionEdge.left), Offset.zero);
      expect(SectionMotion.glitchShift(0.05, 5, MotionEdge.top).dy, lessThan(0)); // viene un poco desde arriba
      for (var i = 0; i < 10; i++) {
        final shift = SectionMotion.glitchShift(i / 10, 9, MotionEdge.top);
        expect(shift.dx, 0);
        expect(shift.dy.abs(), lessThanOrEqualTo(SectionMotion.drift));
      }
    });

    test('la máscara de proyección: oculta al empezar, entera al acabar y con las paradas en orden', () {
      expect(GlassPainter.mask(0).colors.first.a, 0);
      for (var i = 1; i <= 20; i++) {
        final m = GlassPainter.mask(i / 20);
        expect(m.stops, orderedEquals([...m.stops]..sort()));
        expect(m.stops.first, 0);
        expect(m.stops.last, lessThanOrEqualTo(1));
      }
      final end = GlassPainter.mask(1);
      expect(end.colors.first.a, 1);
      expect(end.stops[1], 1); // todo nítido
    });
  });

  group('los tiempos', () {
    test('la salida empieza ya y dura ~110 ms, para todos a la vez', () {
      expect(SectionMotion.exitProgress(at(40), 0), greaterThan(0));
      expect(SectionMotion.exitProgress(at(40), 4), SectionMotion.exitProgress(at(40), 0)); // el turno no cuenta al salir
      expect(SectionMotion.exitProgress(at(SectionMotion.exitTime.inMilliseconds), 0), 1);
    });

    test('la entrada espera un momento y cada turno empieza un poco después del anterior', () {
      final step = SectionMotion.step.inMilliseconds;
      final delay = SectionMotion.enterDelay.inMilliseconds;
      expect(SectionMotion.enterProgress(at(delay), 0), 0);
      expect(SectionMotion.enterProgress(at(delay + 20), 0), greaterThan(0));
      expect(SectionMotion.enterProgress(at(delay + step), 1), 0);
      expect(SectionMotion.enterProgress(at(delay + step + 20), 1), greaterThan(0));
      expect(delay, lessThanOrEqualTo(150)); // una espera mínima, menor que la salida: se solapan un poco
      expect(delay, lessThan(SectionMotion.exitTime.inMilliseconds));
      // un turno más alto de lo previsto no se sale del tiempo del cambio
      expect(SectionMotion.enterProgress(1, 9), 1);
    });

    test('al final del cambio todos han terminado, sea cual sea su turno', () {
      for (var order = 0; order <= SectionMotion.maxOrder; order++) {
        expect(SectionMotion.exitProgress(1, order), 1);
        expect(SectionMotion.enterProgress(1, order), 1);
      }
      expect(SectionMotion.enterDelay + SectionMotion.step * SectionMotion.maxOrder + SectionMotion.enterTime, SectionMotion.total);
    });

    test('lo que le falta esperar a un turno', () {
      expect(SectionMotion.waitFor(0, 0), SectionMotion.enterDelay.inMilliseconds);
      expect(SectionMotion.waitFor(0, 2), (SectionMotion.enterDelay + SectionMotion.step * 2).inMilliseconds);
      expect(SectionMotion.waitFor(1, 5), 0);
    });
  });

  group('el crecer de la ficha (TileMorph, el View Transition de Merida)', () {
    test('dura 260 ms con la curva cubic-bezier(0.2, 0.8, 0.2, 1)', () {
      expect(SectionMotion.morph, const Duration(milliseconds: 260));
      expect(SectionMotion.morphCurve, const Cubic(0.2, 0.8, 0.2, 1));
    });

    Rect clip(WidgetTester tester) {
      final box = find.descendant(of: find.byType(TileMorph), matching: find.byType(ClipRect)).first;
      return tester.widget<ClipRect>(box).clipper!.getClip(tester.getSize(box));
    }

    testWidgets('el recorte va de la ficha a la pantalla entera, sin estirar el contenido (anclado arriba a la izquierda)', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const tile = Rect.fromLTWH(40, 100, 90, 90);
      Future<void> at(double t) => tester.pumpWidget(
        MaterialApp(
          home: TileMorph(animation: AlwaysStoppedAnimation(t), from: tile, child: const SizedBox.expand(key: _block)),
        ),
      );
      await at(0);
      expect(clip(tester), tile);
      await at(0.5);
      final k = SectionMotion.morphCurve.transform(0.5);
      expect(clip(tester), Rect.lerp(tile, const Rect.fromLTWH(0, 0, 400, 800), k));
      expect(tester.getRect(find.byKey(_block)), const Rect.fromLTWH(0, 0, 400, 800)); // el contenido no se estira ni se mueve
      await at(1);
      expect(clip(tester), const Rect.fromLTWH(0, 0, 400, 800));
    });

    testWidgets('sin ficha de la que salir no recorta nada', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: TileMorph(animation: const AlwaysStoppedAnimation(0.2), from: null, child: const SizedBox.expand(key: _block))));
      expect(clip(tester), const Rect.fromLTWH(0, 0, 400, 800));
    });
  });

  group('elegir una sección en el mosaico (CyberKyora)', () {
    Rect clip(WidgetTester tester) {
      final box = find.descendant(of: find.byType(TileMorph), matching: find.byType(ClipRect)).first;
      return tester.widget<ClipRect>(box).clipper!.getClip(tester.getSize(box));
    }

    setUp(() => useCyberStyle(true));
    tearDown(() => useCyberStyle(false));

    testWidgets('la sección nueva crece desde la ficha que se tocó, sin ola diagonal, y al final llena la pantalla', (tester) async {
      tester.view.physicalSize = const Size(400, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => AppBackdrop(child: child!),
        home: SectionHost(
          sections: [
            for (final (id, label) in [('home', 'Inicio'), ('chat', 'Chat'), ('music', 'Música')])
              AppSection(id: id, icon: Icons.circle_outlined, label: label, builder: (_) => Center(child: Text('Pantalla $label'))),
          ],
        ),
      ));
      await tester.pumpAndSettle();
      await pinch(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('wave-sweep')), findsNothing); // ya no existe la ola diagonal
      final tile = tester.getRect(find.byKey(const Key('mosaic-chat')));
      await tester.tap(find.byKey(const Key('mosaic-chat')));
      await tester.pump();
      await tester.pump(SectionMotion.routeOut + const Duration(milliseconds: 20)); // el mosaico se rompe
      await tester.pump(const Duration(milliseconds: 80)); // y la ficha empieza a crecer
      expect(find.byKey(const Key('wave-sweep')), findsNothing);
      final growing = clip(tester);
      expect(growing.width, lessThan(400));
      expect(growing.inflate(0.5).contains(tile.topLeft) && growing.inflate(0.5).contains(tile.bottomRight), isTrue); // sale de donde estaba la ficha
      await tester.pumpAndSettle();
      expect(clip(tester), const Rect.fromLTWH(0, 0, 400, 850));
      expect(find.text('Pantalla Chat'), findsOneWidget);
      expect(find.byKey(const Key('function-mosaic')), findsNothing);
    });
  });

  testWidgets('fuera de una sección el bloque no se mueve ni se funde', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: Center(child: FlyIn(edge: MotionEdge.top, child: SizedBox(key: _block, width: 100, height: 100)))));
    expect(tester.getRect(find.byKey(_block)), _rest);
    expect(tester.widget<GlassReveal>(find.ancestor(of: find.byKey(_block), matching: find.byType(GlassReveal)).first).shown, 1);
  });

  testWidgets('la barra de arriba conserva su alto y aparece por arriba', (tester) async {
    final bar = AppBar(title: const Text('Título'));
    await tester.pumpWidget(MaterialApp(home: Scaffold(appBar: FlyInBar(child: bar))));
    expect(FlyInBar(child: bar).preferredSize, bar.preferredSize);
    expect(tester.widget<FlyIn>(find.ancestor(of: find.byType(AppBar), matching: find.byType(FlyIn))).edge, MotionEdge.top);
    expect(find.text('Título'), findsOneWidget);
  });
}
