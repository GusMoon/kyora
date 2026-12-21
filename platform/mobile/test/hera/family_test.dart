/// La sección «Familia» de Kyora (en horizontal): ver quién escribió, abrir y contestar.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/kyora/data/vaultSource.dart';
import 'package:kyora_mobile/kyora/state/familyController.dart';
import 'package:kyora_mobile/kyora/theme.dart';
import 'package:kyora_mobile/kyora/ui/chat/familySection.dart';

import '../fakeNotifier.dart';
import 'fakeHera.dart';

void main() {
  testWidgets('abre la conversación de un familiar y le contesta', (tester) async {
    tester.view.physicalSize = const Size(2340, 1080);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final chat = FakeHeraChat()..userId = 'admin';
    chat.receive('Hola, soy Ana');
    final controller = FamilyController(chat, notifier: FakeNotifier());
    addTearDown(controller.dispose);

    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: FamilySection(controller: controller, viewer: FakeVaultSource()))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('family-fam-1')));
    await tester.pumpAndSettle();
    expect(find.text('Hola, soy Ana'), findsWidgets);

    await tester.enterText(find.byKey(const Key('family-input')), 'Hola Ana');
    await tester.tap(find.byKey(const Key('family-send')));
    await tester.pumpAndSettle();
    expect((chat.messages.last.body, chat.messages.last.memberId, chat.messages.last.senderId), ('Hola Ana', 'fam-1', 'admin'));
    expect(tester.takeException(), isNull);
  });
}
