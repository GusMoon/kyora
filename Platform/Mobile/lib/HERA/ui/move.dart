/// **Mover a carpeta** (o copiar): la misma pantalla para canciones, imágenes y archivos. Se ve qué se mueve, se elige la carpeta de
/// destino (entrando en las de dentro si hace falta), se puede crear una nueva y se confirma.
library;

import 'package:flutter/material.dart';

import '../theme/widgets.dart';
import 'shell.dart';

/// Una carpeta de destino.
class MoveTarget {
  const MoveTarget({required this.id, required this.label, required this.detail, this.hasInside = true, this.icon = Icons.folder_rounded});

  /// Su dirección (ruta o `content://`).
  final String id;

  /// Cómo se enseña: «/Música/Indie».
  final String label;
  final String detail;

  /// ¿Se puede entrar a ver sus carpetas?
  final bool hasInside;
  final IconData icon;
}

/// De dónde salen las carpetas.
abstract class MoveDestinations {
  /// La carpeta de partida (también es un destino).
  MoveTarget get root;

  /// Las carpetas que hay dentro de [parent].
  Future<List<MoveTarget>> inside(MoveTarget parent);

  /// Crea una carpeta dentro de [parent].
  Future<MoveTarget> create(MoveTarget parent, String name);
}

class MoveScreen extends StatefulWidget {
  const MoveScreen({
    super.key,
    required this.destinations,
    required this.subject,
    required this.detail,
    required this.onConfirm,
    this.place,
    this.icon = Icons.music_note_rounded,
    this.count = '1 pista',
    this.title = 'Mover a carpeta',
    this.verb = 'Mover',
  });

  final MoveDestinations destinations;

  /// Qué se mueve: nombre, detalle y dónde está ahora.
  final String subject;
  final String detail;
  final String? place;
  final IconData icon;
  final String count;
  final String title;
  final String verb;

  /// Hace el cambio y devuelve el aviso. Si lanza, se enseña el fallo y la pantalla sigue.
  final Future<String> Function(MoveTarget target) onConfirm;

  @override
  State<MoveScreen> createState() => _MoveScreenState();
}

class _MoveScreenState extends State<MoveScreen> {
  late final List<MoveTarget> _path = [widget.destinations.root];
  List<MoveTarget>? _folders;
  MoveTarget? _chosen;
  String? _error;
  bool _busy = false;

  MoveTarget get _here => _path.last;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final here = _here;
    setState(() {
      _folders = null;
      _error = null;
    });
    try {
      final folders = await widget.destinations.inside(here);
      if (mounted && _here == here) setState(() => _folders = folders);
    } on Exception catch (e) {
      if (mounted && _here == here) {
        setState(() {
          _folders = const [];
          _error = '$e';
        });
      }
    }
  }

  void _open(MoveTarget folder) {
    _path.add(folder);
    _chosen = null;
    _load();
  }

  void _up() {
    _path.removeLast();
    _chosen = null;
    _load();
  }

  Future<void> _newFolder() async {
    final name = await heraAskText(context, title: 'Nueva carpeta', hint: 'Nombre', accept: 'Crear');
    if (name == null || !mounted) return;
    try {
      final created = await widget.destinations.create(_here, name);
      await _load();
      if (mounted) setState(() => _chosen = created);
    } on Exception catch (e) {
      if (mounted) heraToast(context, '$e');
    }
  }

  Future<void> _confirm(MoveTarget target) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final notice = await widget.onConfirm(target);
      if (!mounted) return;
      heraToast(context, notice);
      Navigator.of(context).pop(true);
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      heraToast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final folders = _folders;
    // sin elegir nada, el destino es la carpeta que se está mirando
    final target = _chosen ?? _here;
    return PopScope(
      canPop: _path.length == 1,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _up();
      },
      child: HeraScaffold(
        header: HeraBackHeader(widget.title, trailing: HeraTag(widget.count)),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            HeraCard(
              sand: true,
              child: Row(
                children: [
                  HeraIconBox.wine(widget.icon, size: 46),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.subject, maxLines: 2, overflow: TextOverflow.ellipsis, style: hTitle(15)),
                        Text(widget.detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(12, color: Hc.muted)),
                        if (widget.place != null) Text(widget.place!, maxLines: 1, overflow: TextOverflow.ellipsis, style: hMono(11, color: Hc.wine)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            HeraSection(
              'Elige la carpeta de destino',
              trailing: HeraButton(key: const Key('move-new'), label: 'Nueva', icon: Icons.create_new_folder_rounded, small: true, soft: true, onTap: _newFolder),
            ),
            if (_path.length > 1)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    HeraRoundButton(icon: Icons.arrow_upward_rounded, size: 32, tooltip: 'Subir de carpeta', onTap: _up),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_here.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: hMono(12, color: Hc.wine))),
                  ],
                ),
              ),
            if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: hBody(13, color: Hc.danger))),
            if (folders == null)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
            else
              HeraList(
                children: [
                  _row(_here, open: null),
                  for (final folder in folders) _row(folder, open: folder.hasInside ? () => _open(folder) : null),
                ],
              ),
            const SizedBox(height: 14),
            HeraButton(
              key: const Key('move-confirm'),
              label: _busy ? 'Un momento…' : '${widget.verb} a ${target.label}',
              expand: true,
              onTap: _busy || folders == null ? null : () => _confirm(target),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(MoveTarget folder, {VoidCallback? open}) {
    final chosen = (_chosen ?? _here).id == folder.id;
    return HeraRow(
      key: Key('move-target-${folder.id}'),
      selected: chosen,
      leading: chosen ? HeraIconBox.wine(folder.icon) : HeraIconBox.sand(folder.icon),
      title: folder.label,
      subtitle: folder.detail,
      onTap: () => setState(() => _chosen = folder),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (open != null)
            IconButton(key: Key('move-open-${folder.id}'), tooltip: 'Abrir carpeta', onPressed: open, icon: const Icon(Icons.chevron_right_rounded, color: Hc.muted)),
          Icon(chosen ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: chosen ? Hc.wine : Hc.sandLine),
        ],
      ),
    );
  }
}
