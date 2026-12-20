/// **Archivos**: cuánto espacio queda y los PDF, documentos y comprimidos del teléfono.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../KYORA/util/format.dart';
import '../data/phone_library.dart';
import '../state/hera_state.dart';
import '../theme/widgets.dart';
import 'actions.dart';
import 'common.dart';
import 'pin.dart';

class FilesTab extends StatefulWidget {
  const FilesTab({super.key});

  @override
  State<FilesTab> createState() => _FilesTabState();
}

class _FilesTabState extends State<FilesTab> {
  int _filter = 0;

  static const _filters = <(String, FileKind?)>[('Todos', null), ('PDF', FileKind.pdf), ('Documentos', FileKind.document), ('Comprimidos', FileKind.archive)];

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    final library = state.library;
    return FilesGate(
      child: ListenableBuilder(
        listenable: Listenable.merge([library, state.network]),
        builder: (context, _) {
          final kind = _filters[_filter].$2;
          final shown = kind == null ? library.files : [for (final f in library.files) if (f.kind == kind) f];
          return RefreshIndicator(
            onRefresh: library.refresh,
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: 1 + (library.access == false ? 0 : shown.length),
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const StorageCard(),
                      const SizedBox(height: 10),
                      if (library.access == false)
                        HeraEmpty(icon: Icons.folder_off_rounded, text: 'HERA necesita permiso para ver tus archivos.', action: 'Dar acceso', onAction: () => unawaited(library.askAccess()))
                      else ...[
                        HeraChips(labels: [for (final f in _filters) f.$1], selected: _filter, onSelected: (i) => setState(() => _filter = i)),
                        const SizedBox(height: 10),
                        if (shown.isEmpty) HeraCard(child: Text(library.loading ? 'Buscando tus archivos…' : 'No hay archivos aquí.', style: hBody(13, color: Hc.muted))),
                      ],
                    ],
                  );
                }
                return _FileRow(file: shown[i - 1], first: i == 1, last: i == shown.length);
              },
            ),
          );
        },
      ),
    );
  }
}

/// Cuánto espacio queda en el teléfono.
class StorageCard extends StatelessWidget {
  const StorageCard({super.key});

  @override
  Widget build(BuildContext context) {
    final stats = HeraScope.of(context).network.stats;
    final used = stats?.storageUsed;
    return HeraCard(
      sand: true,
      child: Column(
        children: [
          Row(
            children: [
              const HeraIconBox.wine(Icons.sd_card_rounded),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Almacenamiento local', style: hBody(14, weight: 700)),
                    Text(
                      stats?.storageFree == null || stats?.storageTotal == null ? 'Calculando…' : '${humanSize(stats!.storageFree!)} disponibles de ${humanSize(stats.storageTotal!)}',
                      style: hBody(12, color: Hc.muted),
                    ),
                  ],
                ),
              ),
              if (used != null) Text('${(used * 100).round()}%', style: hMono(12, color: Hc.ink)),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(value: used ?? 0, minHeight: 6, backgroundColor: Hc.sandLine, color: Hc.wine),
          ),
        ],
      ),
    );
  }
}

/// Una fila de la tarjeta de archivos (la lista se arma fila a fila para que pueda ser larga).
class _FileRow extends StatelessWidget {
  const _FileRow({required this.file, required this.first, required this.last});

  final PhoneFile file;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.vertical(top: Radius.circular(first ? 16 : 0), bottom: Radius.circular(last ? 16 : 0));
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Hc.surface, borderRadius: radius),
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: Hc.line),
      ),
      child: HeraRow(
        key: Key('file-${file.name}'),
        leading: fileIconBox(file.kind),
        title: file.name,
        subtitle: '${shortPath(file.folderPath)} · ${shortDay(file.modified)}',
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(humanSize(file.size), style: hMono(11, color: Hc.ink)),
            InkWell(
              key: Key('file-more-${file.name}'),
              customBorder: const CircleBorder(),
              onTap: () => showFileActions(context, file),
              child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.more_vert_rounded, size: 18, color: Hc.muted)),
            ),
          ],
        ),
        onTap: () => openFile(context, file),
        onLongPress: () => showFileActions(context, file),
      ),
    );
  }
}
