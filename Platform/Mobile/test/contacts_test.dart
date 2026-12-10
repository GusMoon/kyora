import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/data/contact_links.dart';
import 'package:kyora_mobile/data/contacts_source.dart';
import 'package:kyora_mobile/data/contacts_store.dart';
import 'package:kyora_mobile/models/presence.dart';
import 'package:kyora_mobile/models/profile.dart';
import 'package:kyora_mobile/state/claude_controller.dart';
import 'package:kyora_mobile/state/contacts_controller.dart';
import 'package:kyora_mobile/theme.dart';
import 'package:kyora_mobile/ui/chat/chat_section.dart';
import 'package:kyora_mobile/ui/settings_rows.dart';

import 'fake_backend.dart';
import 'sections.dart';

PresenceEntry user(String id, String name, {bool online = false, bool me = false}) =>
    PresenceEntry(id: id, username: name, role: Role.intern, verified: true, online: online, me: me);

const ana = Contact(id: 'c1', name: 'Ana Ruiz', phones: ['55 1234 5678']);
const beto = Contact(id: 'c2', name: 'Beto', phones: ['+1 415 555 0100', '044 55 8765 4321']);
const mama = Contact(id: 'c3', name: 'Mamá', phones: ['5511112222']);
const zoe = Contact(id: 'c4', name: 'Zoe', phones: ['5599990000']);

void main() {
  group('el número para WhatsApp', () {
    test('a los nacionales se les pone el prefijo del país', () {
      expect(whatsappNumber('55 1234 5678'), '525512345678');
      expect(whatsappNumber('(55) 1234-5678', countryCode: '+52'), '525512345678');
      expect(whatsappNumber('612 345 678', countryCode: '34'), '34612345678');
    });

    test('los que ya llevan país («+», «00» o más de 10 cifras) no se tocan', () {
      expect(whatsappNumber('+1 415 555 0100'), '14155550100');
      expect(whatsappNumber('0034 612 345 678'), '34612345678');
      expect(whatsappNumber('52 55 1234 5678'), '525512345678');
    });

    test('los formatos viejos de México y el 0 de larga distancia se limpian', () {
      expect(whatsappNumber('044 55 8765 4321'), '525587654321');
      expect(whatsappNumber('01 55 8765 4321'), '525587654321');
      expect(whatsappNumber('07911 123456', countryCode: '44'), '447911123456');
    });

    test('vacío no da número y un prefijo raro vuelve al de México', () {
      expect(whatsappNumber('sin número'), '');
      expect(cleanCountryCode(''), '52');
      expect(cleanCountryCode('123456'), '52');
      expect(cleanCountryCode('+ 1'), '1');
    });
  });

  group('quién es usuario de Kyora', () {
    test('el nombre casa entero, por una palabra o todo junto, sin acentos', () {
      expect(nameMatches('Mamá', 'mama'), isTrue);
      expect(nameMatches('Ana Ruiz', 'ana'), isTrue);
      expect(nameMatches('Ana Ruiz', 'AnaRuiz'), isTrue);
      expect(nameMatches('Anabel', 'ana'), isFalse);
      expect(nameMatches('Al', 'al'), isFalse); // demasiado corto para adivinar
    });

    test('solo se sugiere cuando no hay duda', () {
      final users = [user('u1', 'ana'), user('u2', 'mama')];
      expect(autoLinks([ana, mama, zoe], users), {'c1': 'u1', 'c3': 'u2'});
      const otraAna = Contact(id: 'c9', name: 'Ana López', phones: ['1']);
      expect(autoLinks([ana, otraAna, mama], users), {'c3': 'u2'});
    });
  });

  group('el controlador', () {
    late FakeContactsSource source;
    late MemoryContactsStore store;
    late ContactsController c;
    var users = <PresenceEntry>[];

    setUp(() {
      source = FakeContactsSource([zoe, beto, ana, mama]);
      store = MemoryContactsStore();
      users = [user('me', 'mama', me: true), user('u1', 'ana', online: true), user('u3', 'carlos')];
      c = ContactsController(source, store: store, presence: () async => users);
    });

    tearDown(() => c.dispose());

    test('con permiso lee la agenda: los que tienen Kyora primero y luego de la A a la Z', () async {
      await c.start();
      await c.refreshUsers();
      expect(c.status, ContactsStatus.ready);
      expect([for (final e in c.entries) e.contact.name], ['Ana Ruiz', 'Beto', 'Mamá', 'Zoe']);
      final first = c.entries.first;
      expect(first.withApp, isTrue);
      expect(first.online, isTrue);
      expect(first.auto, isTrue);
      expect(c.withAppCount, 1);
      // tu propia cuenta no cuenta: «Mamá» no se enlaza con «mama» porque es la tuya
      expect(c.entries.firstWhere((e) => e.contact.id == 'c3').withApp, isFalse);
    });

    test('sin permiso espera; al darlo, lee', () async {
      source.granted = false;
      await c.start();
      expect(c.status, ContactsStatus.denied);
      await c.grant();
      expect(source.requests, 1);
      expect(c.status, ContactsStatus.ready);
    });

    test('un fallo al leer se explica', () async {
      source.failing = true;
      await c.start();
      expect(c.status, ContactsStatus.failed);
      expect(c.error, contains('No se pudieron'));
    });

    test('busca por nombre o por número', () async {
      await c.start();
      c.search('beto');
      expect([for (final e in c.entries) e.contact.id], ['c2']);
      c.search('8765');
      expect([for (final e in c.entries) e.contact.id], ['c2']);
      c.search('');
      expect(c.entries, hasLength(4));
    });

    test('enlazar a mano, decir que no es usuario y volver a la sugerencia se recuerda', () async {
      await c.start();
      await c.refreshUsers();
      await c.link(zoe, users[2]);
      expect([for (final e in c.entries.take(2)) e.contact.id], ['c1', 'c4']); // Ana (por el nombre) y Zoe (a mano) con app
      expect(store.prefs.links, {'c4': 'u3'});
      await c.markNotUser(ana);
      expect(c.entries.firstWhere((e) => e.contact.id == 'c1').withApp, isFalse);
      await c.forget(ana);
      expect(c.entries.firstWhere((e) => e.contact.id == 'c1').withApp, isTrue);

      final again = ContactsController(source, store: store, presence: () async => users);
      addTearDown(again.dispose);
      await again.start();
      await again.refreshUsers();
      expect(again.entries.firstWhere((e) => e.contact.id == 'c4').user?.username, 'carlos');
    });

    test('WhatsApp va con el prefijo del país guardado; llamar abre el marcador', () async {
      await c.start();
      expect(await c.whatsapp(ana), isTrue);
      await c.whatsapp(beto, beto.phones[1]);
      await c.setCountryCode('+34');
      await c.whatsapp(mama);
      expect(source.chats, ['525512345678', '525587654321', '345511112222']);
      expect(store.prefs.countryCode, '34');
      await c.call('55 1234 5678');
      expect(source.calls, ['5512345678']);
    });

    test('sin conexión para saber quién tiene Kyora, la agenda funciona igual', () async {
      final offline = ContactsController(source, presence: () async => throw Exception('sin red'));
      addTearDown(offline.dispose);
      await offline.start();
      await offline.refreshUsers();
      expect(offline.status, ContactsStatus.ready);
      expect(offline.withAppCount, 0);
    });
  });

  group('la pestaña Contactos del Chat', () {
    late FakeContactsSource source;
    late ContactsController contacts;
    late ClaudeController claude;

    Future<void> open(WidgetTester tester, {bool granted = true}) async {
      useLandscape(tester);
      reduceMotion(tester);
      source = FakeContactsSource([zoe, beto, ana, mama], granted: granted);
      contacts = ContactsController(source, presence: () async => [user('u1', 'ana', online: true), user('u2', 'zoe')]);
      claude = ClaudeController(FakeBackend(), MemoryClaudeStore(), settle: Duration.zero);
      addTearDown(contacts.dispose);
      addTearDown(claude.dispose);
      await tester.runAsync(claude.start);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: Center(child: SizedBox(width: 873, height: 273, child: ChatSection(controller: claude, contacts: contacts)))),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> toContacts(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('chat-tab-contacts')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
    }

    testWidgets('las pestañas Trabajo y Contactos: Trabajo es lo de siempre', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('chat-tabs')), findsOneWidget);
      expect(find.byKey(const Key('chat-thread-all')), findsOneWidget);
      await toContacts(tester);
      expect(find.byKey(const Key('contacts-pane')), findsOneWidget);
      expect(find.byKey(const Key('chat-thread-all')), findsNothing);
      await tester.tap(find.byKey(const Key('chat-tab-work')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat-thread-all')), findsOneWidget);
    });

    testWidgets('sin el controlador de contactos no hay pestañas', (tester) async {
      useLandscape(tester);
      final claude = ClaudeController(FakeBackend(), MemoryClaudeStore(), settle: Duration.zero);
      addTearDown(claude.dispose);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: ChatSection(controller: claude))));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat-tabs')), findsNothing);
    });

    testWidgets('los de Kyora van primero con «CON APP» y su punto; tocar abre WhatsApp', (tester) async {
      await open(tester);
      await toContacts(tester);
      expect(find.byKey(const Key('contacts-list')), findsOneWidget);
      expect(find.byKey(const Key('contact-app-c1')), findsOneWidget);
      expect(find.byKey(const Key('contact-online-c1')), findsOneWidget);
      expect(find.byKey(const Key('contact-offline-c4')), findsOneWidget);
      expect(find.byKey(const Key('contact-app-c2')), findsNothing);
      final top = tester.getTopLeft(find.byKey(const Key('contact-row-c1'))).dy;
      final zoeTop = tester.getTopLeft(find.byKey(const Key('contact-row-c4'))).dy;
      final betoTop = tester.getTopLeft(find.byKey(const Key('contact-row-c2'))).dy;
      expect(top < betoTop && zoeTop < betoTop, isTrue);
      expect(find.text('2 CON APP'), findsOneWidget);

      await tester.tap(find.byKey(const Key('contact-row-c2')));
      await tester.pumpAndSettle();
      expect(source.chats, ['14155550100']);
      await tester.tap(find.byKey(const Key('contact-call-c3')));
      await tester.pumpAndSettle();
      expect(source.calls, ['5511112222']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('la búsqueda filtra la lista', (tester) async {
      await open(tester);
      await toContacts(tester);
      await tester.enterText(find.byKey(const Key('contacts-search')), 'zoe');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('contact-row-c4')), findsOneWidget);
      expect(find.byKey(const Key('contact-row-c1')), findsNothing);
      await tester.enterText(find.byKey(const Key('contacts-search')), 'nadie');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('contacts-empty')), findsOneWidget);
    });

    testWidgets('mantener: «Es usuario de Kyora…» lo enlaza a mano', (tester) async {
      await open(tester);
      await toContacts(tester);
      await tester.longPress(find.byKey(const Key('contact-row-c2')));
      await tester.pumpAndSettle();
      expect(find.text('WhatsApp · 044 55 8765 4321'), findsOneWidget);
      await tester.tap(find.text('Es usuario de Kyora…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('zoe').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('contact-app-c2')), findsOneWidget);
    });

    testWidgets('sin permiso pide darlo', (tester) async {
      await open(tester, granted: false);
      await toContacts(tester);
      expect(find.byKey(const Key('contacts-denied')), findsOneWidget);
      await tester.tap(find.byKey(const Key('contacts-denied-action')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect(source.requests, 1);
      expect(find.byKey(const Key('contacts-list')), findsOneWidget);
    });
  });

  testWidgets('Config: el prefijo del país se cambia, se valida y vuelve a México', (tester) async {
    final store = MemoryContactsStore();
    final contacts = ContactsController(FakeContactsSource(const []), store: store);
    addTearDown(contacts.dispose);
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: CountryCodeRow(contacts: contacts)))));
    await tester.enterText(find.byKey(const Key('settings-country-code-field')), 'abc');
    await tester.tap(find.byKey(const Key('settings-country-code-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Escribe el prefijo'), findsOneWidget);
    expect(contacts.countryCode, '52');
    await tester.enterText(find.byKey(const Key('settings-country-code-field')), '+1');
    await tester.tap(find.byKey(const Key('settings-country-code-save')));
    await tester.pumpAndSettle();
    expect(contacts.countryCode, '1');
    expect(store.prefs.countryCode, '1');
    await tester.tap(find.byKey(const Key('settings-country-code-reset')));
    await tester.pumpAndSettle();
    expect(contacts.countryCode, '52');
  });
}
