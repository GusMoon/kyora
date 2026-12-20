import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/widgets/focus_space.dart';
import 'package:kyora_mobile/KYORA/ui/widgets/hack_text.dart';
import 'package:kyora_mobile/KYORA/ui/widgets/section_motion.dart';


/// Lo que se ve de un texto que se deshace.
String shownText(WidgetTester tester, Finder finder) {
  final rich = tester.widget<Text>(finder);
  return rich.textSpan?.toPlainText() ?? rich.data ?? '';
}

void main() {
  group('el texto también se deshace al irse', () {
    setUp(() => HackText.enabled = true);
    tearDown(() => HackText.enabled = false);

    Future<void> pumpText(WidgetTester tester, Animation<double> animation, {required bool leaving}) => tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: SectionMotion(
          animation: animation,
          leaving: leaving,
          moving: true,
          child: const Scaffold(body: HackText('Hola mundo cruel', textKey: Key('t'))),
        ),
      ),
    );

    testWidgets('en la sección que se va, las letras se convierten en signos y desaparecen de derecha a izquierda', (tester) async {
      final controller = AnimationController(vsync: const TestVSync(), duration: SectionMotion.total);
      addTearDown(controller.dispose);
      await pumpText(tester, controller, leaving: true);
      expect(shownText(tester, find.byKey(const Key('t'))), 'Hola mundo cruel'); // al empezar, entero
      controller.value = SectionMotion.exitTime.inMilliseconds / 2 / SectionMotion.total.inMilliseconds;
      await tester.pump();
      final mid = tester.widget<Text>(find.byKey(const Key('t'))).textSpan! as TextSpan;
      final parts = [for (final c in mid.children!) (c as TextSpan).text ?? ''];
      expect(parts[0], isNotEmpty); // lo que queda, a la izquierda
      expect(parts[1], isNotEmpty); // signos cambiantes
      expect('Hola mundo cruel'.startsWith(parts[0]), isTrue);
      controller.value = SectionMotion.exitTime.inMilliseconds / SectionMotion.total.inMilliseconds;
      await tester.pump();
      final end = tester.widget<Text>(find.byKey(const Key('t'))).textSpan! as TextSpan;
      expect((end.children![0] as TextSpan).text, isEmpty); // no queda nada escrito
      expect((end.children![1] as TextSpan).text, isEmpty);
    });

    testWidgets('en la que llega no se deshace: se escribe', (tester) async {
      final controller = AnimationController(vsync: const TestVSync(), duration: SectionMotion.total)..value = 1;
      addTearDown(controller.dispose);
      await pumpText(tester, controller, leaving: false);
      await tester.pumpAndSettle();
      expect(shownText(tester, find.byKey(const Key('t'))), 'Hola mundo cruel');
    });

    testWidgets('con HackExit, al cerrarse el panel (la animación baja) se deshace; al abrirse (sube) no', (tester) async {
      final controller = AnimationController(vsync: const TestVSync(), duration: const Duration(milliseconds: 400), value: 1);
      addTearDown(controller.dispose);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: HackExit(animation: controller, child: const HackText('Hola mundo cruel', textKey: Key('t'))))));
      await tester.pumpAndSettle();
      expect(shownText(tester, find.byKey(const Key('t'))), 'Hola mundo cruel');
      unawaited(controller.reverse());
      await tester.pump(); // el primer cuadro solo fija la hora de salida
      await tester.pump(const Duration(milliseconds: 200));
      final span = tester.widget<Text>(find.byKey(const Key('t'))).textSpan! as TextSpan;
      expect((span.children![2] as TextSpan).text, isNotEmpty); // y ya hay parte deshecha
      await tester.pump(const Duration(milliseconds: 190));
      final gone = tester.widget<Text>(find.byKey(const Key('t'))).textSpan! as TextSpan;
      expect((gone.children![0] as TextSpan).text, isEmpty); // casi al final no queda nada escrito
      await tester.pumpAndSettle();
    });
  });

  group('el panel focal se deshace al cerrarse', () {
    testWidgets('al cerrarlo no desaparece de golpe: sigue ahí un momento, parpadeando, y luego se va', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: Builder(builder: (c) {
        ctx = c;
        return const SizedBox.expand();
      }))));
      unawaited(showFocusPanel<void>(ctx, title: 'Opciones', builder: (_) => const SizedBox(height: 80, child: Text('dentro'))));
      await tester.pumpAndSettle();
      Navigator.of(ctx).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('focus-panel')), findsOneWidget); // se está yendo
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('focus-panel')), findsNothing);
    });
  });

}
