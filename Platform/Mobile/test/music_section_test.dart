import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kyora_mobile/data/audio_engine.dart' show RepeatKind;
import 'package:kyora_mobile/data/music_store.dart';
import 'package:kyora_mobile/state/music_controller.dart';
import 'package:kyora_mobile/state/now_playing_backdrop.dart';
import 'package:kyora_mobile/state/player_controller.dart';
import 'package:kyora_mobile/theme.dart';
import 'package:kyora_mobile/ui/holo/holo.dart';
import 'package:kyora_mobile/ui/music/music_section.dart';
import 'package:kyora_mobile/util/cover_tint.dart';

import 'fake_engine.dart';
import 'music_test.dart' show FakeMusicBackend, FakeSaver, MemoryMusicStore;
import 'sections.dart';

void main() {
  late FakeMusicBackend backend;
  late FakeEngine engine;
  late PlayerController player;
  late MusicController music;

  setUp(() {
    CoverTints.clear();
    backend = FakeMusicBackend()
      ..add('a', title: 'Ana - Primera', at: DateTime.utc(2026, 11, 1))
      ..add('b', title: 'Beto - Segunda', at: DateTime.utc(2026, 11, 2))
      ..add('c', title: 'Tercera', at: DateTime.utc(2026, 11, 3));
    engine = FakeEngine();
    player = PlayerController(backend, engine, noteAfter: Duration.zero);
  });

  tearDown(() => player.dispose());

  Future<void> open(WidgetTester tester, {bool autoplay = false, bool albumShuffle = true}) async {
    useLandscape(tester);
    reduceMotion(tester);
    final settings = MusicSettings(auto: false, autoShuffle: autoplay, albumShuffle: albumShuffle);
    music = MusicController(backend, MemoryMusicStore(since: DateTime.utc(2026, 10, 1))..settings = settings, FakeSaver());
    addTearDown(music.dispose);
    await tester.runAsync(music.start);
    // el hueco que deja el teléfono en horizontal entre la barra de arriba y el dock
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Center(child: SizedBox(width: 873, height: 273, child: MusicSection(controller: music, player: player))),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
  }

  testWidgets('álbumes a la izquierda, sus canciones a la derecha y la barra de lo que suena abajo, sin desbordarse', (tester) async {
    await open(tester);
    final carousel = tester.getRect(find.byKey(const Key('music-carousel')));
    final playlist = tester.getRect(find.byKey(const Key('music-playlist')));
    final bar = tester.getRect(find.byKey(const Key('music-bar')));
    expect(carousel.right, lessThanOrEqualTo(playlist.left));
    expect(playlist.bottom, lessThanOrEqualTo(bar.top));
    expect(carousel.bottom, lessThanOrEqualTo(bar.top));
    expect(find.descendant(of: find.byKey(const Key('music-carousel')), matching: find.text('Enviadas desde la PC')), findsOneWidget);
    expect(find.text('ENVIADAS DESDE LA PC'), findsOneWidget);       // la lista es la del álbum del centro
    expect(find.text('3 CANCIONES'), findsOneWidget);
    expect(find.text('01'), findsOneWidget);
    expect(find.text('Primera a'), findsOneWidget);
    expect(find.text('Elige un álbum'), findsOneWidget);
    for (final key in ['music-favorite', 'music-prev', 'music-play', 'music-next', 'music-shuffle', 'music-repeat', 'music-progress', 'music-cover']) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('tocar el álbum del centro lo pone a sonar desde su primera canción; abajo salen el título y la portada', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('album-received')));
    await tester.pump(kDoubleTapTimeout);
    await settle(tester);
    expect(player.current, isNotNull);
    expect(player.queue.length, 3);
    expect(player.current!.id, music.tracks.first.id);
    expect(player.shuffle, isFalse);
    expect(find.text('Elige un álbum'), findsNothing);
  });

  testWidgets('dos toques en un álbum lo ponen en aleatorio (lo normal)', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('album-received')));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.byKey(const Key('album-received')));
    await settle(tester);
    expect(player.current, isNotNull);
    expect(player.shuffle, isTrue);
    expect(player.queue.length, 3);
  });

  testWidgets('con «dos toques: aleatorio» apagado, dos toques lo ponen en orden desde la primera', (tester) async {
    await open(tester, albumShuffle: false);
    await player.toggleShuffle();                                      // venía en aleatorio
    await tester.tap(find.byKey(const Key('album-received')));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.byKey(const Key('album-received')));
    await settle(tester);
    expect(player.shuffle, isFalse);
    expect(player.current!.id, music.tracks.first.id);
  });

  testWidgets('mantener un álbum abre sus opciones', (tester) async {
    await open(tester);
    await tester.longPress(find.byKey(const Key('album-received')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('holo-menu')), findsOneWidget);
    expect(find.text('Aleatorio de este álbum'), findsOneWidget);
    expect(find.text('Aleatorio de todo'), findsOneWidget);
  });

  testWidgets('al entrar con «Reproducir al entrar» empieza a sonar solo', (tester) async {
    await open(tester, autoplay: true);
    await settle(tester);
    expect(player.current, isNotNull);
    expect(player.shuffle, isTrue);
  });

  testWidgets('tocar una canción de la lista la pone y queda en el acento; mantenerla abre sus opciones', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('song-1')));
    await settle(tester);
    expect(player.current!.id, music.tracks[1].id);
    final number = tester.widget<Text>(find.text('02'));
    expect(number.style!.color, buildTheme().extension<KyoraColors>()!.accent);
    await tester.longPress(find.byKey(const Key('song-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('holo-menu')), findsOneWidget);
    expect(find.text('Poner ahora'), findsOneWidget);
  });

  testWidgets('repetir pasa de nada a toda la cola, a esta canción (con un «1») y otra vez a nada', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('song-0')));
    await settle(tester);
    expect(player.repeat, RepeatKind.off);
    await tester.tap(find.byKey(const Key('music-repeat')));
    await settle(tester);
    expect(player.repeat, RepeatKind.all);
    expect(find.byKey(const Key('music-repeat-one')), findsNothing);
    await tester.tap(find.byKey(const Key('music-repeat')));
    await settle(tester);
    expect(player.repeat, RepeatKind.one);
    expect(find.byKey(const Key('music-repeat-one')), findsOneWidget);
    await tester.tap(find.byKey(const Key('music-repeat')));
    await settle(tester);
    expect(player.repeat, RepeatKind.off);
  });

  testWidgets('tocar la línea de avance mueve la canción', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('song-0')));
    await settle(tester);
    expect(player.duration, greaterThan(Duration.zero));
    final line = tester.getRect(find.byKey(const Key('music-progress')));
    await tester.tapAt(Offset(line.left + line.width / 2, line.center.dy));
    await settle(tester);
    expect(engine.seeks.last.inSeconds, closeTo(player.duration.inSeconds / 2, 2));
  });

  test('«dos toques: aleatorio» se guarda', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await PrefsMusicStore.open();
    expect((await store.loadSettings()).albumShuffle, isTrue);
    await store.saveSettings(const MusicSettings(albumShuffle: false));
    expect((await store.loadSettings()).albumShuffle, isFalse);
    expect((await store.loadSettings()).copyWith(auto: false).albumShuffle, isFalse);
  });

  group('el color de la portada se propaga', () {
    test('con una canción con portada puesta, el acento es el de la portada; al pausar vuelve el original; al parar, también', () async {
      final backdrop = NowPlayingBackdrop(lookup: (_) async => const Color(0xFFE0402A));
      addTearDown(backdrop.dispose);
      backdrop.attach(player);
      final track = backend.add('x', title: 'Con portada', cover: 'https://img.test/x.jpg');
      await player.play(track, [track]);
      await pumpEventQueue();
      expect(backdrop.source?.url, 'https://img.test/x.jpg');
      expect(backdrop.accent, const Color(0xFFE0402A));
      await player.pause();
      await pumpEventQueue();
      expect(backdrop.accent, isNull);
      await player.stop();
      await pumpEventQueue();
      expect(backdrop.accent, isNull);
    });

    test('el acento del holograma es siempre luminoso: una portada oscura da su tono, más claro', () {
      expect(holoAccent(null), holoBlue);
      final dark = holoAccent(const Color(0xFF200A05));
      expect(HSLColor.fromColor(dark).lightness, greaterThanOrEqualTo(0.58));
      expect(HSLColor.fromColor(dark).hue, closeTo(HSLColor.fromColor(const Color(0xFF200A05)).hue, 1));
    });
  });
}
