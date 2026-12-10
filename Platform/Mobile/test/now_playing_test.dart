import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/models/track.dart';
import 'package:kyora_mobile/state/now_playing_backdrop.dart';
import 'package:kyora_mobile/state/player_controller.dart';
import 'package:kyora_mobile/util/cover_tint.dart';

import 'fake_engine.dart';
import 'music_test.dart' show FakeMusicBackend;

/// El fondo y los colores de toda la app mientras suena algo: su portada (nítida, con líneas y oscurecida) y su color; al pausar o parar, lo de siempre.
void main() {
  late FakeMusicBackend backend;
  late FakeEngine engine;
  late PlayerController player;
  late NowPlayingBackdrop nowPlaying;
  late List<Track> tracks;

  setUp(() {
    backend = FakeMusicBackend();
    engine = FakeEngine();
    player = PlayerController(backend, engine, noteAfter: Duration.zero);
    nowPlaying = NowPlayingBackdrop();
    // «a» trae portada de internet; «b» no
    backend
      ..add('a', cover: 'https://img.test/a.jpg')
      ..add('b');
    tracks = List.of(backend.tracks); // b, a
  });

  tearDown(() {
    nowPlaying.dispose();
    player.dispose();
  });

  group('lo que se sabe de lo que suena', () {
    test('sin reproductor o sin nada sonando no hay portada', () async {
      expect(nowPlaying.source, isNull);
      nowPlaying.attach(player);
      await pumpEventQueue();
      expect(nowPlaying.source, isNull);
    });

    test('al sonar una canción con portada, la tiene; al pausar, la suelta; al reanudar, vuelve', () async {
      nowPlaying.attach(player);
      var notified = 0;
      nowPlaying.addListener(() => notified++);
      await player.play(tracks[1], tracks); // «a»
      await pumpEventQueue();
      expect(nowPlaying.source, (file: null, url: 'https://img.test/a.jpg'));
      expect(notified, 1);
      await player.toggle(); // pausa
      await pumpEventQueue();
      expect(nowPlaying.source, isNull);
      await player.toggle(); // sigue
      await pumpEventQueue();
      expect(nowPlaying.source?.url, 'https://img.test/a.jpg');
    });

    test('el color de la app es el de la portada mientras suena: pausar o parar devuelven el original', () async {
      CoverTints.set('https://img.test/a.jpg', const Color(0xFF22DD66));
      addTearDown(CoverTints.clear);
      nowPlaying.attach(player);
      expect(nowPlaying.accent, isNull);
      await player.play(tracks[1], tracks); // «a»
      await pumpEventQueue();
      expect(nowPlaying.accent, const Color(0xFF22DD66));
      var notified = 0;
      nowPlaying.addListener(() => notified++);
      await player.toggle();
      await pumpEventQueue();
      expect((nowPlaying.accent, notified), (null, 1));
      await player.toggle();
      await pumpEventQueue();
      expect(nowPlaying.accent, const Color(0xFF22DD66));
      await player.stop();
      await pumpEventQueue();
      expect(nowPlaying.accent, isNull);
    });

    test('si el color de la portada se conoce después (al terminar de leerla), avisa', () async {
      addTearDown(CoverTints.clear);
      nowPlaying.attach(player);
      await player.play(tracks[1], tracks);
      await pumpEventQueue();
      expect(nowPlaying.accent, isNull); // aún no se sabe
      var notified = 0;
      nowPlaying.addListener(() => notified++);
      CoverTints.set('https://img.test/a.jpg', const Color(0xFFFF8A3D));
      expect(nowPlaying.accent, const Color(0xFFFF8A3D));
      expect(notified, 1);
    });

    test('una canción sin portada no cambia el fondo', () async {
      nowPlaying.attach(player);
      await player.play(tracks[0], tracks); // «b», sin portada
      await pumpEventQueue();
      expect(player.playing, isTrue);
      expect(nowPlaying.source, isNull);
    });

    test('si se suelta el reproductor (cerrar sesión), el fondo vuelve a lo normal', () async {
      nowPlaying.attach(player);
      await player.play(tracks[1], tracks);
      await pumpEventQueue();
      expect(nowPlaying.source, isNotNull);
      nowPlaying.attach(null);
      await pumpEventQueue();
      expect(nowPlaying.source, isNull);
    });

    test('al pasar a otra canción con otra portada, cambia', () async {
      backend.add('c', cover: 'https://img.test/c.jpg');
      final all = List.of(backend.tracks); // c, b, a
      nowPlaying.attach(player);
      await player.play(all[2], all); // «a»
      await pumpEventQueue();
      expect(nowPlaying.source?.url, 'https://img.test/a.jpg');
      engine.emitIndex(0); // «c»
      await pumpEventQueue();
      expect(nowPlaying.source?.url, 'https://img.test/c.jpg');
    });
  });

}
