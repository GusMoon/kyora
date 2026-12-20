import 'package:flutter/material.dart';

import '../../data/gesture_settings.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';
import '../widgets/hack_text.dart';
import '../widgets/two_finger_sweep.dart';

/// Una carpeta o un archivo del navegador (del teléfono o del servidor), ya en palabras.
class NavEntry {
  const NavEntry({required this.id, required this.name, required this.isDir, this.glyph, this.size, this.date, this.type = '', this.origin, this.place, this.count});

  final String id;
  final String name;
  final bool isDir;

  /// El icono (por defecto, carpeta o archivo).
  final HoloGlyph? glyph;
  final String? size;
  final String? date;

  /// «Imagen», «Carpeta», «PDF»…
  final String type;

  /// De dónde vino (en el servidor: «PC», «móvil»).
  final String? origin;

  /// En qué dispositivos está: «Este cel», «Servidor + PC», «Solo servidor».
  final String? place;

  /// En una carpeta: cuántas cosas tiene (si se sabe).
  final int? count;

  HoloGlyph get icon => glyph ?? (isDir ? HoloGlyph.folder : HoloGlyph.file);
}

/// Una carpeta de la columna de la izquierda (un almacenamiento, una favorita, una parte del servidor, una carpeta hermana), con lo que
/// ocupa si se sabe.
class NavSource {
  const NavSource({required this.label, this.subtitle = '', this.ratio, this.glyph = HoloGlyph.folder});

  final String label;
  final String subtitle;
  final double? ratio;
  final HoloGlyph glyph;
}

/// Una acción (de la información de un elemento o de la cabecera de la lista).
class NavAction {
  const NavAction({required this.label, required this.glyph, required this.onTap, this.danger = false, this.primary = false});

  final String label;
  final HoloGlyph glyph;
  final VoidCallback onTap;
  final bool danger;
  final bool primary;
}

/// El **navegador** de Archivos y del Servidor, en tres partes:
///
/// 1. **La izquierda**, justo debajo de la marca: el rótulo **LOCAL** o **SERVIDOR** (tocarlo cambia al otro) y, debajo, las carpetas en
///    forma de carpeta: en la raíz, las principales (el almacenamiento interno, la tarjeta y las favoritas; o Servidor y Música); dentro de
///    una carpeta, ella y las de su mismo nivel, con la de arriba para volver.
/// 2. **El centro**, despejado: el modelo del holograma girando y, encima, lo que se abrió (una imagen, un PDF, un texto, un vídeo, un audio)
///    o la información de lo que se mantuvo pulsado.
/// 3. **La derecha**: la lista de lo que hay en la carpeta elegida. Tocar una carpeta entra; tocar un archivo lo enseña en el centro;
///    mantenerlo enseña su información.
class FileNavigator extends StatefulWidget {
  const FileNavigator({
    super.key,
    required this.side,
    required this.folders,
    required this.heading,
    required this.entries,
    required this.onOpen,
    required this.model,
    this.onSide,
    this.folder,
    this.onFolder,
    this.onFolderHold,
    this.parent,
    this.onParent,
    this.onHold,
    this.active,
    this.stage,
    this.picked = const {},
    this.onPick,
    this.onSweep,
    this.onReset,
    this.toolbar = const [],
    this.loading = false,
    this.error,
    this.empty = 'No hay nada aquí.',
    this.notice,
  });

  /// «LOCAL» o «SERVIDOR»: el rótulo de arriba a la izquierda. Tocarlo ([onSide]) cambia al otro.
  final String side;
  final VoidCallback? onSide;

  /// Las carpetas de la izquierda, cuál está elegida (`null` = ninguna) y qué hacer al tocar o mantener una.
  final List<NavSource> folders;
  final int? folder;
  final ValueChanged<int>? onFolder;
  final ValueChanged<int>? onFolderHold;

  /// La carpeta de arriba (dentro de una carpeta): se ve sobre las de la izquierda y tocarla sube.
  final String? parent;
  final VoidCallback? onParent;

  /// El nombre de la carpeta cuya lista se ve a la derecha.
  final String heading;
  final List<NavEntry> entries;

  /// Tocar una fila (una carpeta entra, un archivo se ve en el centro).
  final ValueChanged<NavEntry> onOpen;

  /// Mantener una fila: su información en el centro.
  final ValueChanged<NavEntry>? onHold;

  /// El `id` de lo que se ve en el centro (su fila va encendida).
  final String? active;

  /// El modelo del holograma del centro (girando; se apaga cuando hay algo encima).
  final Widget model;

  /// Lo que se ve en el centro, encima del modelo (`null` = el centro despejado).
  final Widget? stage;

  /// Las filas elegidas (por `id`): con alguna, tocar una la elige o la quita (`onPick`), y dos dedos eligen las que pasan (`onSweep`).
  final Set<String> picked;
  final ValueChanged<NavEntry>? onPick;
  final ValueChanged<NavEntry>? onSweep;

  /// Cuando cambia la carpeta o el lado: las elegidas ya no valen.
  final VoidCallback? onReset;

  /// Las acciones de la carpeta, en la cabecera de la lista.
  final List<NavAction> toolbar;
  final bool loading;
  final String? error;
  final String empty;

  /// Un aviso encima de la lista (sin sesión, sin permiso…), con su botón si hace falta.
  final Widget? notice;

  /// El ancho de la columna de la izquierda y el de la lista de la derecha (el centro se queda con lo demás).
  static const sideWidth = 176.0;
  static const listWidth = 290.0;

  /// El alto de cada fila de la lista.
  static const rowHeight = 36.0;

  /// Lo encendido que se ve el modelo del centro: solo, y con algo encima.
  static const modelOpacity = 0.62;
  static const modelUnderStage = 0.1;

  @override
  State<FileNavigator> createState() => _FileNavigatorState();
}

class _FileNavigatorState extends State<FileNavigator> {
  final _list = ScrollController();

  String get _place => '${widget.side}|${widget.parent}|${widget.heading}';
  late String _shownPlace = _place;

  @override
  void didUpdateWidget(covariant FileNavigator old) {
    super.didUpdateWidget(old);
    // en otra carpeta (o en el otro lado) la lista empieza arriba y las elegidas ya no valen
    if (_place != _shownPlace) {
      if (widget.picked.isNotEmpty) widget.onReset?.call();
      _shownPlace = _place;
      if (_list.hasClients) _list.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  void _tapRow(NavEntry entry) {
    if (widget.picked.isNotEmpty && widget.onPick != null) return widget.onPick!(entry);
    widget.onOpen(entry);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const Key('file-navigator'),
      // la izquierda empieza donde empieza la marca de arriba
      padding: const EdgeInsets.fromLTRB(22, 0, 12, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: FileNavigator.sideWidth, child: _side(context)),
          const SizedBox(width: 12),
          Expanded(child: _center(context)),
          const SizedBox(width: 12),
          SizedBox(width: FileNavigator.listWidth, child: _listPart(context)),
        ],
      ),
    );
  }

  // ---------- 1. la izquierda ----------

  Widget _side(BuildContext context) {
    final c = context.colors;
    final hold = widget.onFolderHold != null && GestureScope.of(context).isOn(Gesture.sourceHold);
    return Column(
      key: const Key('nav-side'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // LOCAL ⇄ SERVIDOR: tocarlo cambia de lado
        Align(
          alignment: Alignment.centerLeft,
          child: GestureDetector(
            key: const Key('files-side'),
            behavior: HitTestBehavior.opaque,
            onTap: widget.onSide,
            child: Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 4, right: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  HackText(widget.side, textKey: const Key('files-side-label'), style: Holo.label(size: 15, color: c.ink, weight: 800, spacing: 1.8)),
                  if (widget.onSide != null) ...[const SizedBox(width: 8), CustomPaint(size: const Size(14, 10), painter: _SwapPainter(c.accent))],
                ],
              ),
            ),
          ),
        ),
        if (widget.parent != null)
          _ParentRow(key: const Key('nav-parent'), label: widget.parent!, onTap: widget.onParent),
        const SizedBox(height: 2),
        Expanded(
          child: widget.folders.isEmpty
              ? const SizedBox.shrink()
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 4),
                  itemCount: widget.folders.length,
                  itemBuilder: (context, i) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: _FolderTab(
                      key: Key('nav-folder-$i'),
                      source: widget.folders[i],
                      selected: i == widget.folder,
                      onTap: widget.onFolder == null ? null : () => widget.onFolder!(i),
                      onLongPress: hold ? () => widget.onFolderHold!(i) : null,
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  // ---------- 2. el centro ----------

  Widget _center(BuildContext context) {
    final stage = widget.stage;
    return Stack(
      key: const Key('nav-center'),
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: AnimatedOpacity(
            key: const Key('nav-model'),
            duration: Holo.medium,
            opacity: stage == null ? FileNavigator.modelOpacity : FileNavigator.modelUnderStage,
            child: widget.model,
          ),
        ),
        AnimatedSwitcher(duration: Holo.medium, child: stage ?? const SizedBox.shrink(key: Key('nav-stage-empty'))),
      ],
    );
  }

  // ---------- 3. la lista ----------

  Widget _listPart(BuildContext context) {
    final c = context.colors;
    final entries = widget.entries;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // la carpeta, cuántas cosas tiene y sus acciones
        SizedBox(
          height: 32,
          child: Row(
            children: [
              Expanded(
                child: HackText(widget.heading.toUpperCase(), textKey: const Key('nav-heading'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 11.5, color: c.ink)),
              ),
              const SizedBox(width: 6),
              Text('${entries.length}', key: const Key('nav-count'), style: Holo.mono(size: 11, color: c.dim)),
              for (final a in widget.toolbar)
                Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: HoloIconButton(key: Key('nav-tool-${a.label}'), size: 30, icon: HoloIcon(a.glyph, size: 14, color: a.danger ? c.warn : c.ink), onTap: a.onTap, tooltip: a.label),
                ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        SizedBox(height: 5, child: CustomPaint(painter: _HazardPainter(c.accent))),
        if (widget.notice != null) Padding(padding: const EdgeInsets.only(top: 6), child: widget.notice),
        const SizedBox(height: 4),
        Expanded(
          child: widget.loading && entries.isEmpty
              ? Center(child: Text('LEYENDO…', style: Holo.label(size: 12, color: c.dim)))
              : widget.error != null && entries.isEmpty
              ? Center(child: Padding(padding: const EdgeInsets.all(12), child: Text(widget.error!, textAlign: TextAlign.center, style: Holo.text(size: 13.5, color: c.warn))))
              : entries.isEmpty
              ? Center(child: Text(widget.empty, key: const Key('nav-empty'), textAlign: TextAlign.center, style: Holo.text(size: 13.5, color: c.dim)))
              : TwoFingerSweep(
                  enabled: widget.onSweep != null && GestureScope.of(context).isOn(Gesture.filesMultiSelect),
                  onSweep: (i) => widget.onSweep!(widget.entries[i]),
                  child: ListView.builder(
                    key: const Key('nav-list'),
                    controller: _list,
                    padding: EdgeInsets.zero,
                    itemExtent: FileNavigator.rowHeight,
                    itemCount: entries.length,
                    itemBuilder: (context, i) => SweepRow(
                      index: i,
                      child: _ListRow(
                        key: Key('nav-row-$i'),
                        number: i + 1,
                        entry: entries[i],
                        active: entries[i].id == widget.active,
                        picked: widget.picked.contains(entries[i].id),
                        onTap: () => _tapRow(entries[i]),
                        onLongPress: widget.onHold == null || !GestureScope.of(context).isOn(Gesture.fileHold) ? null : () => widget.onHold!(entries[i]),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

/// Una carpeta de la izquierda, con forma de carpeta (la pestaña arriba a la izquierda): su icono, su nombre y, si se sabe, lo que ocupa. La
/// elegida va encendida.
class _FolderTab extends StatelessWidget {
  const _FolderTab({super.key, required this.source, required this.selected, this.onTap, this.onLongPress});

  final NavSource source;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  static const tab = 6.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = source;
    final body = HoloTap(
      onTap: onTap,
      onLongPress: onLongPress,
      builder: (context, pressed) => CustomPaint(
        painter: _FolderPainter(color: c.accent, on: selected, pressed: pressed),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, tab + 7, 8, 7),
          child: Row(
            children: [
              HoloIcon(s.glyph, size: 15, color: selected ? c.accent : c.dim, glow: selected),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(s.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 12.5, weight: selected ? FontWeight.w700 : FontWeight.w500, color: selected ? c.ink : c.ink.withValues(alpha: 0.82))),
                    if (s.ratio != null) ...[
                      const SizedBox(height: 4),
                      SizedBox(
                        height: 2,
                        child: Stack(
                          children: [
                            Container(color: c.accent.withValues(alpha: 0.2)),
                            FractionallySizedBox(widthFactor: s.ratio!.clamp(0.0, 1.0), child: Container(color: selected ? c.accent : c.dim)),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return s.subtitle.isEmpty ? body : Tooltip(message: '${s.label}\n${s.subtitle}', child: body);
  }
}

/// El contorno de una carpeta: la pestaña arriba a la izquierda y el cuerpo con esquinas redondeadas; encendida, con relleno del acento.
class _FolderPainter extends CustomPainter {
  _FolderPainter({required this.color, required this.on, required this.pressed});

  final Color color;
  final bool on;
  final bool pressed;

  @override
  void paint(Canvas canvas, Size size) {
    const t = _FolderTab.tab;
    const r = 6.0;
    final w = size.width;
    final h = size.height;
    final tabWidth = (w * 0.38).clamp(36.0, 70.0);
    final path = Path()
      ..moveTo(0.5, t + r)
      ..lineTo(0.5, r)
      ..quadraticBezierTo(0.5, 0.5, r, 0.5)
      ..lineTo(tabWidth - 4, 0.5)
      ..lineTo(tabWidth + 4, t)
      ..lineTo(w - r, t)
      ..quadraticBezierTo(w - 0.5, t, w - 0.5, t + r)
      ..lineTo(w - 0.5, h - r)
      ..quadraticBezierTo(w - 0.5, h - 0.5, w - r, h - 0.5)
      ..lineTo(r, h - 0.5)
      ..quadraticBezierTo(0.5, h - 0.5, 0.5, h - r)
      ..close();
    final fill = on ? 0.18 : (pressed ? 0.12 : 0.03);
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: fill), color.withValues(alpha: fill * 0.35)],
        ).createShader(Offset.zero & size),
    );
    if (on) {
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: 0.28)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: on ? 0.95 : 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = on ? 1.3 : 1,
    );
  }

  @override
  bool shouldRepaint(covariant _FolderPainter old) => old.color != color || old.on != on || old.pressed != pressed;
}

/// La carpeta de arriba, sobre las de la izquierda: «‹ NOMBRE». Tocarla sube.
class _ParentRow extends StatelessWidget {
  const _ParentRow({super.key, required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: [
            HoloIcon(HoloGlyph.back, size: 12, color: c.accent, glow: false),
            const SizedBox(width: 6),
            Expanded(child: Text(label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 10, color: c.dim, glow: false, spacing: 1.2))),
          ],
        ),
      ),
    );
  }
}

/// Una fila de la lista: número, icono, nombre y lo que mide (o cuántas cosas tiene). La que se ve en el centro va encendida.
class _ListRow extends StatelessWidget {
  const _ListRow({super.key, required this.number, required this.entry, required this.active, required this.onTap, this.onLongPress, this.picked = false});

  final int number;
  final NavEntry entry;
  final bool active;
  final bool picked;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final on = active || picked;
    final color = on ? c.accent : c.ink;
    final meta = entry.isDir ? (entry.count == null ? null : '${entry.count}') : entry.size;
    return HoloTap(
      onTap: onTap,
      onLongPress: onLongPress,
      builder: (context, pressed) => Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: c.accent.withValues(alpha: on ? 0.14 : (pressed ? 0.1 : 0)),
          border: Border(left: BorderSide(color: on ? c.accent : Colors.transparent, width: 2)),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          children: [
            SizedBox(width: 24, child: Text('$number'.padLeft(2, '0'), style: Holo.mono(size: 10.5, color: on ? c.accent : c.dim))),
            HoloIcon(entry.icon, size: 15, color: on ? c.accent : c.dim, glow: false),
            const SizedBox(width: 8),
            Expanded(
              child: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 13, weight: on ? FontWeight.w700 : FontWeight.w500, color: color)),
            ),
            if (meta != null) ...[const SizedBox(width: 6), Text(meta, style: Holo.mono(size: 10.5, color: on ? c.accent : c.dim))],
            if (picked) ...[const SizedBox(width: 6), HoloIcon(HoloGlyph.check, key: Key('nav-picked-$number'), size: 13, color: c.accent, glow: false)],
            if (entry.isDir) ...[const SizedBox(width: 4), HoloIcon(HoloGlyph.forward, size: 11, color: c.dim, glow: false)],
          ],
        ),
      ),
    );
  }
}

/// Las dos flechas de «cambiar» junto al rótulo LOCAL / SERVIDOR.
class _SwapPainter extends CustomPainter {
  _SwapPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final w = size.width;
    final h = size.height;
    // arriba hacia la derecha, abajo hacia la izquierda
    canvas.drawLine(Offset(1, h * 0.28), Offset(w - 1, h * 0.28), paint);
    canvas.drawPath(Path()..moveTo(w - 4, h * 0.28 - 3)..lineTo(w - 1, h * 0.28)..lineTo(w - 4, h * 0.28 + 3), paint);
    canvas.drawLine(Offset(w - 1, h * 0.75), Offset(1, h * 0.75), paint);
    canvas.drawPath(Path()..moveTo(4, h * 0.75 - 3)..lineTo(1, h * 0.75)..lineTo(4, h * 0.75 + 3), paint);
  }

  @override
  bool shouldRepaint(covariant _SwapPainter old) => old.color != color;
}

/// La franja de rayas diagonales de aviso (como la de la cabecera de la referencia), tenue.
class _HazardPainter extends CustomPainter {
  _HazardPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final paint = Paint()..color = color.withValues(alpha: 0.28);
    for (var x = -size.height; x < size.width; x += 14) {
      canvas.drawPath(
        Path()
          ..moveTo(x, size.height)
          ..lineTo(x + 7, size.height)
          ..lineTo(x + 7 + size.height, 0)
          ..lineTo(x + size.height, 0)
          ..close(),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HazardPainter old) => old.color != color;
}

/// Pregunta «¿seguro?» con el menú del holograma (dos opciones). `true` si se confirma.
Future<bool> confirmHolo(BuildContext context, {required String title, String? subtitle, String yes = 'Borrar'}) async {
  final answer = await showHoloMenu<bool>(
    context,
    title: title,
    subtitle: subtitle,
    items: [
      HoloMenuItem(value: true, label: yes, glyph: HoloGlyph.trash, danger: true),
      const HoloMenuItem(value: false, label: 'Cancelar', glyph: HoloGlyph.close),
    ],
  );
  return answer ?? false;
}
