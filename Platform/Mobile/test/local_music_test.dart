import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/music_store.dart';
import 'package:kyora_mobile/KYORA/models/track.dart';
import 'package:kyora_mobile/KYORA/state/local_music_controller.dart';
import 'package:kyora_mobile/KYORA/state/music_controller.dart';

import 'music_test.dart' show FakeMusicBackend, FakeSaver, MemoryMusicStore;

LocalSong song(String name, {int size = 3 * 1024 * 1024, int at = 1000}) => LocalSong(
  uri: 'content://tree/musica/document/$name',
  name: name,
  sizeBytes: size,
  modified: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
);

void main() {
  late FakeMusicBackend backend;
  late MemoryMusicStore store;
  late FakeSaver saver;
  late MusicController music;
  late LocalMusicController local;

  setUp(() async {
    backend = FakeMusicBackend();
    store = MemoryMusicStore(since: DateTime.utc(2026, 10, 1))..settings = const MusicSettings(auto: false);
    saver = FakeSaver();
    music = MusicController(backend, store, saver);
    local = LocalMusicController(music, saver);
  });

  tearDown(() {
    local.dispose();
    music.dispose();
  });

  Future<void> settle() => pumpEventQueue();

  group('modelo', () {
    test('el título es el nombre sin «.mp3» y el archivo se vuelve una canción reproducible', () {
      final s = song('Mi Canción.MP3');
      expect(s.title, 'Mi Canción');
      final track = Track.local(s);
      expect(track.isLocal, isTrue);
      expect(track.localUri, s.uri);
      expect(track.title, 'Mi Canción');
      expect(track.id, 'local:${s.uri}');
      expect(track.coverUrl, isNull);
    });

    test('se lee lo que manda Android', () {
      final s = LocalSong.fromMap({'uri': 'content://x', 'name': 'a.mp3', 'size': 2048, 'modified': 5000});
      expect((s.name, s.sizeBytes, s.modified.millisecondsSinceEpoch), ('a.mp3', 2048, 5000));
      final empty = LocalSong.fromMap({'uri': 'content://y'});
      expect((empty.sizeBytes, empty.name), (0, 'canción.mp3'));
    });
  });

  group('controlador', () {
    test('sin carpeta elegida no lee nada', () async {
      await music.start();
      await local.refresh();
      expect(local.hasFolder, isFalse);
      expect(local.songs, isEmpty);
      expect(saver.listed, isEmpty);
    });

    test('borrar quita de verdad las canciones, vuelve a leer la carpeta y cuenta las que fallaron', () async {
      store.settings = const MusicSettings(auto: false).withTree('content://tree/musica', 'Mi música');
      saver.files = [song('a.mp3'), song('b.mp3'), song('c.mp3')];
      saver.deleteFailures[song('b.mp3').uri] = 'Android no lo borró.';
      await music.start();
      await local.refresh();
      final result = await local.delete(List.of(local.songs));
      expect(saver.deletes.single, hasLength(3));
      expect(result.deleted, 2);
      expect(result.failures, {song('b.mp3').uri: 'Android no lo borró.'});
      expect(local.songs.map((t) => t.title), ['b']); // solo queda la que no se pudo borrar
      expect((await local.delete(const [])).deleted, 0); // sin canciones no llama a Android
      expect(saver.deletes, hasLength(1));
    });

    test('borrar o mover una canción de un álbum (sin estar dentro) la quita de la lista de ese álbum', () async {
      store.settings = const MusicSettings().withTree('content://tree/musica', 'Mi música');
      const rock = LocalFolder(uri: 'content://tree/musica/document/Rock', name: 'Rock', count: 2);
      const pop = LocalFolder(uri: 'content://tree/musica/document/Pop', name: 'Pop');
      saver
        ..rootFolders = [rock, pop]
        ..dirSongs[rock.uri] = [for (final n in ['a.mp3', 'b.mp3']) LocalSong(uri: '${rock.uri}/$n', name: n, sizeBytes: 1, modified: DateTime.utc(2026))]
        ..dirSongs[pop.uri] = [];
      await music.start();
      await local.refresh();
      await settle();
      expect(local.atRoot, isTrue);
      final inRock = local.tracksIn(rock.uri)!;
      expect(inRock.map((t) => t.title), ['a', 'b']);
      await local.delete([inRock.first]);
      expect(local.tracksIn(rock.uri)!.map((t) => t.title), ['b'], reason: 'el álbum se vuelve a leer');
      final moved = await local.move([local.tracksIn(rock.uri)!.single], toUri: pop.uri);
      expect(moved.moved, 1);
      expect(saver.moves.last.from, rock.uri, reason: 'desde la carpeta de la canción, no desde la que se mira');
      expect(local.tracksIn(rock.uri), isEmpty);
      expect(local.tracksIn(pop.uri)!.map((t) => t.title), ['b']);
    });

    test('borrar sin carpeta elegida avisa en vez de intentarlo', () async {
      await music.start();
      expect(() => local.delete([Track.local(song('a.mp3'))]), throwsA(isA<TrackSaveException>()));
    });

    test('cambiar el nombre de un álbum renombra la carpeta, le pasa la portada a la dirección nueva y vuelve a leer todo', () async {
      store.settings = const MusicSettings(auto: false).withTree('content://tree/musica', 'Mi música');
      const rock = LocalFolder(uri: 'content://tree/musica/document/Rock', name: 'Rock');
      saver.rootFolders = [rock];
      saver.dirSongs[rock.uri] = [LocalSong(uri: '${rock.uri}/a.mp3', name: 'a.mp3', sizeBytes: 10, modified: DateTime.utc(2026))];
      await music.start();
      await local.refresh();
      await local.setAlbumCover(rock.uri, '/foto.jpg');
      final renamed = await local.renameAlbum(rock, '  Metal  ');
      expect(saver.renames.single, (uri: rock.uri, name: 'Metal'));
      expect(renamed.name, 'Metal');
      expect(local.rootFolders.map((f) => f.name), ['Metal']);
      expect(local.albumCoverOf(rock.uri), isNull);
      expect(local.albumCoverOf(renamed.uri), isNotNull); // la portada se fue con la carpeta
      expect(local.tracksIn(renamed.uri), isNull); // todo se vuelve a leer desde la raíz
    });

    test('un nombre vacío o con «/» no se manda a Android y un fallo deja el álbum como estaba', () async {
      store.settings = const MusicSettings(auto: false).withTree('content://tree/musica', 'Mi música');
      const rock = LocalFolder(uri: 'content://tree/musica/document/Rock', name: 'Rock');
      saver.rootFolders = [rock];
      await music.start();
      await local.refresh();
      await expectLater(local.renameAlbum(rock, '   '), throwsA(isA<TrackSaveException>()));
      await expectLater(local.renameAlbum(rock, 'a/b'), throwsA(isA<TrackSaveException>()));
      saver.renameFails = const TrackSaveException('Android no dejó.');
      await expectLater(local.renameAlbum(rock, 'Metal'), throwsA(isA<TrackSaveException>()));
      expect(saver.renames, isEmpty);
      expect(local.rootFolders.map((f) => f.name), ['Rock']);
    });

    test('borrar un álbum borra su carpeta con todo y le quita la portada', () async {
      store.settings = const MusicSettings(auto: false).withTree('content://tree/musica', 'Mi música');
      const rock = LocalFolder(uri: 'content://tree/musica/document/Rock', name: 'Rock');
      saver.rootFolders = [rock];
      await music.start();
      await local.refresh();
      await local.setAlbumCover(rock.uri, '/foto.jpg');
      await local.deleteAlbum(rock);
      expect(saver.folderDeletes, [rock.uri]);
      expect(local.rootFolders, isEmpty);
      expect(local.albumCoverOf(rock.uri), isNull);
    });

    test('cambiar el nombre de una canción conserva su «.mp3» y la lista enseña el nombre nuevo', () async {
      store.settings = const MusicSettings(auto: false).withTree('content://tree/musica', 'Mi música');
      saver.files = [song('a.mp3'), song('b.mp3')];
      await music.start();
      await local.refresh();
      final uri = await local.renameTrack(local.songs.first, 'Zeta');
      expect(saver.renames.single.name, 'Zeta.mp3');
      expect(uri, 'content://tree/musica/document/Zeta.mp3');
      expect(local.songs.map((t) => t.title), ['b', 'Zeta']);
      await expectLater(local.renameTrack(local.songs.first, ''), throwsA(isA<TrackSaveException>()));
    });

    test('con carpeta elegida lista sus .mp3 por orden alfabético', () async {
      store.settings = const MusicSettings(auto: false).withTree('content://tree/musica', 'Mi música');
      saver.files = [song('zeta.mp3'), song('Alfa.mp3'), song('beta.mp3')];
      await music.start();
      await settle();
      expect(saver.listed, ['content://tree/musica']);
      expect(local.songs.map((t) => t.title), ['Alfa', 'beta', 'zeta']);
      expect(local.folderName, 'Mi música');
      expect(local.error, isNull);
    });

    test('al cambiar de carpeta o quitarla se vuelve a leer', () async {
      store.settings = const MusicSettings(auto: false).withTree('content://tree/a', 'A');
      saver.files = [song('uno.mp3')];
      await music.start();
      await settle();
      expect(local.songs.length, 1);
      saver.files = [song('dos.mp3'), song('tres.mp3')];
      await music.updateSettings(music.settings.withTree('content://tree/b', 'B'));
      await settle();
      expect(saver.listed, ['content://tree/a', 'content://tree/b']);
      expect(local.songs.length, 2);
      await music.updateSettings(music.settings.withoutTree());
      await settle();
      expect(local.songs, isEmpty);
      expect(local.hasFolder, isFalse);
    });

    test('cuando se guarda una canción nueva, la carpeta se vuelve a leer y aparece', () async {
      store.settings = const MusicSettings(auto: false).withTree('content://tree/a', 'A');
      saver.files = [];
      backend.add('n', title: 'Nueva', at: DateTime.utc(2026, 11, 1));
      await music.start();
      await settle();
      expect(local.songs, isEmpty);
      saver.files = [song('Nueva n.mp3')]; // lo que Android ve tras guardarla
      await music.save(music.tracks.single);
      await settle();
      expect(local.songs.map((t) => t.title), ['Nueva n']);
    });

    test('un fallo se explica y, si la carpeta ya no sirve, se marca para elegirla otra vez', () async {
      store.settings = const MusicSettings(auto: false).withTree('content://tree/a', 'A');
      saver.listFails = const TrackSaveException('Android ya no deja leer «A»: elige la carpeta otra vez.', folderLost: true);
      await music.start();
      await settle();
      expect(local.error, contains('elige la carpeta otra vez'));
      expect(local.folderLost, isTrue);
      expect(local.songs, isEmpty);
      saver.listFails = null;
      saver.files = [song('a.mp3')];
      await local.refresh();
      expect(local.error, isNull);
      expect(local.folderLost, isFalse);
      expect(local.songs.length, 1);
    });

    test('dos lecturas seguidas no se pisan: la segunda espera y se hace al terminar la primera', () async {
      store.settings = const MusicSettings(auto: false).withTree('content://tree/a', 'A');
      saver.files = [song('a.mp3')];
      await music.start();
      await settle();
      saver.listed.clear();
      await Future.wait([local.refresh(), local.refresh(), local.refresh()]);
      expect(saver.listed.length, lessThanOrEqualTo(2)); // nunca tres lecturas a la vez
    });
  });

}
