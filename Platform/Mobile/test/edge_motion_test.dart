import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/ui/widgets/edge_motion.dart';

void main() {
  group('el cambio de pantalla: los componentes se van a sus bordes', () {
    const screen = Size(800, 400);

    test('cada componente va hacia el borde más cercano y lo recorre hasta salir del todo', () {
      // a la izquierda: sale por la izquierda (su borde derecho llega al 0)
      expect(PaneMotion.travelOf(const Rect.fromLTWH(40, 150, 100, 100), screen), const Offset(-140, 0));
      // a la derecha: por la derecha
      expect(PaneMotion.travelOf(const Rect.fromLTWH(660, 150, 100, 100), screen), const Offset(140, 0));
      // arriba en el centro: por arriba
      expect(PaneMotion.travelOf(const Rect.fromLTWH(350, 0, 100, 60), screen), const Offset(0, -60));
      // abajo en el centro: por abajo
      expect(PaneMotion.travelOf(const Rect.fromLTWH(350, 340, 100, 60), screen), const Offset(0, 60));
    });

    test('al entrar, nada llega hasta que se despeja la otra pantalla; los del centro, los últimos', () {
      expect(PaneMotion.progressOf(PaneMotion.enterStart, 0, entering: true), 0);
      expect(PaneMotion.progressOf(1, 1, entering: true), 1);
      final edge = PaneMotion.progressOf(0.7, 0, entering: true);
      final middle = PaneMotion.progressOf(0.7, 1, entering: true);
      expect(edge, greaterThan(middle));
    });

    test('al irse, empiezan enseguida y a 0 ya no queda nada', () {
      expect(PaneMotion.progressOf(0.9, 0, entering: false), greaterThan(0.8));
      expect(PaneMotion.progressOf(0, 0, entering: false), 0);
    });

    test('lo cerca del centro: 1 en medio, 0 en el borde', () {
      expect(PaneMotion.centrality(const Offset(400, 200), screen), 1);
      expect(PaneMotion.centrality(const Offset(0, 200), screen), 0);
    });

    test('el holograma parpadea al encenderse y queda fijo al final', () {
      expect(HoloMaterialize.flickerOf(1), 1);
      expect(HoloMaterialize.flickerOf(0), 0);
      final mid = HoloMaterialize.flickerOf(0.5);
      expect(mid, inExclusiveRange(0, 1));
    });
  });
}
