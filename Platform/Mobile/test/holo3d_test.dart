import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/ui/holo/holo3d.dart';
import 'package:kyora_mobile/KYORA/ui/holo/holo_floor.dart';

void main() {
  group('el 3D del holograma (el del escritorio)', () {
    test('sin giro, un punto sale donde está (con la y hacia arriba)', () {
      expect(project3((1, 2, 0), 10, const Offset(100, 100), 0, 0), const Offset(110, 80));
    });

    test('girar 90° lleva el eje x al fondo', () {
      final (x, y, _) = rotate3((1, 0, 0), 90, 0);
      expect(x, closeTo(0, 1e-9));
      expect(y, closeTo(0, 1e-9));
    });

    test('encajar deja todos los puntos dentro del hueco, gire como gire', () {
      final pts = boxCorners(-1, 0, -1, 2, 3, 2).values.toList();
      const size = Size(300, 200);
      for (var yaw = 0.0; yaw < 360; yaw += 30) {
        final (:scale, :origin) = fit3(pts, size, yaw, 14, pad: 8);
        for (final p in pts) {
          final o = project3(p, scale, origin, yaw, 14);
          expect(o.dx, inInclusiveRange(7.9, 292.1));
          expect(o.dy, inInclusiveRange(7.9, 192.1));
        }
      }
    });

    test('una caja enseña 3 caras desde arriba y en diagonal, y la tapa es una de ellas', () {
      final faces = visibleFaces(35, 20);
      expect(faces, hasLength(3));
      expect(faces, contains('top'));
    });

    test('la envolvente de un cuadrado y sus puntos de dentro', () {
      final h = hull(const [Offset(0, 0), Offset(10, 0), Offset(10, 10), Offset(0, 10), Offset(5, 5)]);
      expect(h, hasLength(4));
      expect(insideConvex(h, const Offset(5, 5)), isTrue);
      expect(insideConvex(h, const Offset(15, 5)), isFalse);
    });
  });

  group('el suelo', () {
    test('las filas se juntan hacia el horizonte y las de los lados van al punto de fuga', () {
      const size = Size(400, 300);
      final lines = HoloFloorPainter.gridLines(size);
      expect(lines, hasLength(HoloFloorPainter.rows + 2 * HoloFloorPainter.sides + 1));
      final rows = lines.take(HoloFloorPainter.rows).map((l) => l.$1.dy).toList();
      for (var i = 1; i < rows.length; i++) {
        expect(rows[i], lessThan(rows[i - 1]), reason: 'cada fila, más arriba');
      }
      // los huecos se encogen hacia el fondo
      expect(rows[0] - rows[1], greaterThan(rows[rows.length - 2] - rows[rows.length - 1]));
      expect(rows.first, closeTo(size.height, 0.01));
      expect(rows.last, greaterThan(size.height * 0.42));
    });
  });
}
