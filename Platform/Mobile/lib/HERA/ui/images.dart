/// **Imágenes**: la galería de todo el teléfono, con fichas por carpeta.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../KYORA/util/format.dart';
import '../data/phone_library.dart';
import '../state/hera_state.dart';
import '../theme/widgets.dart';
import 'actions.dart';
import 'pin.dart';

class ImagesTab extends StatefulWidget {
  const ImagesTab({super.key});

  @override
  State<ImagesTab> createState() => _ImagesTabState();
}

class _ImagesTabState extends State<ImagesTab> {
  /// La carpeta de las fichas (ruta; `null` = todas).
  String? _folder;

  /// Cuántas carpetas salen como ficha (las que más fotos tienen).
  static const _chips = 8;

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    final library = state.library;
    return FilesGate(
      child: ListenableBuilder(
        listenable: library,
        builder: (context, _) {
          final all = library.images;
          final counts = <String, int>{};
          for (final file in all) {
            counts[file.folderPath] = (counts[file.folderPath] ?? 0) + 1;
          }
          final folders = (counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!))).take(_chips).toList();
          final chosen = folders.contains(_folder) ? _folder : null;
          final shown = chosen == null ? all : [for (final f in all) if (f.folderPath == chosen) f];
          return RefreshIndicator(
            onRefresh: library.refresh,
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
                  sliver: SliverList.list(
                    children: [
                      HeraSection('Galería local', big: true, trailing: Text(all.length == 1 ? '1 foto' : '${all.length} fotos', style: hBody(12, color: Hc.wine, weight: 700))),
                      if (library.access == false)
                        HeraEmpty(icon: Icons.folder_off_rounded, text: 'HERA necesita permiso para ver tus imágenes.', action: 'Dar acceso', onAction: () => unawaited(library.askAccess()))
                      else ...[
                        HeraChips(
                          labels: ['Todas', for (final path in folders) _name(path)],
                          selected: chosen == null ? 0 : folders.indexOf(chosen) + 1,
                          onSelected: (i) => setState(() => _folder = i == 0 ? null : folders[i - 1]),
                        ),
                        const SizedBox(height: 10),
                        if (shown.isEmpty) HeraCard(child: Text(library.loading ? 'Buscando tus fotos…' : 'No hay imágenes todavía.', style: hBody(13, color: Hc.muted))),
                      ],
                    ],
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  sliver: SliverGrid.builder(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 220, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.86),
                    itemCount: shown.length,
                    itemBuilder: (context, i) => _ImageCard(file: shown[i], among: shown),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  static String _name(String path) {
    final short = shortPath(path);
    return short == '/' ? 'Principal' : short.split('/').last;
  }
}

class _ImageCard extends StatelessWidget {
  const _ImageCard({required this.file, required this.among});

  final PhoneFile file;
  final List<PhoneFile> among;

  @override
  Widget build(BuildContext context) => HeraCard(
    key: Key('image-${file.name}'),
    padding: EdgeInsets.zero,
    child: InkWell(
      onTap: () => openFile(context, file, among: among),
      onLongPress: () => showFileActions(context, file),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Image.file(
              File(file.path),
              fit: BoxFit.cover,
              cacheWidth: 500,
              errorBuilder: (_, _, _) => const ColoredBox(color: Hc.sand, child: Icon(Icons.image_rounded, color: Hc.wine, size: 36)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(13, weight: 700)),
                Row(
                  children: [
                    Expanded(child: Text(file.folderName, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(11, color: Hc.muted))),
                    Text(humanSize(file.size), style: hMono(10)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
