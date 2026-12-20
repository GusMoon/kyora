import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/phone_notifications.dart';
import 'package:kyora_mobile/KYORA/state/notice_center.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/holo/holo_menu.dart';
import 'package:kyora_mobile/KYORA/ui/notices/notice_layer.dart';

import 'sections.dart';

PhoneNotification _n(String key, {String title = 'Ana', String text = 'Hola'}) =>
    PhoneNotification(key: key, package: 'com.whatsapp', app: 'WhatsApp', title: title, text: text, time: DateTime(2026, 12, 10, 9), openable: true);

void main() {
  late FakePhoneNotifications phone;
  late NoticeCenter center;

  setUp(() {
    phone = FakePhoneNotifications();
    center = NoticeCenter(popupFor: const Duration(seconds: 4));
  });

  tearDown(() => center.dispose());

  group('el centro de avisos', () {
    test('al conectarse trae las del teléfono; las nuevas salen flotando y quedan en la lista; las quitadas se van', () async {
      phone.current.add(_n('a'));
      await center.connect(phone);
      expect(center.phoneAccess, isTrue);
      expect(center.all.map((n) => n.id), ['a']);
      expect(center.popups, isEmpty); // las de antes no saltan
      phone.post(_n('b', title: 'Luis'));
      await pumpEventQueue();
      expect(center.count, 2);
      expect(center.popups.single.title, 'Luis');
      phone.remove('b');
      await pumpEventQueue();
      expect(center.count, 1);
      expect(center.popups, isEmpty);
    });

    test('una actualización sin cambiar el texto no vuelve a saltar', () async {
      await center.connect(phone);
      phone.post(_n('a'));
      await pumpEventQueue();
      center.hidePopup('a');
      phone.post(_n('a'));
      await pumpEventQueue();
      expect(center.popups, isEmpty);
      phone.post(_n('a', text: 'Otro mensaje'));
      await pumpEventQueue();
      expect(center.popups.single.text, 'Otro mensaje');
    });

    test('sin acceso a las notificaciones lo dice y no trae nada', () async {
      phone
        ..access = false
        ..current.add(_n('a'));
      await center.connect(phone);
      expect(center.phoneAccess, isFalse);
      expect(center.count, 0);
      await center.openSettings();
      expect(phone.calls, ['settings']);
    });

    test('quitar, abrir y borrar todo llegan a Android', () async {
      phone.current.addAll([_n('a'), _n('b')]);
      await center.connect(phone);
      center.say('Subido «foto.jpg»', kind: NoticeKind.success);
      expect(center.count, 3);
      await center.open(center.all.firstWhere((n) => n.id == 'a'));
      await center.dismiss('a');
      await pumpEventQueue();
      expect(phone.calls, ['open:a', 'dismiss:a']);
      await center.clearAll();
      await pumpEventQueue();
      expect(center.count, 0);
      expect(phone.calls.last, 'dismissAll');
    });
  });

  group('en pantalla', () {
    Future<void> host(WidgetTester tester) async {
      useLandscape(tester);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => NoticeHost(center: center, child: child!),
        home: Scaffold(
          body: Column(
            children: [
              NoticeBell(center: center, onTap: () {}),
              SizedBox(width: 400, height: 300, child: NoticePanel(center: center)),
            ],
          ),
        ),
      ));
    }

    testWidgets('la tarjeta flotante sale arriba, se va sola a los pocos segundos y se puede quitar antes', (tester) async {
      await host(tester);
      center.say('Subiendo «foto.jpg» al servidor…');
      await tester.pump();
      expect(find.text('Subiendo «foto.jpg» al servidor…'), findsWidgets);
      final popup = find.descendant(of: find.byKey(const Key('notice-popups')), matching: find.byType(NoticeCard));
      expect(popup, findsOneWidget);
      expect(tester.getRect(popup).top, lessThan(120));
      await tester.pump(const Duration(seconds: 5));
      expect(popup, findsNothing);
      // sigue en la lista
      expect(center.count, 1);
      center.say('Otra');
      await tester.pump();
      await tester.tap(find.descendant(of: find.byKey(const Key('notice-popups')), matching: find.byKey(const Key('notice-close-app-1'))));
      await tester.pump();
      expect(popup, findsNothing);
    });

    testWidgets('la campana cuenta los avisos; la lista los enseña y «Borrar todo» los quita', (tester) async {
      await host(tester);
      expect(find.byKey(const Key('notice-count')), findsNothing);
      center
        ..say('Uno')
        ..say('Dos');
      await tester.pump();
      expect(find.descendant(of: find.byKey(const Key('notice-count')), matching: find.text('2')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('notice-panel')), matching: find.byType(NoticeCard)), findsNWidgets(2));
      await tester.pump(const Duration(seconds: 5)); // que se vayan las tarjetas flotantes, que tapan el botón
      await tester.tap(find.byKey(const Key('notice-clear')));
      await tester.pump();
      expect(center.count, 0);
      expect(find.byKey(const Key('notice-count')), findsNothing);
    });

    testWidgets('con las tarjetas puestas, holoToast ya no sale abajo', (tester) async {
      NoticeCenter.main = center;
      addTearDown(() => NoticeCenter.main = NoticeCenter());
      await host(tester);
      holoToast(tester.element(find.byType(NoticeBell)), 'No se pudo abrir la app');
      await tester.pump();
      expect(find.byType(SnackBar), findsNothing);
      expect(center.all.single.kind, NoticeKind.error);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}

