import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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

  testWidgets('dos dedos eligen las canciones que pasan y la barra cuenta; «X» deja de elegir', (tester) async {
    await open(tester);
    await tester.fling(find.byKey(const Key('music-ring')), const Offset(-160, 0), 400);
    await settle(tester);
    expect(title(tester), 'ROCK');
    final a = await tester.startGesture(tester.getCenter(find.byKey(const Key('song-0'))), pointer: 1);
    final b = await tester.startGesture(tester.getCenter(find.byKey(const Key('song-0'))) + const Offset(30, 0), pointer: 2);
    for (var y = 4.0; y <= 44; y += 4) {
      await a.moveTo(tester.getCenter(find.byKey(const Key('song-0'))) + Offset(0, y));
      await b.moveTo(tester.getCenter(find.byKey(const Key('song-0'))) + Offset(30, y));
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('music-pick-bar')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('music-pick-count'))).data, '2 ELEGIDAS');
    await tester.tap(find.byKey(const Key('music-pick-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('music-pick-bar')), findsNothing);
    expect(find.byKey(const Key('music-playlist-title')), findsOneWidget);
  });

  testWidgets('en Favoritas, «⋯» → «Mover todas» las lleva a un álbum del teléfono', (tester) async {
    await open(tester);
    await favorites.toggle(local.tracksIn(_pop.uri)!.single.durationKey);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('music-tab-favorites')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('music-favorites-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('music-option-move-all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('music-sheet-move')), findsOneWidget);
    await tester.tap(find.byKey(Key('music-option-${_rock.uri}')));
    await settle(tester);
    expect(local.tracksIn(_rock.uri)!.map((t) => t.title), contains('Tres'));
    expect(local.tracksIn(_pop.uri)!.map((t) => t.title), isNot(contains('Tres')));
  });
}
