
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/chat_backend.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/login_page.dart';

import 'sections.dart';

Widget app(Widget home) => MaterialApp(theme: buildTheme(), home: home);

/// Deja pasar el tiempo real (las pruebas de pantalla corren en un reloj falso: las esperas del controlador, no).
Future<void> settle(WidgetTester tester, [int ms = 80]) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
}

void main() {
  group('acceso', () {
    testWidgets('pide correo y contraseña si están vacíos', (tester) async {
      var calls = 0;
      await tester.pumpWidget(app(LoginPage(onSignIn: (e, p) async => calls++)));
      await tester.tap(find.byKey(const Key('login-button')));
      await tester.pump();
      expect(find.text('Escribe tu correo y tu contraseña.'), findsOneWidget);
      expect(calls, 0);
    });

    testWidgets('entra con lo escrito y enseña el error en español si falla', (tester) async {
      final seen = <(String, String)>[];
      await tester.pumpWidget(app(LoginPage(onSignIn: (email, password) async {
        seen.add((email, password));
        throw const ChatException('Correo o contraseña incorrectos.', code: 'invalid_credentials');
      })));
      await tester.enterText(find.byKey(const Key('email')), 'yo@correo.com');
      await tester.enterText(find.byKey(const Key('password')), 'secreta');
      await tester.tap(find.byKey(const Key('login-button')));
      await tester.pump();
      await tester.pump();
      expect(seen, [('yo@correo.com', 'secreta')]);
      expect(find.byKey(const Key('login-error')), findsOneWidget);
      expect(find.text('Correo o contraseña incorrectos.'), findsOneWidget);
    });

    testWidgets('la contraseña va oculta y se puede mostrar', (tester) async {
      await tester.pumpWidget(app(LoginPage(onSignIn: (e, p) async {})));
      bool hidden() => tester.widget<TextField>(find.byKey(const Key('password'))).obscureText;
      expect(hidden(), isTrue);
      await tester.tap(findIcon(Icons.visibility_outlined));
      await tester.pump();
      expect(hidden(), isFalse);
    });
  });

}
