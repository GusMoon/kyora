/// **Búsqueda global** del teléfono: apps, archivos, imágenes, canciones y el chat. Sin escribir nada enseña lo más reciente.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../KYORA/data/installed_apps.dart';
import '../../KYORA/models/track.dart';
import '../../KYORA/util/format.dart';
import '../data/phone_library.dart';
import '../state/hera_state.dart';
import '../theme/widgets.dart';
import 'actions.dart';
import 'common.dart';
import 'shell.dart';
import 'song.dart';

enum _Scope {
  all('Todo'),
  apps('Apps'),
  files('Archivos'),
  images('Imágenes'),
  music('Música'),
  chats('Chats');

  const _Scope(this.label);

  final String label;
}

/// ¿Coincide? Sin mirar mayúsculas ni acentos.
bool _matches(String text, String query) => alphaKey(text).contains(alphaKey(query).replaceFirst('~', ''));

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _query = TextEditingController();
  _Scope _scope = _Scope.all;
  List<InstalledApp> _apps = const [];
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    unawaited(
      HeraScope.of(context).services.apps.list().then((apps) {
        if (mounted) setState(() => _apps = apps);
      }),
    );
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    return HeraScaffold(
      searching: true,
      header: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const HeraTopBar(title: 'Búsqueda global', network: false),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: TextField(
              key: const Key('search-field'),
              controller: _query,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Buscar apps, archivos, imágenes, MP3…',
                fillColor: Hc.sand,
                prefixIcon: const Icon(Icons.search_rounded, color: Hc.ink),
                suffixIcon: _query.text.isEmpty
                    ? null
                    : IconButton(tooltip: 'Borrar búsqueda', icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => setState(_query.clear)),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: HeraChips(labels: [for (final s in _Scope.values) s.label], selected: _scope.index, onSelected: (i) => setState(() => _scope = _Scope.values[i])),
            ),
          ),
          const Divider(height: 1, color: Hc.line),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([state.library, state.chat, state.player]),
        builder: (context, _) => AllSongs(local: state.local, builder: (context, songs) => _results(context, state, songs)),
      ),
    );
  }

  Widget _results(BuildContext context, HeraState state, List<Track> songs) {
    final query = _query.text.trim();
    final searching = query.isNotEmpty;
    bool wants(_Scope scope) => _scope == _Scope.all || _scope == scope;
    // mirando todo, unos pocos de cada cosa; en una sola, todos
    int limit(int few) => _scope == _Scope.all ? few : 100;

    final apps = !wants(_Scope.apps) ? const <InstalledApp>[] : [for (final a in _apps) if (!searching || _matches(a.label, query)) a];
    final files = !wants(_Scope.files) ? const <PhoneFile>[] : [for (final f in state.library.files) if (!searching || _matches(f.name, query)) f];
    final images = !wants(_Scope.images) ? const <PhoneFile>[] : [for (final f in state.library.images) if (!searching || _matches(f.name, query)) f];
    final music = !wants(_Scope.music) ? const <Track>[] : [for (final t in songs) if (!searching || _matches(t.title, query)) t];
    final chats = !wants(_Scope.chats)
        ? const []
        : (searching ? [for (final m in state.chat.messages.reversed) if (_matches('${m.body} ${m.fileName ?? ''}', query)) m] : [if (state.chat.messages.isNotEmpty) state.chat.messages.last]);

    final nothing = apps.isEmpty && files.isEmpty && images.isEmpty && music.isEmpty && chats.isEmpty;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      children: [
        if (nothing)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: HeraEmpty(icon: Icons.search_off_rounded, text: searching ? 'No encontré nada con «$query».' : 'Todavía no hay nada que enseñar aquí.'),
          ),
        if (apps.isNotEmpty) ...[
          HeraSection('Apps', trailing: Text(apps.length == 1 ? '1 instalada' : '${apps.length} instaladas', style: hBody(12, color: Hc.wine, weight: 700))),
          LayoutBuilder(
            builder: (context, box) {
              final width = (box.maxWidth - 24) / 4;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final app in apps.take(limit(4))) SizedBox(width: width, child: _AppTile(app))],
              );
            },
          ),
        ],
        if (files.isNotEmpty) ...[
          HeraSection('Archivos', trailing: HeraLink('Ver todos', onTap: () => heraGoTab(context, HeraTab.files))),
          HeraList(
            children: [
              for (final file in files.take(limit(2)))
                HeraRow(
                  leading: fileIconBox(file.kind, size: 36),
                  title: file.name,
                  subtitle: shortPath(file.folderPath),
                  trailing: Text(humanSize(file.size), style: hMono(11, color: Hc.ink)),
                  onTap: () => openFile(context, file),
                  onLongPress: () => showFileActions(context, file),
                ),
            ],
          ),
        ],
        if (images.isNotEmpty) ...[
          HeraSection('Imágenes', trailing: HeraLink('Abrir galería', onTap: () => heraGoTab(context, HeraTab.images))),
          HeraList(
            children: [
              for (final file in images.take(limit(2)))
                HeraRow(
                  leading: PhoneThumb(file.path, size: 36),
                  title: file.name,
                  subtitle: shortPath(file.folderPath),
                  trailing: Text(humanSize(file.size), style: hMono(11, color: Hc.ink)),
                  onTap: () => openFile(context, file, among: images),
                  onLongPress: () => showFileActions(context, file),
                ),
            ],
          ),
        ],
        if (music.isNotEmpty) ...[
          HeraSection('Música MP3', trailing: HeraLink('Ir al reproductor', onTap: () => heraGoTab(context, HeraTab.music))),
          HeraList(
            sand: true,
            children: [
              for (final track in music.take(limit(2)))
                HeraRow(
                  leading: SongArt(track, size: 36, radius: 8),
                  title: songParts(track).title,
                  subtitle: [if (songParts(track).artist != null) songParts(track).artist!, songFolder(state, track)].join(' · '),
                  trailing: HeraRoundButton(
                    icon: state.player.current?.id == track.id && state.player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    filled: true,
                    size: 34,
                    tooltip: 'Reproducir',
                    onTap: () => unawaited(state.player.current?.id == track.id ? state.player.toggle() : state.player.play(track, music)),
                  ),
                  onLongPress: () => showSongActions(context, track),
                ),
            ],
          ),
        ],
        if (chats.isNotEmpty) ...[
          HeraSection('Chats', trailing: HeraLink('Abrir chats', onTap: () => heraGoTab(context, HeraTab.chat))),
          HeraList(
            children: [
              for (final message in chats.take(limit(2)))
                HeraRow(
                  leading: const HeraAvatar(name: 'Administrador', size: 36),
                  title: state.chat.isMine(message) ? 'Tú' : 'Administrador',
                  subtitle: message.preview,
                  trailing: Text(whenText(message.createdAt), style: hMono(11)),
                  onTap: () => heraGoTab(context, HeraTab.chat),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _AppTile extends StatelessWidget {
  const _AppTile(this.app);

  final InstalledApp app;

  @override
  Widget build(BuildContext context) => HeraCard(
    key: Key('app-${app.package}'),
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
    onTap: () async {
      if (!await HeraScope.of(context).services.apps.launch(app.package) && context.mounted) heraToast(context, 'No se pudo abrir «${app.label}».');
    },
    child: Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.memory(app.icon, width: 36, height: 36, gaplessPlayback: true, errorBuilder: (_, _, _) => const HeraIconBox.sand(Icons.apps_rounded, size: 36)),
        ),
        const SizedBox(height: 4),
        Text(app.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(11, weight: 700)),
      ],
    ),
  );
}
