import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/theme.dart' show cyberStyle;
import 'package:kyora_chat/ui/section_host.dart';
import 'package:kyora_chat/ui/widgets/pixel_glyph.dart';

/// Hace **zoom** con dos dedos (se separan, como para «agrandar») alrededor de [center]: salen las **apps del teléfono** (la rueda con
/// CyberKyora, la esfera si no). Se espera a que termine de salir.
Future<void> zoomOut(WidgetTester tester, {Offset? center, double from = 40, double to = 140}) async {
  final c = center ?? tester.getRect(find.byKey(SectionHost.screenKey)).center;
  final a = await tester.startGesture(c - Offset(from, 0));
  final b = await tester.startGesture(c + Offset(from, 0));
  const steps = 12;
  for (var i = 1; i <= steps; i++) {
    final d = from + (to - from) * i / steps;
    await a.moveTo(c - Offset(d, 0));
    await b.moveTo(c + Offset(d, 0));
    await tester.pump(const Duration(milliseconds: 8));
  }
  await a.up();
  await b.up();
  await tester.pump(const Duration(milliseconds: 500)); // se materializa
}

/// Deja **dos dedos quietos** alrededor de [center] el tiempo justo: sale el **comando de voz**.
Future<void> holdTwoFingers(WidgetTester tester, {Offset? center}) async {
  final c = center ?? tester.getRect(find.byKey(SectionHost.screenKey)).center;
  final a = await tester.startGesture(c - const Offset(60, 0));
  final b = await tester.startGesture(c + const Offset(60, 0));
  await tester.pump(const Duration(milliseconds: 500));
  await a.up();
  await b.up();
  await tester.pump();
}

/// Pellizca con dos dedos (se juntan, como para «minimizar») alrededor de [center]: sale el **anillo de funciones**. Se espera a que termine
/// de salir.
Future<void> pinch(WidgetTester tester, {Offset? center, double from = 110, double to = 30}) async {
  final c = center ?? tester.getRect(find.byKey(SectionHost.screenKey)).center;
  final a = await tester.startGesture(c - Offset(from, 0));
  final b = await tester.startGesture(c + Offset(from, 0));
  const steps = 12;
  for (var i = 1; i <= steps; i++) {
    final d = from + (to - from) * i / steps;
    await a.moveTo(c - Offset(d, 0));
    await b.moveTo(c + Offset(d, 0));
    await tester.pump(const Duration(milliseconds: 8));
  }
  await a.up();
  await b.up();
  await tester.pump(const Duration(milliseconds: 500)); // se materializa
}

/// Va a otra sección como lo haría el dedo: pellizca (sale el anillo de funciones), toca la opción `id` (`home`, `chat`, `music`, `tasks`,
/// `settings`…) y espera a que termine la animación.
Future<void> goToSection(WidgetTester tester, String id, {Offset? from}) async {
  await pinch(tester, center: from);
  // CyberKyora: las funciones van en el mosaico (y llegan con el holograma)
  if (cyberStyle) await tester.pumpAndSettle();
  final option = find.byKey(Key(cyberStyle ? 'mosaic-$id' : 'ring-$id'));
  if (option.evaluate().isNotEmpty) await tester.tapAt(tester.getCenter(option));
  await tester.pumpAndSettle();
}

/// Las funciones que ofrece el anillo: lo abre con un pellizco, mira cuáles salen y lo cierra con «atrás».
Future<Set<String>> menuOptions(WidgetTester tester) async {
  await pinch(tester);
  final ids = <String>{
    for (final widget in tester.widgetList(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('ring-'))))
      (widget.key! as ValueKey<String>).value.substring('ring-'.length),
  }..removeWhere((id) => id == 'front' || id.startsWith('slot-'));
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  return ids;
}

/// Con la página de Configuración abierta, expande la ficha [id] del mosaico y espera a que acabe de moverse.
Future<void> openSettingsTile(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(Key('mosaic-tile-$id')));
  await tester.pumpAndSettle();
}

/// Con Configuración abierta, expande la ficha de la cuenta: ahí está «Cerrar sesión».
Future<void> revealSignOut(WidgetTester tester) => openSettingsTile(tester, 'account');

/// Busca un icono de la app (pintado con bloques: `LcdIcon`) por su `IconData`.
Finder findIcon(IconData icon) => find.byWidgetPredicate((w) => w is LcdIcon && w.icon == icon, description: 'LcdIcon $icon');

/// Pide «menos animaciones» (como en el teléfono): la cinta del modo visitante se queda quieta y `pumpAndSettle` puede terminar.
void reduceMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// Abre Configuración desde el anillo de funciones y toca la ficha [id] que abre **una pantalla entera** (Nube, Contraseñas, Mejoras: ya no están
/// en el menú circular, viven en Configuración). Espera a que la pantalla termine de llegar.
Future<void> openFromSettings(WidgetTester tester, String id) async {
  await goToSection(tester, 'settings');
  await tester.tap(find.byKey(Key(cyberStyle ? 'cyber-cfg-$id' : 'mosaic-tile-$id')));
  await tester.pumpAndSettle();
}

/// Las fichas de Configuración que hay (la abre desde el anillo de funciones y la cierra con «atrás»).
Future<Set<String>> settingsTiles(WidgetTester tester) async {
  await goToSection(tester, 'settings');
  final prefix = cyberStyle ? 'cyber-cfg-' : 'mosaic-tile-';
  final ids = <String>{
    for (final w in tester.widgetList(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith(prefix))))
      (w.key! as ValueKey<String>).value.substring(prefix.length),
  };
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  return ids;
}

/// En el calendario (que escucha el doble toque en toda la pantalla), un toque simple espera a descartar el doble: toca y deja pasar ese
/// rato antes de seguir.
Future<void> tapLater(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 20));
  await tester.pumpAndSettle();
}

/// Doble toque en la lista del calendario (abre el panel de crear).
Future<void> doubleTapList(WidgetTester tester, {Offset? at}) async {
  final point = at ?? tester.getCenter(find.byKey(const Key('cal-list')));
  await tester.tapAt(point);
  await tester.pump(const Duration(milliseconds: 60));
  await tester.tapAt(point);
  await tester.pumpAndSettle();
}
