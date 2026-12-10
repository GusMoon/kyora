import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

/// Una fuente del panel de la derecha (una carpeta del teléfono, una parte del servidor), con lo que ocupa si se sabe.
class NavSource {
  const NavSource({required this.label, this.subtitle = '', this.ratio, this.glyph = HoloGlyph.storage});

  final String label;
  final String subtitle;
  final double? ratio;
  final HoloGlyph glyph;
}

/// Una acción (de la ficha de un elemento o de la barra de arriba).
class NavAction {
  const NavAction({required this.label, required this.glyph, required this.onTap, this.danger = false, this.primary = false});

  final String label;
  final HoloGlyph glyph;
  final VoidCallback onTap;
  final bool danger;
  final bool primary;
}

/// El **navegador** de archivos del Server, en dos partes (el modelo elegido gira de fondo, detrás):
///
/// 1. **La ruleta**, en medio: las carpetas y archivos en una rueda que se gira con el dedo; el del centro es el elegido (encendido, entre
///    dos marcas). Tocar el elegido lo abre (una carpeta entra, un archivo se abre) y tocar otro lo trae al centro. Arriba, la ruta (tocar
///    un tramo vuelve a él), «4 / 8» y las acciones de la carpeta.
/// 2. **El panel de la derecha**: arriba el cambio entre **Local y Servidor** y las fuentes (las carpetas del teléfono, las partes del
///    servidor; mantener una abre sus opciones) y debajo **la ficha** del elegido: su tipo, su nombre, una vista previa, sus datos y sus
///    acciones.
class FileNavigator extends StatefulWidget {
  const FileNavigator({
    super.key,
    required this.title,
    required this.sources,
    required this.source,
    required this.trail,
    required this.entries,
    required this.onOpen,
    required this.onCrumb,
    required this.onBack,
    this.onSource,
    this.onSourceHold,
    this.picked = const {},
    this.onPick,
    this.onSweep,
    this.onReset,
    this.modes = const [],
    this.mode = 0,
    this.onMode,
    this.actionsFor,
    this.preview,
    this.toolbar = const [],
    this.loading = false,
    this.error,
    this.empty = 'No hay nada aquí.',
    this.notice,
  });

  /// «LOCAL» o «SERVIDOR».
  final String title;
  final List<NavSource> sources;
  final int source;
  final ValueChanged<int>? onSource;

  /// Mantener una fuente (quitar una favorita, cambiarle el orden…).
  final ValueChanged<int>? onSourceHold;

  /// Las filas elegidas (por `id`): con alguna, tocar una la elige o la quita (`onPick`), y dos dedos eligen las que pasan (`onSweep`).
  final Set<String> picked;
  final ValueChanged<NavEntry>? onPick;
  final ValueChanged<NavEntry>? onSweep;

  /// Cuando cambia la carpeta o la fuente: las elegidas ya no valen.
  final VoidCallback? onReset;

  /// Los modos entre los que se cambia desde el panel de la derecha («LOCAL», «SERVIDOR»), el de ahora y qué hacer al tocar otro.
  final List<String> modes;
  final int mode;
  final ValueChanged<int>? onMode;

  /// La ruta dentro de la fuente (sin la fuente). Vacía = en su raíz.
  final List<String> trail;
  final List<NavEntry> entries;

  final ValueChanged<NavEntry> onOpen;

  /// Volver a un tramo de la ruta (0 = la raíz de la fuente).
  final ValueChanged<int> onCrumb;

  /// Volver a la escena del Server.
  final VoidCallback onBack;

  final List<NavAction> Function(NavEntry entry)? actionsFor;
  final Widget? Function(NavEntry entry)? preview;
  final List<NavAction> toolbar;
  final bool loading;
  final String? error;
  final String empty;

  /// Un aviso encima de la ruleta (sin sesión, sin permiso…), con su botón si hace falta.
  final Widget? notice;

  /// El ancho del panel de la derecha (el modelo de fondo se centra en lo que queda a su izquierda).
  static const panelWidth = 268.0;

  /// El alto de cada fila de la ruleta.
  static const rowHeight = 42.0;

  @override
  State<FileNavigator> createState() => _FileNavigatorState();
}

class _FileNavigatorState extends State<FileNavigator> {
  int _selected = 0;
  final _wheel = FixedExtentScrollController();

  String get _place => '${widget.source}|${widget.trail.join('/')}|${widget.title}';
  late String _shownPlace = _place;

  @override
  void didUpdateWidget(covariant FileNavigator old) {
    super.didUpdateWidget(old);
    // en otra carpeta (o fuente) se empieza por el primero; si solo cambió la lista, se queda dentro de lo que hay
    if (_place != _shownPlace) {
      if (widget.picked.isNotEmpty) widget.onReset?.call();
      _shownPlace = _place;
      _selected = 0;
      if (_wheel.hasClients) _wheel.jumpToItem(0);
    } else if (_selected >= widget.entries.length) {
      _selected = math.max(0, widget.entries.length - 1);
    }
  }

  @override
  void dispose() {
    _wheel.dispose();
    super.dispose();
  }

  void _onWheel(int index) {
    if (index == _selected || index < 0 || index >= widget.entries.length) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _selected = index);
  }

  /// Tocar una fila: la del centro se abre; otra se trae al centro.
  void _tapRow(int index) {
    if (widget.picked.isNotEmpty && widget.onPick != null) return widget.onPick!(widget.entries[index]);
    if (index == _selected) return widget.onOpen(widget.entries[index]);
    if (_wheel.hasClients) {
      unawaited(_wheel.animateToItem(index, duration: Holo.fast, curve: Curves.easeOutCubic));
    } else {
      _onWheel(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    final selected = entries.isEmpty ? null : entries[_selected.clamp(0, entries.length - 1)];
    return Padding(
      key: const Key('file-navigator'),
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _center(context)),
          const SizedBox(width: 10),
          SizedBox(width: FileNavigator.panelWidth, child: _panel(context, selected)),
        ],
      ),
    );
  }

  // ---------- 1. la ruleta ----------

  Widget _center(BuildContext context) {
    final c = context.colors;
    final entries = widget.entries;
    final total = entries.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // volver, la ruta, «4 / 8» y las acciones de la carpeta
        SizedBox(
          height: 36,
          child: Row(
            children: [
              HoloIconButton(key: const Key('nav-back'), size: 34, icon: HoloIcon(HoloGlyph.back, size: 15, color: c.ink), onTap: widget.onBack, tooltip: 'Volver al Server'),
              if (widget.trail.isNotEmpty)
                HoloIconButton(key: const Key('nav-up'), size: 34, icon: HoloIcon(HoloGlyph.folder, size: 15, color: c.ink), onTap: () => widget.onCrumb(widget.trail.length - 1), tooltip: 'Subir'),
              const SizedBox(width: 6),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  reverse: true,
                  child: Row(
                    children: [
                      _Crumb(label: widget.sources.isEmpty ? widget.title : widget.sources[widget.source].label, onTap: () => widget.onCrumb(0), last: widget.trail.isEmpty),
                      for (var i = 0; i < widget.trail.length; i++) ...[
                        Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text('/', style: Holo.label(size: 12, color: c.accent))),
                        _Crumb(key: Key('nav-crumb-${i + 1}'), label: widget.trail[i], onTap: () => widget.onCrumb(i + 1), last: i == widget.trail.length - 1),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(total == 0 ? '0' : '${_selected + 1}', key: const Key('nav-index'), style: Holo.label(size: 18, color: c.ink, spacing: 0)),
                  Text(' / $total', style: Holo.label(size: 11, color: c.dim, spacing: 0, glow: false)),
                ],
              ),
              for (final a in widget.toolbar)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: HoloIconButton(key: Key('nav-tool-${a.label}'), size: 34, icon: HoloIcon(a.glyph, size: 16, color: c.ink), onTap: a.onTap, tooltip: a.label),
                ),
            ],
          ),
        ),
        const SizedBox(height: 3),
        SizedBox(height: 6, child: CustomPaint(painter: _HazardPainter(c.accent))),
        if (widget.notice != null) Padding(padding: const EdgeInsets.only(top: 6), child: widget.notice),
        Expanded(
          child: widget.loading && entries.isEmpty
              ? Center(child: Text('LEYENDO…', style: Holo.label(size: 12, color: c.dim)))
              : widget.error != null && entries.isEmpty
              ? Center(child: Padding(padding: const EdgeInsets.all(16), child: Text(widget.error!, textAlign: TextAlign.center, style: Holo.text(size: 14, color: c.warn))))
              : entries.isEmpty
              ? Center(child: Text(widget.empty, key: const Key('nav-empty'), textAlign: TextAlign.center, style: Holo.text(size: 14, color: c.dim)))
              : _roulette(context),
        ),
      ],
    );
  }

  Widget _roulette(BuildContext context) {
    final entries = widget.entries;
    return Stack(
      key: const Key('nav-roulette'),
      children: [
        // la franja del elegido, entre dos marcas
        Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _BandPainter(color: context.colors.accent, height: FileNavigator.rowHeight)))),
        Positioned.fill(
          child: TwoFingerSweep(
            enabled: widget.onSweep != null && GestureScope.of(context).isOn(Gesture.filesMultiSelect),
            onSweep: (i) => widget.onSweep!(widget.entries[i]),
            child: ListWheelScrollView.useDelegate(
            key: const Key('nav-wheel'),
            controller: _wheel,
            itemExtent: FileNavigator.rowHeight,
            diameterRatio: 1.45,
            perspective: 0.004,
            offAxisFraction: 0.32,
            overAndUnderCenterOpacity: 0.55,
            physics: const FixedExtentScrollPhysics(),
            onSelectedItemChanged: _onWheel,
            childDelegate: ListWheelChildBuilderDelegate(
              childCount: entries.length,
              builder: (context, i) => SweepRow(index: i, child: _WheelRow(key: Key('nav-row-$i'), number: i + 1, entry: entries[i], selected: i == _selected, picked: widget.picked.contains(entries[i].id), onTap: () => _tapRow(i))),
            ),
          ),
          ),
        ),
      ],
    );
  }

  // ---------- 2. el panel de la derecha ----------

  Widget _panel(BuildContext context, NavEntry? entry) {
    final c = context.colors;
    final actions = entry == null ? const <NavAction>[] : (widget.actionsFor?.call(entry) ?? const <NavAction>[]);
    return HoloPanel(
      key: const Key('nav-detail'),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.modes.isNotEmpty) ...[_modes(context), const SizedBox(height: 6)],
          if (widget.sources.isNotEmpty) ...[_sources(context), const SizedBox(height: 6)],
          const HoloLine(glow: false),
          const SizedBox(height: 6),
          Expanded(
            child: entry == null
                ? Center(child: Text('—', style: Holo.label(size: 14, color: c.dim)))
                : ListView(padding: EdgeInsets.zero, children: _detail(context, entry)),
          ),
          // las acciones del elegido, siempre a la vista abajo
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 4),
            SizedBox(
              height: 36,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final a in actions)
                    HoloIconButton(
                      key: Key('nav-action-${a.label}'),
                      size: 34,
                      ring: a.primary,
                      active: a.primary,
                      icon: HoloIcon(a.glyph, size: 15, color: a.danger ? c.warn : (a.primary ? c.accent : c.ink), glow: false),
                      onTap: a.onTap,
                      tooltip: a.label,
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Local · Servidor: dos mitades, la de ahora encendida.
  Widget _modes(BuildContext context) {
    final c = context.colors;
    return Container(
      height: 30,
      decoration: BoxDecoration(border: Border.all(color: c.accent.withValues(alpha: 0.55)), borderRadius: BorderRadius.circular(8)),
      child: Row(
        children: [
          for (var i = 0; i < widget.modes.length; i++)
            Expanded(
              child: GestureDetector(
                key: Key('nav-mode-$i'),
                behavior: HitTestBehavior.opaque,
                onTap: i == widget.mode || widget.onMode == null ? null : () => widget.onMode!(i),
                child: AnimatedContainer(
                  duration: Holo.fast,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: i == widget.mode ? c.accent.withValues(alpha: 0.85) : Colors.transparent, borderRadius: BorderRadius.circular(7)),
                  child: Text(widget.modes[i], style: Holo.label(size: 10, spacing: 1.4, color: i == widget.mode ? Holo.deep : c.ink, glow: false)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Las fuentes, en fila (se desliza si no caben): la de ahora encendida, con lo que ocupa debajo si se sabe.
  Widget _sources(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      height: 32,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.zero,
        itemCount: widget.sources.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, i) {
          final s = widget.sources[i];
          final on = i == widget.source;
          return Tooltip(
            message: s.subtitle.isEmpty ? s.label : '${s.label}\n${s.subtitle}',
            child: HoloTap(
              key: Key('nav-source-$i'),
              onTap: widget.onSource == null ? null : () => widget.onSource!(i),
              onLongPress: widget.onSourceHold == null || !GestureScope.of(context).isOn(Gesture.sourceHold) ? null : () => widget.onSourceHold!(i),
              builder: (context, pressed) => Container(
                padding: const EdgeInsets.fromLTRB(8, 0, 10, 0),
                decoration: BoxDecoration(
                  color: on || pressed ? c.accent.withValues(alpha: 0.16) : Colors.transparent,
                  border: Border.all(color: on ? c.accent : c.accent.withValues(alpha: 0.3)),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HoloIcon(s.glyph, size: 13, color: on ? c.accent : c.dim, glow: false),
                    const SizedBox(width: 6),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 120),
                          child: Text(s.label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 8.5, spacing: 0.8, color: on ? c.ink : c.dim, glow: false)),
                        ),
                        if (s.ratio != null) ...[
                          const SizedBox(height: 3),
                          SizedBox(
                            width: 46,
                            height: 2,
                            child: Stack(
                              children: [
                                Container(color: c.accent.withValues(alpha: 0.2)),
                                FractionallySizedBox(widthFactor: s.ratio!.clamp(0.0, 1.0), child: Container(color: on ? c.accent : c.dim)),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _detail(BuildContext context, NavEntry entry) {
    final c = context.colors;
    final preview = widget.preview?.call(entry);
    Widget field(String label, String? value) => value == null || value.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 70, child: Text(label, style: Holo.label(size: 9, color: c.dim, glow: false))),
                Expanded(child: Text(value, style: Holo.mono(size: 12, color: c.ink))),
              ],
            ),
          );
    return [
      Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(border: Border.all(color: c.accent), borderRadius: BorderRadius.circular(4)),
            child: Text(entry.type.toUpperCase(), style: Holo.label(size: 9.5, color: c.accent, glow: false)),
          ),
          const Spacer(),
          HoloIcon(entry.icon, size: 18),
        ],
      ),
      const SizedBox(height: 8),
      Text(entry.name, key: const Key('nav-detail-name'), maxLines: 3, overflow: TextOverflow.ellipsis, style: Holo.text(size: 16, weight: FontWeight.w700)),
      const SizedBox(height: 8),
      SizedBox(
        height: 72,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Container(
            decoration: BoxDecoration(border: Border.all(color: c.accent.withValues(alpha: 0.25)), borderRadius: BorderRadius.circular(10)),
            child: preview ?? Center(child: HoloIcon(entry.icon, size: 36, stroke: 1.2)),
          ),
        ),
      ),
      const SizedBox(height: 8),
      field('TAMAÑO', entry.size),
      field('FECHA', entry.date),
      field('ORIGEN', entry.origin),
      field('ESTÁ EN', entry.place),
      if (entry.count != null) field('CONTIENE', '${entry.count}'),
    ];
  }
}

/// Una fila de la ruleta: número, icono, nombre y lo que mide (o cuántas cosas tiene). La del centro va encendida.
class _WheelRow extends StatelessWidget {
  const _WheelRow({super.key, required this.number, required this.entry, required this.selected, required this.onTap, this.picked = false});

  final int number;
  final NavEntry entry;
  final bool selected;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = selected || picked ? c.accent : c.ink;
    final meta = entry.isDir ? (entry.count == null ? null : '${entry.count}') : entry.size;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 26),
        child: Row(
          children: [
            SizedBox(width: 30, child: Text('$number'.padLeft(2, '0'), style: Holo.mono(size: 12, color: color, weight: selected ? FontWeight.w700 : FontWeight.w400))),
            HoloIcon(entry.icon, size: selected ? 18 : 15, color: selected ? c.accent : c.dim, glow: false),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                entry.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Holo.text(size: selected ? 15 : 13.5, weight: selected ? FontWeight.w700 : FontWeight.w500, color: color),
              ),
            ),
            if (meta != null) ...[const SizedBox(width: 8), Text(meta, style: Holo.mono(size: 11, color: selected ? c.accent : c.dim))],
            if (picked) ...[const SizedBox(width: 6), HoloIcon(HoloGlyph.check, key: Key('nav-picked-$number'), size: 14, color: c.accent, glow: false)],
            if (entry.isDir) ...[const SizedBox(width: 6), HoloIcon(HoloGlyph.forward, size: 12, color: selected ? c.accent : c.dim, glow: false)],
          ],
        ),
      ),
    );
  }
}

/// La franja del centro de la ruleta: un fondo tenue entre dos líneas del acento y dos marcas en punta a los lados.
class _BandPainter extends CustomPainter {
  _BandPainter({required this.color, required this.height});

  final Color color;
  final double height;

  @override
  void paint(Canvas canvas, Size size) {
    final band = Rect.fromCenter(center: size.center(Offset.zero), width: size.width, height: height);
    canvas.drawRRect(RRect.fromRectAndRadius(band.deflate(1), const Radius.circular(8)), Paint()..color = color.withValues(alpha: 0.10));
    final line = Paint()
      ..color = color.withValues(alpha: 0.75)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(band.left + 14, band.top), Offset(band.right - 14, band.top), line);
    canvas.drawLine(Offset(band.left + 14, band.bottom), Offset(band.right - 14, band.bottom), line);
    final mark = Paint()..color = color;
    final y = band.center.dy;
    canvas.drawPath(Path()..moveTo(band.left + 2, y - 7)..lineTo(band.left + 12, y)..lineTo(band.left + 2, y + 7)..close(), mark);
    canvas.drawPath(Path()..moveTo(band.right - 2, y - 7)..lineTo(band.right - 12, y)..lineTo(band.right - 2, y + 7)..close(), mark);
  }

  @override
  bool shouldRepaint(covariant _BandPainter old) => old.color != color || old.height != height;
}

class _Crumb extends StatelessWidget {
  const _Crumb({super.key, required this.label, required this.onTap, required this.last});

  final String label;
  final VoidCallback onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      onTap: last ? null : onTap,
      child: HackText(label.toUpperCase(), style: Holo.label(size: 11.5, color: last ? c.ink : c.dim, glow: last)),
    );
  }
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
