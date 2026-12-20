import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/audio_engine.dart';
import 'package:kyora_mobile/KYORA/data/chat_backend.dart';
import 'package:kyora_mobile/KYORA/models/track.dart';
import 'package:kyora_mobile/KYORA/state/player_controller.dart';
import 'package:kyora_mobile/KYORA/util/format.dart';

import 'fake_engine.dart';
import 'music_test.dart' show FakeMusicBackend;

void main() {
  late FakeMusicBackend backend;
  late FakeEngine engine;
  late DateTime now;
  late PlayerController player;
  late List<Track> tracks;

  setUp(() {
    backend = FakeMusicBackend();
    engine = FakeEngine();
    now = DateTime.utc(2026, 11, 1, 10);
    player = PlayerController(backend, engine, clock: () => now, noteAfter: Duration.zero);
    // la lista llega de la más nueva a la más antigua: c, b, a
    backend
      ..add('a', cover: 'https://img.test/a.jpg', playlist: 'Rock')
      ..add('b')
      ..add('c');
    tracks = List.of(backend.tracks);
  });

  tearDown(() => player.dispose());

  Future<void> settle() => pumpEventQueue();

  group('controlador', () {
    test('al tocar una canción carga toda la lista como cola, empieza por ella y suena', () async {
      await player.play(tracks[1], tracks);
      await settle();
      expect(backend.signed.single, tracks.map((t) => t.storagePath).toList());
      expect(engine.queue.map((q) => q.id), ['c', 'b', 'a']);
      expect(engine.startIndex, 1);
      expect(engine.queue.first.url, 'https://files.test/u/music/c/c.mp3?exp=86400'); // direcciones válidas 24 h
      expect(engine.queue.last.artUrl, 'https://img.test/a.jpg');
      expect(engine.queue.last.subtitle, 'Rock');
      expect(engine.calls, ['setQueue:1', 'play']);
      expect(player.current?.id, 'b');
      expect(player.playing, isTrue);
      expect(player.loading, isFalse);
      expect(player.error, isNull);
    });

    test('las direcciones firmadas se reutilizan y se piden de nuevo antes de caducar o si llega una canción nueva', () async {
      await player.play(tracks[0], tracks);
      await player.play(tracks[2], tracks);
      expect(backend.signed.length, 1);
      backend.add('d');
      final more = List.of(backend.tracks);
      await player.play(more[0], more);
      expect(backend.signed.length, 2); // hay una ruta que no estaba
      now = now.add(const Duration(hours: 23));
      await player.play(more[0], more);
      expect(backend.signed.length, 3); // a punto de caducar
    });

    test('lo que cuenta el motor se refleja: posición, duración y cambio de canción', () async {
      await player.play(tracks[0], tracks);
      await settle();
      expect(player.duration, const Duration(minutes: 3));
      engine.emitPosition(const Duration(seconds: 42));
      await settle();
      expect(player.position, const Duration(seconds: 42));
      engine.emitIndex(2); // pasó sola a la siguiente
      await settle();
      expect(player.current?.id, 'a');
      expect(player.position, Duration.zero);
    });

    test('el avance avisa por su propio canal: el reproductor no notifica a todos a cada tick (unas 5 veces por segundo)', () async {
      await player.play(tracks[0], tracks);
      await settle();
      var whole = 0, progress = 0;
      player.addListener(() => whole++);
      player.positionListenable.addListener(() => progress++);
      for (var i = 1; i <= 20; i++) {
        engine.emitPosition(Duration(milliseconds: 200 * i));
      }
      await settle();
      expect(progress, 20); // la barra de avance sí se entera de todos
      expect(whole, 0); // las listas, el anillo y el fondo no se reconstruyen por esto
      expect(player.position, const Duration(seconds: 4));
      // y lo demás sigue avisando a todos
      await player.toggle();
      await settle();
      expect(whole, greaterThan(0));
    });

    test('pausa y reanuda', () async {
      await player.play(tracks[0], tracks);
      await settle();
      await player.toggle();
      await settle();
      expect(player.playing, isFalse);
      await player.toggle();
      await settle();
      expect(player.playing, isTrue);
    });

    test('siguiente pasa a la siguiente de la cola', () async {
      await player.play(tracks[0], tracks);
      await settle();
      await player.next();
      await settle();
      expect(player.current?.id, 'b');
    });

    test('anterior: con la canción ya avanzada vuelve al principio; al principio va a la anterior; en la primera, reinicia', () async {
      await player.play(tracks[1], tracks);
      await settle();
      engine.emitPosition(const Duration(seconds: 20));
      await settle();
      await player.previous();
      expect(engine.seeks, [Duration.zero]);
      expect(player.current?.id, 'b');

      engine.emitPosition(const Duration(seconds: 1));
      await settle();
      await player.previous();
      await settle();
      expect(player.current?.id, 'c');

      engine.emitPosition(const Duration(seconds: 1));
      await settle();
      await player.previous(); // ya es la primera: no hay anterior
      expect(engine.seeks.last, Duration.zero);
      expect(player.current?.id, 'c');
    });

    test('adelantar y retroceder con la barra mueve el motor, sin pasarse de la duración', () async {
      await player.play(tracks[0], tracks);
      await settle();
      await player.seek(const Duration(seconds: 90));
      expect(engine.seeks.last, const Duration(seconds: 90));
      expect(player.position, const Duration(seconds: 90));
      await player.seek(const Duration(minutes: 10));
      expect(engine.seeks.last, const Duration(minutes: 3));
      await player.seek(const Duration(seconds: -5));
      expect(engine.seeks.last, Duration.zero);
    });

    test('el aleatorio se activa y desactiva, y se mantiene al tocar otra canción', () async {
      await player.play(tracks[0], tracks);
      await player.toggleShuffle();
      expect(player.shuffle, isTrue);
      expect(engine.shuffle, isTrue);
      await player.play(tracks[1], tracks);
      expect(engine.calls.last, 'play');
      expect(engine.calls, contains('shuffle:true'));
      expect(engine.calls.indexOf('shuffle:true'), lessThan(engine.calls.lastIndexOf('play')));
      await player.toggleShuffle();
      expect(player.shuffle, isFalse);
      expect(engine.shuffle, isFalse);
    });

    test('activar el aleatorio antes de tocar nada lo deja listo para cuando empiece', () async {
      await player.toggleShuffle();
      expect(engine.calls, isEmpty); // sin cola, no hay nada que mezclar todavía
      await player.play(tracks[0], tracks);
      expect(engine.shuffle, isTrue);
    });

    test('la velocidad (y el tono con ella) llega al motor, se acota entre 0,5× y 1,5× y no repite lo que ya está', () async {
      expect(player.rate, 1);
      await player.setRate(0.85);
      expect(player.rate, 0.85);
      expect(engine.rate, 0.85);
      await player.setRate(0.85);
      expect(engine.calls.where((c) => c.startsWith('rate:')), ['rate:0.85']); // sin llamadas de más
      await player.setRate(3);
      expect(player.rate, 1.5);
      await player.setRate(0.1);
      expect(player.rate, 0.5);
      expect(engine.rate, 0.5);
    });

    test('la velocidad se vuelve a poner al cargar otra cola y no se toca si es la normal', () async {
      await player.play(tracks[0], tracks);
      expect(engine.calls.where((c) => c.startsWith('rate:')), isEmpty); // 1×: no hace falta decirlo
      await player.setRate(1.25);
      engine.calls.clear();
      await player.play(tracks[1], tracks);
      expect(engine.calls, ['setQueue:1', 'rate:1.25', 'play']);
      await player.setRate(1);
      await player.play(tracks[2], tracks);
      expect(engine.calls.last, 'play');
      expect(engine.rate, 1);
    });

    test('el aleatorio del álbum activa el aleatorio y solo mezcla las canciones de ese álbum', () async {
      final album = [tracks[0], tracks[1]];
      await player.playAlbumShuffled(album);
      expect(player.shuffle, isTrue);
      expect(engine.shuffle, isTrue);
      expect(engine.queue.map((q) => q.id).toSet(), {'c', 'b'}); // la «a» no es de ese álbum
      expect(album.map((t) => t.id), contains(player.current?.id));
      expect(player.playing, isTrue);
      await player.playAlbumShuffled(const []); // sin canciones no hace nada
      expect(engine.queue, hasLength(2));
    });

    test('«parar» detiene el motor y vacía la cola (antes de borrar sus archivos)', () async {
      await player.play(tracks[0], tracks);
      await settle();
      await player.stop();
      expect(engine.calls.last, 'stop');
      expect(player.current, isNull);
      expect(player.queue, isEmpty);
      expect(player.playing, isFalse);
      expect(player.position, Duration.zero);
    });

    test('al terminar la cola se queda en pausa, lista para empezar otra vez', () async {
      await player.play(tracks[2], tracks);
      await settle();
      engine.emitStatus(EngineStatus.completed);
      await settle();
      expect(player.playing, isFalse);
      expect(engine.calls.last, 'pause');
    });

    test('un fallo del motor se enseña y deja de decir «cargando»', () async {
      await player.play(tracks[0], tracks);
      engine.emitError('No se pudo reproducir: revisa tu conexión.');
      await settle();
      expect(player.error, 'No se pudo reproducir: revisa tu conexión.');
      expect(player.loading, isFalse);
    });

    test('si Supabase no da las direcciones, lo dice y no toca el motor', () async {
      backend.signError = const ChatException('Sin conexión con Supabase', retryable: true, code: 'offline');
      await player.play(tracks[0], tracks);
      expect(player.error, 'Sin conexión con Supabase');
      expect(engine.calls, isEmpty);
      expect(player.loading, isFalse);
      backend.signError = null;
      await player.play(tracks[0], tracks);
      expect(player.error, isNull);
      expect(engine.calls, ['setQueue:0', 'play']);
    });

    test('una canción sin archivo en la nube se salta, y si es la tocada, da error', () async {
      final ghost = Track(id: 'x', title: 'X', fileName: 'x.mp3', storagePath: 'nada', sizeBytes: 1, createdAt: DateTime.utc(2026));
      final noFile = _MissingFiles(backend, {'nada'});
      final p = PlayerController(noFile, FakeEngine(), clock: () => now);
      addTearDown(p.dispose);
      await p.play(tracks[0], [ghost, ...tracks]);
      expect(p.queue.map((t) => t.id), ['c', 'b', 'a']);
      await p.play(ghost, [ghost, ...tracks]);
      expect(p.error, 'No se encontró el archivo de esa canción.');
    });

    test('al cerrarlo, el motor se libera', () async {
      final own = FakeEngine();
      PlayerController(backend, own).dispose();
      await settle();
      expect(own.disposed, isTrue);
    });
  });

  test('la hora se escribe como minutos:segundos', () {
    expect(clock(Duration.zero), '0:00');
    expect(clock(const Duration(seconds: 7)), '0:07');
    expect(clock(const Duration(minutes: 3, seconds: 42)), '3:42');
    expect(clock(const Duration(hours: 1, minutes: 2, seconds: 10)), '1:02:10');
    expect(clock(const Duration(seconds: -4)), '0:00');
  });

  group('controlador: repetir', () {
    test('cambia el motor en cada pulsación y se mantiene al cargar otra lista', () async {
      await player.play(tracks[0], tracks);
      expect(player.repeat, RepeatKind.off);
      await player.cycleRepeat();
      expect((player.repeat, engine.repeat), (RepeatKind.all, RepeatKind.all));
      await player.cycleRepeat();
      expect(engine.repeat, RepeatKind.one);
      await player.play(tracks[1], tracks);
      expect(engine.calls.last, 'play');
      expect(engine.calls.where((c) => c == 'repeat:one').length, 2); // al pulsar y al cargar la nueva lista
      await player.cycleRepeat();
      expect((player.repeat, engine.repeat), (RepeatKind.off, RepeatKind.off));
    });

    test('sin nada cargado solo se recuerda', () async {
      await player.cycleRepeat();
      expect(player.repeat, RepeatKind.all);
      expect(engine.calls, isEmpty);
    });
  });

}

/// Un backend al que le faltan ciertos archivos en la nube (no da dirección para esas rutas).
class _MissingFiles extends FakeMusicBackend {
  _MissingFiles(FakeMusicBackend base, this.missing) {
    tracks.addAll(base.tracks);
  }

  final Set<String> missing;

  @override
  Future<Map<String, String>> signedUrls(List<String> storagePaths, int expiresIn) =>
      super.signedUrls([for (final p in storagePaths) if (!missing.contains(p)) p], expiresIn);
}
