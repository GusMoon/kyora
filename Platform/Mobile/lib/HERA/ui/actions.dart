/// **Vista de acciones** (la hoja de cristal): compartir, copiar, duplicar, mover, renombrar y eliminar, para archivos, imágenes y
/// canciones. Y abrir un archivo.
library;

import 'dart:ui';

import 'package:flutter/material.dart';

import '../../KYORA/data/music_store.dart';
import '../../KYORA/data/vault_source.dart';
import '../../KYORA/models/track.dart';
import '../../KYORA/util/format.dart';
import '../data/phone_library.dart';
import '../state/hera_state.dart';
import '../theme/widgets.dart';
import 'common.dart';
import 'move.dart';
import 'pin.dart';
import 'shell.dart';
import 'song.dart';
import 'viewer.dart';

/// Una acción de la hoja.
class HeraAction {
  const HeraAction({required this.id, required this.icon, required this.label, required this.detail, required this.run, this.danger = false});

  final String id;
  final IconData icon;
  final String label;
  final String detail;
  final bool danger;

  /// Recibe el contexto de la pantalla de debajo (la hoja ya se cerró).
  final Future<void> Function(BuildContext context) run;
}

Future<void> showActionSheet(BuildContext context, {required Widget leading, required String title, required String subtitle, required List<HeraAction> actions}) async {
  final chosen = await showModalBottomSheet<HeraAction>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x552A0E10),
    builder: (context) => _ActionSheet(leading: leading, title: title, subtitle: subtitle, actions: actions),
  );
  if (chosen == null || !context.mounted) return;
  try {
    await chosen.run(context);
  } on Exception catch (e) {
    if (context.mounted) heraToast(context, '$e');
  }
}

class _ActionSheet extends StatelessWidget {
  const _ActionSheet({required this.leading, required this.title, required this.subtitle, required this.actions});

  final Widget leading;
  final String title;
  final String subtitle;
  final List<HeraAction> actions;

  @override
  Widget build(BuildContext context) => BackdropFilter(
    filter: ImageFilter.blur(sigmaX: 9, sigmaY: 9),
    child: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xEBF7F0E4), borderRadius: BorderRadius.circular(24), border: Border.all(color: Colors.white)),
          child: Material(
            color: Colors.transparent,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    leading,
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: hTitle(15)),
                          Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: hMono(11)),
                        ],
                      ),
                    ),
                    HeraRoundButton(icon: Icons.close_rounded, size: 32, color: Hc.sand, tooltip: 'Cerrar', onTap: () => Navigator.pop(context)),
                  ],
                ),
                const SizedBox(height: 8),
                const Divider(height: 1, color: Hc.sandLine),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        for (final action in actions)
                          HeraRow(
                            key: Key('action-${action.id}'),
                            leading: HeraIconBox(action.icon, color: action.danger ? Hc.pink : Hc.sand, iconColor: action.danger ? Hc.danger : Hc.wine, size: 34),
                            title: action.label,
                            subtitle: action.detail,
                            titleColor: action.danger ? Hc.danger : null,
                            trailing: action.danger ? null : const Icon(Icons.chevron_right_rounded, size: 18, color: Hc.muted),
                            onTap: () => Navigator.pop(context, action),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                HeraButton(key: const Key('action-done'), label: 'Listo', expand: true, onTap: () => Navigator.pop(context)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

// ---------- archivos e imágenes ----------

/// Abre un archivo: las imágenes, el PDF y el texto aquí dentro; lo demás, con otra app.
/// Con [protected] se pide el PIN si el bloqueo está puesto (lo que llega por el chat no lo pide).
Future<void> openFile(BuildContext context, PhoneFile file, {List<PhoneFile>? among, bool protected = true}) async {
  final state = HeraScope.of(context);
  if (protected && (!await ensureFilesUnlocked(context) || !context.mounted)) return;
  if (file.kind == FileKind.image && file.entry.canShow) {
    final list = among ?? [file];
    final at = list.indexWhere((f) => f.path == file.path);
    await heraPush<void>(context, ImageViewerScreen(images: at < 0 ? [file] : list, start: at < 0 ? 0 : at));
    return;
  }
  if (file.kind == FileKind.pdf) {
    await heraPush<void>(context, PdfScreen(file: file));
    return;
  }
  if (file.entry.isText) {
    await heraPush<void>(context, TextScreen(file: file));
    return;
  }
  if (!await state.library.source.open(file.path, file.mime) && context.mounted) heraToast(context, 'No hay ninguna app que abra este archivo.');
}

/// Las carpetas del teléfono como destino.
class PhoneDestinations implements MoveDestinations {
  PhoneDestinations(this.state);

  final HeraState state;

  String get _top => state.library.root ?? '/storage/emulated/0';

  MoveTarget _target(String path, int count) => MoveTarget(id: path, label: path == _top ? 'Almacenamiento' : shortPath(path), detail: count == 1 ? '1 archivo' : '$count archivos');

  @override
  MoveTarget get root => MoveTarget(id: _top, label: 'Almacenamiento', detail: 'La carpeta principal');

  @override
  Future<List<MoveTarget>> inside(MoveTarget parent) async => [for (final f in await state.library.folders(parent.id)) _target(f.path, f.count)];

  @override
  Future<MoveTarget> create(MoveTarget parent, String name) async => _target(await state.library.createFolder(parent.id, name), 0);
}

Widget _fileMoveScreen(HeraState state, PhoneFile file, {required bool copy}) => MoveScreen(
  destinations: PhoneDestinations(state),
  subject: file.name,
  detail: humanSize(file.size),
  place: shortPath(file.folderPath),
  icon: file.kind == FileKind.image ? Icons.image_rounded : Icons.description_rounded,
  count: '1 archivo',
  title: copy ? 'Copiar a carpeta' : 'Mover a carpeta',
  verb: copy ? 'Copiar' : 'Mover',
  onConfirm: (target) async {
    if (copy) {
      await state.library.copy(file, target.id);
      return 'Copiado en ${target.label}.';
    }
    await state.library.move(file, target.id);
    return 'Movido a ${target.label}.';
  },
);

Future<void> showFileActions(BuildContext context, PhoneFile file) async {
  if (!await ensureFilesUnlocked(context) || !context.mounted) return;
  final state = HeraScope.of(context);
  final library = state.library;
  return showActionSheet(
    context,
    leading: file.kind == FileKind.image ? PhoneThumb(file.path, size: 40) : fileIconBox(file.kind),
    title: file.name,
    subtitle: '${shortPath(file.folderPath)} · ${humanSize(file.size)}',
    actions: [
      HeraAction(
        id: 'share',
        icon: Icons.share_rounded,
        label: 'Compartir',
        detail: 'Mandarlo con otra app',
        run: (context) async {
          if (!await library.source.share(file.path, file.mime, file.name) && context.mounted) heraToast(context, 'No se pudo compartir.');
        },
      ),
      HeraAction(id: 'copy', icon: Icons.content_copy_rounded, label: 'Copiar', detail: 'Poner una copia en otra carpeta', run: (context) async => heraPush<void>(context, _fileMoveScreen(state, file, copy: true))),
      HeraAction(
        id: 'duplicate',
        icon: Icons.file_copy_rounded,
        label: 'Duplicar',
        detail: 'Crear una copia en esta carpeta',
        run: (context) async {
          await library.duplicate(file);
          if (context.mounted) heraToast(context, 'Copia creada.');
        },
      ),
      HeraAction(id: 'move', icon: Icons.drive_file_move_rounded, label: 'Mover a carpeta', detail: 'Organizar en otra ubicación', run: (context) async => heraPush<void>(context, _fileMoveScreen(state, file, copy: false))),
      HeraAction(
        id: 'rename',
        icon: Icons.edit_rounded,
        label: 'Renombrar',
        detail: 'Cambiar nombre del archivo',
        run: (context) async {
          final name = await heraAskText(context, title: 'Cambiar nombre', initial: file.name);
          if (name != null) await library.rename(file, name);
        },
      ),
      HeraAction(
        id: 'delete',
        icon: Icons.delete_rounded,
        label: 'Eliminar',
        detail: 'Quitar del almacenamiento del teléfono',
        danger: true,
        run: (context) async {
          if (!await heraConfirm(context, title: 'Eliminar', message: '¿Eliminar «${file.name}» del teléfono? No se puede deshacer.', accept: 'Eliminar')) return;
          await library.delete(file);
          if (context.mounted) heraToast(context, 'Eliminado.');
        },
      ),
    ],
  );
}

// ---------- canciones ----------

/// Las carpetas de la música como destino.
class MusicDestinations implements MoveDestinations {
  MusicDestinations(this.state);

  final HeraState state;

  String get _tree => state.music.settings.treeUri!;

  static IconData _icon(String name) {
    final key = name.toLowerCase();
    if (key.contains('favorit')) return Icons.favorite_border_rounded;
    if (key.contains('viaje')) return Icons.directions_car_rounded;
    return Icons.folder_rounded;
  }

  static String _songs(int count) => count == 1 ? '1 canción' : '$count canciones';

  @override
  MoveTarget get root => MoveTarget(id: _tree, label: musicRoot(state), detail: 'La carpeta de tu música');

  @override
  Future<List<MoveTarget>> inside(MoveTarget parent) async {
    final listing = await state.local.browse(parent.id == _tree ? null : parent.id);
    final folders = [...listing.folders]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return [for (final f in folders) MoveTarget(id: f.uri, label: '${parent.label}/${f.name}', detail: _songs(f.count), icon: _icon(f.name))];
  }

  @override
  Future<MoveTarget> create(MoveTarget parent, String name) async {
    final created = await state.local.createFolder(name, parentUri: parent.id == _tree ? null : parent.id, parentGiven: true);
    return MoveTarget(id: created.uri, label: '${parent.label}/${created.name}', detail: _songs(0), icon: _icon(created.name));
  }

  /// La dirección que entiende el reproductor: la raíz es `null`.
  String? folderOf(MoveTarget target) => target.id == _tree ? null : target.id;
}

/// ¿Hay carpeta de música elegida? Si no, se pide.
Future<bool> ensureMusicFolder(BuildContext context) async {
  final state = HeraScope.of(context);
  if (state.music.settings.hasTree) return true;
  try {
    final picked = await state.music.pickFolder();
    if (picked == null) return false;
    await state.music.updateSettings(state.music.settings.withTree(picked.uri, picked.name));
    await state.local.refresh();
    return true;
  } on TrackSaveException catch (e) {
    if (context.mounted) heraToast(context, e.message);
    return false;
  }
}

/// Mover (o copiar) una canción del teléfono a otra carpeta de la música.
Future<void> openSongMove(BuildContext context, Track track, {bool copy = false}) async {
  final state = HeraScope.of(context);
  if (!await ensureMusicFolder(context) || !context.mounted) return;
  final destinations = MusicDestinations(state);
  final parts = songParts(track);
  await heraPush<void>(
    context,
    MoveScreen(
      destinations: destinations,
      subject: parts.title,
      detail: [if (parts.artist != null) parts.artist!, humanSize(track.sizeBytes)].join(' · '),
      place: songFolder(state, track),
      title: copy ? 'Copiar a carpeta' : 'Mover a carpeta',
      verb: copy ? 'Copiar' : 'Mover',
      onConfirm: (target) async {
        if (copy) {
          await _copySong(state, track, destinations.folderOf(target));
          return 'Copiada en ${target.label}.';
        }
        final result = await state.local.move([track], toUri: destinations.folderOf(target));
        if (result.failures.isNotEmpty) throw TrackSaveException(result.failures.values.first);
        return 'Movida a ${target.label}.';
      },
    ),
  );
}

Future<void> _copySong(HeraState state, Track track, String? folder) async {
  final settings = state.music.settings;
  final bytes = await state.services.saver.readFile(track.localUri!);
  await state.services.saver.save(fileName: track.fileName, bytes: bytes, base: settings.base, folder: settings.folder, treeUri: settings.treeUri, dirUri: folder ?? '');
  await state.local.afterExternalSave(folder);
}

Future<void> showSongActions(BuildContext context, Track track) {
  final state = HeraScope.of(context);
  final parts = songParts(track);
  return showActionSheet(
    context,
    leading: const HeraIconBox.wine(Icons.music_note_rounded),
    title: parts.title,
    subtitle: '${songFolder(state, track)} · ${humanSize(track.sizeBytes)}',
    actions: [
      HeraAction(
        id: 'share',
        icon: Icons.share_rounded,
        label: 'Compartir',
        detail: 'Mandarla con otra app',
        run: (context) async {
          if (!await state.library.source.share(track.localUri!, 'audio/mpeg', track.fileName) && context.mounted) heraToast(context, 'No se pudo compartir.');
        },
      ),
      HeraAction(id: 'copy', icon: Icons.content_copy_rounded, label: 'Copiar', detail: 'Poner una copia en otra carpeta', run: (context) => openSongMove(context, track, copy: true)),
      HeraAction(id: 'move', icon: Icons.drive_file_move_rounded, label: 'Mover a carpeta', detail: 'Organizar en otra carpeta', run: (context) => openSongMove(context, track)),
      HeraAction(
        id: 'rename',
        icon: Icons.edit_rounded,
        label: 'Renombrar',
        detail: 'Cambiar nombre de la canción',
        run: (context) async {
          final name = await heraAskText(context, title: 'Cambiar nombre', initial: track.fileName);
          if (name != null) await state.local.renameTrack(track, name);
        },
      ),
      HeraAction(
        id: 'delete',
        icon: Icons.delete_rounded,
        label: 'Eliminar',
        detail: 'Quitar del teléfono',
        danger: true,
        run: (context) async {
          if (!await heraConfirm(context, title: 'Eliminar', message: '¿Eliminar «${parts.title}» del teléfono? No se puede deshacer.', accept: 'Eliminar')) return;
          if (state.player.current?.id == track.id) await state.player.stop();
          final result = await state.local.delete([track]);
          if (result.failures.isNotEmpty) throw VaultException(result.failures.values.first);
          if (context.mounted) heraToast(context, 'Eliminada.');
        },
      ),
    ],
  );
}
