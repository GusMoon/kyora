import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kyora_mobile/KYORA/data/audio_engine.dart' show RepeatKind;
import 'package:kyora_mobile/KYORA/data/favorites_store.dart';
import 'package:kyora_mobile/KYORA/data/music_store.dart';
import 'package:kyora_mobile/KYORA/models/track.dart';
import 'package:kyora_mobile/KYORA/state/local_music_controller.dart';
import 'package:kyora_mobile/KYORA/state/music_controller.dart';
import 'package:kyora_mobile/KYORA/state/player_controller.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/music/music_section.dart';
import 'package:kyora_mobile/KYORA/util/cover_tint.dart';

import 'fake_engine.dart';
import 'music_test.dart' show FakeMusicBackend, FakeSaver, MemoryMusicStore;
import 'sections.dart';

const _tree = 'content://tree/musica';
const _rock = LocalFolder(uri: '$_tree/document/Rock', name: 'Rock', count: 2);
const _pop = LocalFolder(uri: '$_tree/document/Pop', name: 'Pop', count: 1);

LocalSong _song(String dir, String name) => LocalSong(uri: '$dir/$name', name: name, sizeBytes: 1, modified: DateTime.utc(2026));

void main() {
  late FakeMusicBackend backend;
  late FakeEngine engine;
  late PlayerController player;
  late MusicController music;
  late LocalMusicController local;
  late FakeSaver saver;
  late FavoritesController favorites;

  setUp(() {
    CoverTints.clear();
    backend = FakeMusicBackend()
      ..add('a', title: 'Ana - Primera', at: DateTime.utc(2026, 11, 1))
      ..add('b', title: 'Beto - Segunda', at: DateTime.utc(2026, 11, 2));
    engine = FakeEngine();
    player = PlayerController(backend, engine, noteAfter: Duration.zero);
    saver = FakeSaver()
      ..rootFolders = [_pop, _rock]
      ..files = [_song('$_tree/document', 'suelta.mp3')]
      ..dirSongs[_rock.uri] = [_song(_rock.uri, 'Uno.mp3'), _song(_rock.uri, 'Dos.mp3')]
      ..dirSongs[_pop.uri] = [_song(_pop.uri, 'Tres.mp3')];
    favorites = FavoritesController();
  });

  tearDown(() => player.dispose());

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, {bool autoplay = false, bool albumShuffle = true}) async {
    useLandscape(tester);
    reduceMotion(tester);
    final settings = MusicSettings(autoShuffle: albumShuffle ? autoplay : autoplay, albumShuffle: albumShuffle).withTree(_tree, 'Mi música');
    music = MusicController(backend, MemoryMusicStore(since: DateTime.utc(2026, 10, 1))..settings = settings, saver);
    local = LocalMusicController(music, saver);
    addTearDown(() {
      local.dispose();
      music.dispose();
    });
    await tester.runAsync(() async {
      await music.start();
      await local.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 20)); // lo leído por adelantado
    });
    // el hueco que deja el teléfono en horizontal entre la barra de arriba y el dock
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Center(
            child: SizedBox(width: 873, height: 273, child: MusicSection(controller: music, player: player, local: local, favorites: favorites)),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  String title(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('music-playlist-title'))).data!;

  testWidgets('discos a la izquierda y el panel con pestañas a la derecha; sin barra abajo ni desbordes', (tester) async {
    await open(tester);
    final ring = tester.getRect(find.byKey(const Key('music-ring')));
    final panel = tester.getRect(find.byKey(const Key('music-playlist')));
    expect(ring.right, lessThanOrEqualTo(panel.left));
    expect(find.byKey(const Key('music-bar')), findsNothing);
    for (final key in ['music-tab-album', 'music-tab-favorites', 'music-tab-received']) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
    }
    // ni «Enviadas desde la PC» ni la carpeta raíz son discos: solo los álbumes
    expect(find.byKey(const Key('album-received')), findsNothing);
    expect(find.byKey(const Key('album-root')), findsNothing);
    expect(find.byKey(Key('album-${_pop.uri}')), findsOneWidget);
    expect(find.byKey(Key('album-${_rock.uri}')), findsOneWidget);
    expect(title(tester), 'POP');
    expect(find.text('Tres'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('deslizar gira la ruleta: el disco de delante cambia y la lista es la suya', (tester) async {
    await open(tester);
    await tester.fling(find.byKey(const Key('music-ring')), const Offset(-160, 0), 400);
    await settle(tester);
    expect(title(tester), 'ROCK');
    expect(find.text('Uno'), findsOneWidget);
    expect(find.text('Dos'), findsOneWidget);
  });

  testWidgets('el disco: el centro lo pone y luego pausa o reanuda; los costados, anterior y siguiente', (tester) async {
    await open(tester, albumShuffle: false);
    final disc = tester.getRect(find.byKey(const Key('disc-0')));
    await tester.tapAt(disc.center);
    await settle(tester);
    expect(player.current!.title, 'Tres');
    expect(player.playing, isTrue);
    expect(find.byKey(const Key('music-title')), findsOneWidget);
    expect(find.byKey(const Key('disc-progress')), findsOneWidget);
    await tester.tapAt(disc.center);
    await settle(tester);
    expect(player.playing, isFalse);
    await tester.tapAt(disc.center);
    await settle(tester);
    expect(player.playing, isTrue);
    await tester.tapAt(Offset(disc.left + disc.width * 0.1, disc.center.dy));
    await settle(tester);
    expect(engine.calls, contains('previous'));
    await tester.tapAt(Offset(disc.right - disc.width * 0.1, disc.center.dy));
    await settle(tester);
    expect(engine.calls, contains('next'));
  });

  testWidgets('pestañas: Enviadas (las del servidor y las sueltas) y Favoritas', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('music-tab-received')));
    await settle(tester);
    expect(title(tester), 'ENVIADAS');
    expect(find.text('Primera a'), findsOneWidget);
    expect(find.text('Segunda b'), findsOneWidget);
    expect(find.text('suelta'), findsOneWidget);
    expect(find.text('Suelta en el teléfono'), findsOneWidget);
    await tester.tap(find.byKey(const Key('music-tab-favorites')));
    await settle(tester);
    expect(find.textContaining('Aún no tienes favoritas'), findsOneWidget);
    await tester.runAsync(() => favorites.toggle(local.tracksIn(_pop.uri)!.single.durationKey));
    await tester.pumpAndSettle();
    expect(find.text('Tres'), findsOneWidget);
  });

  testWidgets('mantener una enviada: sus opciones en el panel, «Mover» enseña los álbumes y moverla la guarda allí y la borra del servidor', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('music-tab-received')));
    await settle(tester);
    await tester.longPress(find.text('Primera a'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('holo-menu')), findsNothing, reason: 'nada de ventanas: todo en el panel');
    expect(find.byKey(const Key('music-sheet-song')), findsOneWidget);
    expect(find.text('Poner ahora'), findsOneWidget);
    await tester.tap(find.byKey(const Key('music-option-move')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('music-sheet-move')), findsOneWidget);
    expect(find.byKey(Key('music-option-${_rock.uri}')), findsOneWidget);
    await tester.tap(find.byKey(Key('music-option-${_rock.uri}')));
    await settle(tester);
    expect(saver.saved.single.dir, _rock.uri);
    expect(backend.deleted, ['a']);
    expect(find.text('Primera a'), findsNothing, reason: 'ya no está en Enviadas');
    expect(find.byKey(const Key('music-sheet-move')), findsNothing);
    expect(local.tracksIn(_rock.uri)!.length, 3);
  });

  testWidgets('«‹» vuelve de las opciones a las canciones', (tester) async {
    await open(tester);
    await tester.longPress(find.text('Tres'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('music-sheet-song')), findsOneWidget);
    await tester.tap(find.byKey(const Key('music-sheet-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('music-sheet-song')), findsNothing);
    expect(find.text('Tres'), findsOneWidget);
  });

  testWidgets('borrar una canción del teléfono la borra y deja de salir en la lista', (tester) async {
    await open(tester);
    await tester.fling(find.byKey(const Key('music-ring')), const Offset(-160, 0), 400);
    await settle(tester);
    await tester.longPress(find.text('Uno'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('music-option-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Borrar'));
    await settle(tester);
    expect(saver.deletes.single.single, '${_rock.uri}/Uno.mp3');
    expect(find.text('Uno'), findsNothing);
    expect(find.text('Dos'), findsOneWidget);
  });

  testWidgets('mantener el disco abre las opciones del álbum en el panel; «Repetir» pasa de nada a todo a una', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('song-0')));
    await settle(tester);
    await tester.longPress(find.byKey(const Key('disc-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('music-sheet-album')), findsOneWidget);
    expect(find.text('Aleatorio de este álbum'), findsOneWidget);
    expect(find.text('Aleatorio de todo'), findsOneWidget);
    expect(player.repeat, RepeatKind.off);
    await tester.tap(find.byKey(const Key('music-option-repeat')));
    await settle(tester);
    expect(player.repeat, RepeatKind.all);
    expect(find.text('toda la cola'), findsOneWidget);
    await tester.tap(find.byKey(const Key('music-option-repeat')));
    await settle(tester);
    expect(player.repeat, RepeatKind.one);
    await tester.tap(find.byKey(const Key('music-option-speed')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('music-rate')), findsOneWidget);
  });

  testWidgets('tocar una canción la pone y queda en el acento', (tester) async {
    await open(tester);
    await tester.fling(find.byKey(const Key('music-ring')), const Offset(-160, 0), 400);
    await settle(tester);
    await tester.tap(find.byKey(const Key('song-1')));
    await settle(tester);
    expect(player.current!.title, 'Uno');
    final number = tester.widget<Text>(find.text('02'));
    expect(number.style!.color, buildTheme().extension<KyoraColors>()!.accent);
  });

  testWidgets('al entrar con «Reproducir al entrar» empieza a sonar solo', (tester) async {
    await open(tester, autoplay: true);
    await settle(tester);
    expect(player.current, isNotNull);
    expect(player.shuffle, isTrue);
  });

  test('«dos toques: aleatorio» se guarda', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await PrefsMusicStore.open();
    expect((await store.loadSettings()).albumShuffle, isTrue);
    await store.saveSettings(const MusicSettings(albumShuffle: false));
    expect((await store.loadSettings()).albumShuffle, isFalse);
  });
}
