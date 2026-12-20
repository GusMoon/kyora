import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/util/app_command.dart';

import 'fake_apps.dart' show app;

/// Los **comandos de voz**: entender «abre WhatsApp» y abrir esa app.
void main() {
  final apps = [
    app('com.whatsapp', 'WhatsApp'),
    app('com.spotify.music', 'Spotify'),
    app('com.google.android.apps.maps', 'Google Maps'),
    app('com.android.camera', 'Cámara'),
    app('com.instagram.android', 'Instagram'),
  ];

  String? open(List<String> said) => matchAppCommand(said, apps)?.app.package;

  group('entender el comando', () {
    test('lo que se quiere abrir: sin el nombre de Mobile, el verbo, los artículos ni «por favor»', () {
      expect(commandTarget('Abre WhatsApp'), 'whatsapp');
      expect(commandTarget('Oye Kira, ábreme la aplicación de Spotify, por favor'), 'spotify');
      expect(commandTarget('abrir el Instagram'), 'instagram');
      expect(commandTarget('Cámara'), 'camara');
      expect(commandTarget('abre'), '');
    });

    test('abre la app que se pide, aunque se diga distinto o el reconocedor la escriba separada', () {
      expect(open(['abre WhatsApp']), 'com.whatsapp');
      expect(open(['abre whats app']), 'com.whatsapp');
      expect(open(['ábreme la aplicación de Spotify']), 'com.spotify.music');
      expect(open(['abre maps']), 'com.google.android.apps.maps');
      expect(open(['abre la camara']), 'com.android.camera');
      expect(open(['abre instagran']), 'com.instagram.android'); // una letra mal entendida
    });

    test('mira todas las alternativas del reconocedor', () {
      expect(open(['abre el sapo tifi', 'abre spotify']), 'com.spotify.music');
    });

    test('si nada se parece lo bastante, no abre nada', () {
      expect(open(['abre el banco']), isNull);
      expect(open(['']), isNull);
      expect(open(const []), isNull);
    });
  });

}
