import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/bridge.dart';
import '../../state/bridge_controller.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';

/// Las carpetas (y, si se piden, los archivos) de la PC **dentro del panel del chat**, para abrir un proyecto o mencionar algo de él. Cada
/// paso se lo pide a Kyora de escritorio (tarda un momento). Se entra tocando una carpeta y se sube con «..»; con `floor`, no se sube más
/// arriba de esa carpeta (al mencionar, la del proyecto).
class PcBrowser extends StatefulWidget {
  const PcBrowser({
    super.key,
    required this.bridge,
    required this.title,
    required this.pickLabel,
    required this.onPick,
    this.start = '',
    this.floor,
    this.files = false,
    this.onCancel,
    this.onNewFolder,
  });

  final BridgeController bridge;
  final String title;

  /// El botón que elige la carpeta en la que se está («Abrir este proyecto», «Mencionar esta carpeta»).
  final String pickLabel;

  /// Se eligió una carpeta (o, con `files`, un archivo tocándolo).
  final ValueChanged<String> onPick;
  final String start;
  final String? floor;
  final bool files;
  final VoidCallback? onCancel;

  /// «Nueva carpeta» dentro de la que se está (para un proyecto nuevo). Sin él no hay botón.
  final ValueChanged<String>? onNewFolder;

  @override
  State<PcBrowser> createState() => _PcBrowserState();
}

class _PcBrowserState extends State<PcBrowser> {
  PcFolderList? _list;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open(widget.start));
  }

  Future<void> _open(String path) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final seen = await widget.bridge.browse(path, files: widget.files);
    if (!mounted) return;
    if (seen.list == null && path.isNotEmpty && _list == null && widget.floor == null) return _open(''); // ya no está: las unidades
    setState(() {
      _loading = false;
      _error = seen.error;
      if (seen.list != null) _list = seen.list;
    });
  }

  bool get _atFloor {
    final floor = widget.floor;
    final list = _list;
    return floor != null && list != null && pathInside(floor, list.path);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final list = _list;
    final canUp = list?.parent != null && !_atFloor;
    final here = list == null || list.path.isEmpty ? 'Unidades de la PC' : list.path;
    return Column(
      key: const Key('pc-browser'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            HoloIcon(HoloGlyph.folder, size: 15, color: c.accent),
            const SizedBox(width: 8),
            Text(widget.title.toUpperCase(), style: Holo.label(size: 11, color: c.accent)),
            const SizedBox(width: 10),
            Expanded(child: Text(here, key: const Key('pc-browser-path'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.mono(size: 11, color: c.dim))),
            if (_loading) Text('…', style: Holo.label(size: 12, color: c.dim, glow: false)),
          ],
        ),
        const SizedBox(height: 4),
        const HoloLine(glow: false),
        Expanded(
          child: _loading && list == null
              ? Center(child: Text('PREGUNTANDO A LA PC…', style: Holo.label(size: 11, color: c.dim, glow: false)))
              : ListView(
                  padding: const EdgeInsets.only(top: 4),
                  children: [
                    if (canUp) _row(context, key: 'pc-browser-up', glyph: HoloGlyph.back, label: '..', onTap: () => unawaited(_open(list!.parent!))),
                    for (var i = 0; i < (list?.dirs.length ?? 0); i++)
                      _row(context, key: 'pc-browser-dir-$i', glyph: HoloGlyph.folder, label: list!.dirs[i].name, onTap: () => unawaited(_open(list.dirs[i].path))),
                    for (var i = 0; i < (list?.files.length ?? 0); i++)
                      _row(context, key: 'pc-browser-file-$i', glyph: HoloGlyph.file, label: list!.files[i].name, onTap: () => widget.onPick(list.files[i].path)),
                    if (list != null && list.dirs.isEmpty && list.files.isEmpty)
                      Padding(padding: const EdgeInsets.all(12), child: Text(widget.files ? 'Vacía.' : 'Sin carpetas dentro.', style: Holo.text(size: 13, color: c.dim))),
                  ],
                ),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_error!, key: const Key('pc-browser-error'), style: Holo.text(size: 13, color: c.warn))),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 6,
          children: [
            if (widget.onCancel != null) HoloTextButton(key: const Key('pc-browser-cancel'), label: 'Cancelar', onTap: widget.onCancel),
            if (widget.onNewFolder != null)
              HoloTextButton(
                key: const Key('pc-browser-new'),
                label: 'Nueva carpeta',
                glyph: HoloGlyph.plus,
                onTap: list == null || list.path.isEmpty || _loading ? null : () => widget.onNewFolder!(list.path),
              ),
            HoloTextButton(
              key: const Key('pc-browser-pick'),
              label: widget.pickLabel,
              primary: true,
              onTap: list == null || list.path.isEmpty || _loading || (widget.floor != null && pathInside(widget.floor!, list.path)) ? null : () => widget.onPick(list.path),
            ),
          ],
        ),
      ],
    );
  }

  Widget _row(BuildContext context, {required String key, required HoloGlyph glyph, required String label, required VoidCallback onTap}) {
    final c = context.colors;
    return HoloTap(
      key: Key(key),
      onTap: _loading ? null : onTap,
      builder: (context, pressed) => Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(color: pressed ? c.accent.withValues(alpha: 0.16) : Colors.transparent, borderRadius: BorderRadius.circular(8)),
        child: Row(
          children: [
            HoloIcon(glyph, size: 16, color: glyph == HoloGlyph.file ? c.dim : c.accent),
            const SizedBox(width: 10),
            Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 14, color: c.ink))),
          ],
        ),
      ),
    );
  }
}
