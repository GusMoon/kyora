import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/ui/mobile_shell.dart';
import 'package:kyora_mobile/KYORA/ui/widgets/pixel_glyph.dart';

/// La pantalla de pruebas en horizontal, del tamaño de un teléfono de verdad (2400 × 1080 a 2,75): 873 × 393 lógicos.
void useLandscape(WidgetTester tester, {Size size = const Size(873, 393)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Va a una sección como lo haría el dedo: vuelve al inicio (tocando «KYORA ECOSYSTEM») y toca la ficha `id` (`calendar`, `music`,
/// `server`, `chat`, `config`). `home` solo vuelve al inicio. Por compatibilidad, `settings` es `config` y `claude` es `chat`.
Future<void> goToSection(WidgetTester tester, String id) async {
  final brand = find.byKey(const Key('brand'));
  if (brand.evaluate().isNotEmpty) {
    await tester.tap(brand);
    await tester.pumpAndSettle();
  }
  if (id == 'home') return;
  final target = switch (id) {
    'settings' => 'config',
    'claude' => 'chat',
    'nube' => 'server',
    _ => id,
  };
  final card = find.byKey(Key('card-$target'));
  if (card.evaluate().isNotEmpty) await tester.tap(card);
  await tester.pumpAndSettle();
}

/// Desliza hacia arriba desde [from] (por defecto, la barra de apps): sale la cuadrícula de apps.
Future<void> swipeUp(WidgetTester tester, {Offset? from}) async {
  final start = from ?? tester.getCenter(find.byKey(const Key('app-dock')));
  await tester.dragFrom(start, const Offset(0, -260));
  await tester.pumpAndSettle();
}

/// Desliza a la izquierda desde [from] (por defecto, el centro de la barra de arriba): sale el panel de estado.
Future<void> swipeLeft(WidgetTester tester, {Offset? from}) async {
  final screen = tester.getRect(find.byKey(MobileShell.screenKey));
  final start = from ?? Offset(screen.center.dx + 200, screen.top + 30);
  await tester.dragFrom(start, const Offset(-320, 0));
  await tester.pumpAndSettle();
}

/// Con Config abierta, elige la pestaña [id] y espera a que se vea.
Future<void> openSettingsTile(WidgetTester tester, String id) async {
  final tile = find.byKey(Key('config-tab-$id'));
  if (tile.evaluate().isNotEmpty) {
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
  }
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

/// Con Config abierta, elige la pestaña de la cuenta y la desplaza hasta «Cerrar sesión».
Future<void> revealSignOut(WidgetTester tester) async {
  await openSettingsTile(tester, 'account');
  final button = find.byKey(const Key('settings-sign-out'));
  if (button.evaluate().isNotEmpty) {
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
  }
}

/// Busca un icono de la app (pintado con bloques: `LcdIcon`) por su `IconData`.
Finder findIcon(IconData icon) => find.byWidgetPredicate((w) => w is LcdIcon && w.icon == icon, description: 'LcdIcon $icon');

/// Pide «menos animaciones» (como en el teléfono): lo que se mueve en bucle se queda quieto y `pumpAndSettle` puede terminar.
void reduceMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// Abre la pantalla entera [id] que cuelga de Config (Contraseñas) o, si es `nube`, la sección Server. Espera a que termine de llegar.
Future<void> openFromSettings(WidgetTester tester, String id) async {
  if (id == 'nube') return goToSection(tester, 'server');
  await goToSection(tester, 'config');
  await tester.tap(find.byKey(Key('config-tab-$id')));
  await tester.pumpAndSettle();
  // las pantallas enteras (la bóveda) se abren con su botón
  final open = find.byKey(Key('config-open-$id'));
  if (open.evaluate().isNotEmpty) {
    await tester.tap(open);
    await tester.pumpAndSettle();
  }
}

/// Un toque que espera a descartar el doble toque antes de seguir.
Future<void> tapLater(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 20));
  await tester.pumpAndSettle();
}

/// Las fichas de sección que hay en el inicio (`calendar`, `music`…).
Set<String> homeCards(WidgetTester tester) => {
  for (final w in tester.widgetList(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('card-'))))
    (w.key! as ValueKey<String>).value.substring('card-'.length),
};

/// Las fichas de Config que hay (abre Config, las mira y vuelve al inicio).
Future<Set<String>> settingsTiles(WidgetTester tester) async {
  await goToSection(tester, 'config');
  const prefix = 'config-tab-';
  final ids = <String>{
    for (final w in tester.widgetList(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith(prefix))))
      (w.key! as ValueKey<String>).value.substring(prefix.length),
  };
  await goToSection(tester, 'home');
  return ids;
}
