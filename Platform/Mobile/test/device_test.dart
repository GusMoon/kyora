import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/util/pixel_art.dart';
import 'package:kyora_mobile/KYORA/ui/widgets/lcd_image.dart';
import 'package:kyora_mobile/KYORA/ui/widgets/pixel_glyph.dart';


void main() {
  group('los iconos', () {
    test('cada icono con nombre es un icono redondeado de Material, y glyphFor devuelve el mismo icono', () {
      expect(PixelGlyphs.home.icon, Icons.grid_view_rounded);
      expect(glyphFor(Icons.ac_unit), PixelGlyph(Icons.ac_unit));
    });

    testWidgets('LcdIcon pinta el icono de Material en una caja del tamaño pedido, y PixelIcon el del glifo', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: Center(child: Column(children: [LcdIcon(Icons.home_outlined, size: 30), PixelIcon(PixelGlyphs.task, size: 24)])))));
      expect(tester.getSize(find.byType(LcdIcon)), const Size(30, 30));
      expect(tester.widget<Icon>(find.descendant(of: find.byType(LcdIcon), matching: find.byType(Icon))).icon, Icons.home_outlined);
      expect(tester.widget<Icon>(find.descendant(of: find.byType(PixelIcon), matching: find.byType(Icon))).icon, PixelGlyphs.task.icon);
    });
  });

  group('las portadas', () {
    testWidgets('las portadas son pixel art: pocos cuadros grandes, que dependen de lo grande que se vea', (tester) async {
      final provider = MemoryImage(Uint8List(8));
      // una miniatura de 48 px se reduce al mínimo; una grande, a los cuadros de la portada
      expect(LcdImage(image: provider, mode: LcdImageMode.pixel, width: 48).effectiveResolution, LcdImage.minPixelResolution);
      expect(LcdImage(image: provider, mode: LcdImageMode.pixel, width: 300).effectiveResolution, LcdImage.coverResolution);
      expect(LcdImage(image: provider, mode: LcdImageMode.pixel, width: 160).effectiveResolution, 20);
      // cuadros de unos 8 px de pantalla como mínimo
      expect(300 / LcdImage.coverResolution, greaterThanOrEqualTo(8));
      // en dos tonos, la resolución dada
      expect(LcdImage(image: provider, resolution: 200, width: 48).effectiveResolution, 200);
    });
  });

  group('la paleta corta del pixel art', () {
    Uint8List gradient(int w, int h) {
      final out = Uint8List(w * h * 4);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final i = (y * w + x) * 4;
          out[i] = (x * 255 / (w - 1)).round();
          out[i + 1] = (y * 255 / (h - 1)).round();
          out[i + 2] = ((x + y) * 255 / (w + h - 2)).round();
          out[i + 3] = 255;
        }
      }
      return out;
    }

    test('un degradado de miles de tintes se queda en una paleta de pocos colores planos', () {
      final rgba = gradient(32, 32);
      final raw = PixelArt(32, 32, rgba).colors.length;
      final art = PixelArt(32, 32, quantize(rgba, 32, 32, k: 8));
      expect(raw, greaterThan(500));
      expect(art.colors.length, lessThanOrEqualTo(8));
      expect(art.colors.length, greaterThan(3)); // sigue teniendo color: no se vuelve plano
    });

    test('es determinista: la misma imagen da siempre la misma paleta', () {
      final rgba = gradient(24, 24);
      expect(quantize(rgba, 24, 24), quantize(rgba, 24, 24));
    });

    test('los colores de la paleta salen de la propia imagen: una imagen de dos colores vuelve con esos dos', () {
      final rgba = Uint8List(16 * 16 * 4);
      for (var i = 0; i < 16 * 16; i++) {
        final left = i % 16 < 8;
        rgba[i * 4] = left ? 214 : 27;
        rgba[i * 4 + 1] = left ? 40 : 58;
        rgba[i * 4 + 2] = left ? 40 : 107;
        rgba[i * 4 + 3] = 255;
      }
      expect(PixelArt(16, 16, quantize(rgba, 16, 16)).colors, {0xFFD62828, 0xFF1B3A6B});
    });

    test('lo transparente se pone sobre el fondo', () {
      final rgba = Uint8List(4 * 4 * 4); // todo transparente
      expect(PixelArt(4, 4, quantize(rgba, 4, 4, background: 0xFF102030)).colors, {0xFF102030});
    });
  });

  group('las imágenes en dos tonos', () {
    test('el difuminado solo deja la tinta y el fondo', () {
      const ink = Color(0xFF121C11);
      const screen = Color(0xFFA9B59C);
      // un degradado de negro a blanco, de 16 píxeles
      final rgba = Uint8List(16 * 4 * 4);
      for (var y = 0; y < 4; y++) {
        for (var x = 0; x < 16; x++) {
          final i = (y * 16 + x) * 4;
          rgba[i] = rgba[i + 1] = rgba[i + 2] = (x * 17).clamp(0, 255);
          rgba[i + 3] = 255;
        }
      }
      final out = LcdImage.dither(rgba, 16, 4, ink, screen);
      final colors = <int>{};
      for (var i = 0; i < out.length; i += 4) {
        colors.add(out[i] << 16 | out[i + 1] << 8 | out[i + 2]);
      }
      expect(colors, {0x121C11, 0xA9B59C});
      // lo negro, todo tinta; lo blanco, todo fondo
      expect(out[0], 0x12);
      expect(out[(15) * 4], 0xA9);
    });
  });

}
