import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/state/direct_chat_controller.dart';
import 'package:kyora_chat/theme.dart';
import 'package:kyora_chat/ui/direct_chats_page.dart';

import 'fake_direct.dart';

void main() {
  group('la sección «Chats» de KyraAdmin', () {
    late FakeDirectBackend backend;
    late DirectChatsController chats;

    setUp(() {
      backend = FakeDirectBackend(uid: 'admin-1');
      chats = DirectChatsController(backend, appInForeground: () => true);
    });
    tearDown(() => chats.dispose());

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(chats.start);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: DirectChatsPage(chats: chats, backend: backend)));
      await tester.pumpAndSettle();
    }

    testWidgets('«Mis chats» enseña las conversaciones del administrador', (tester) async {
      backend.receive('m1', body: 'hola jefe', from: 'user-1');
      await open(tester);
      expect(find.byKey(const Key('dm-thread-ana')), findsOneWidget);
      expect(find.text('hola jefe'), findsOneWidget);
    });

    testWidgets('«Supervisión» enseña todas las conversaciones y borra una de verdad (con confirmación)', (tester) async {
      backend.uid = 'user-1';
      backend.receive('m1', body: 'entre ellos', from: 'user-2'); // una conversación entre ana y luis
      backend.uid = 'admin-1';
      await open(tester);
      await tester.tap(find.byKey(const Key('dm-tab-admin')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      final tile = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('dm-admin-'));
      expect(tile, findsOneWidget);
      await tester.tap(tile);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect(find.text('entre ellos'), findsOneWidget); // el administrador lo lee
      await tester.tap(find.byKey(const Key('dm-admin-delete-thread')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dm-confirm-ok')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect(backend.server, isEmpty);
      expect(backend.threads, isEmpty);
    });
  });
}
