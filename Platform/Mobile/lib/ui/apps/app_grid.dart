import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/gesture_settings.dart';
import '../../data/app_divisions_store.dart';
import '../../data/dock_store.dart';
import '../../data/installed_apps.dart';
import '../../state/app_divisions_controller.dart';
import '../../state/dock_controller.dart';
import '../../theme.dart';
import '../../util/app_command.dart';
import '../../util/format.dart';
import '../holo/app_icon_view.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';
import 'icon_picker.dart';

/// Las letras del riel de la derecha (A…Z y `#`).
const appLetters = ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M', 'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z', '#'];

/// Busca apps por nombre (sin acentos ni mayúsculas, y tolerando erratas): primero las que contienen lo buscado, luego las parecidas.
List<InstalledApp> searchApps(List<InstalledApp> apps, String query) {
  final q = normalizeSpeech(query);
  if (q.isEmpty) return apps;
  final scored = [
    for (final app in apps)
      if (appScore(q, app.label) >= 0.55 || normalizeSpeech(app.label).contains(q))
        (app: app, score: normalizeSpeech(app.label).contains(q) ? 1.0 + (normalizeSpeech(app.label).startsWith(q) ? 0.5 : 0) : appScore(q, app.label)),
  ]..sort((a, b) => b.score.compareTo(a.score));
  return [for (final s in scored) s.app];
}

/// **Todas las apps del teléfono**: una pantalla propia (opaca, con el fondo del holograma; se abre deslizando hacia arriba sobre la barra de
/// abajo o desde el inicio) con una cuadrícula de líneas finas. Arriba van las letras de
/// las columnas y a la izquierda los números de las filas, tenues, como coordenadas; los huecos vacíos llevan una trama rayada.
///
/// * Tocar una app la abre.
/// * El **riel de la derecha** filtra por la letra con la que empiezan (tocar la misma letra quita el filtro).
/// * **Dos toques en una zona vacía** crean una **división** con el nombre que se le ponga; mantener una app y soltarla sobre una división la
///   mete en ella (o sobre «Todas» la saca). Mantenerla sin moverla abre su menú (abrir, ponerla en la barra, moverla). Mantener el título
///   de una división deja renombrarla o borrarla.
class AppGrid extends StatefulWidget {
  const AppGrid({super.key, required this.dock, required this.divisions, required this.onClose});

  final DockController dock;
  final AppDivisionsController divisions;

  /// Cierra la cuadrícula (después de abrir una app, o con la X).
  final VoidCallback onClose;

  /// El tamaño de cada celda.
  static const cellWidth = 90.0;
  static const cellHeight = 104.0;

  /// El margen izquierdo de los números de fila.
  static const gutter = 28.0;

  @override
  State<AppGrid> createState() => _AppGridState();
}

class _AppGridState extends State<AppGrid> {
  String? _letter;
  String _query = '';
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    if (!widget.dock.loaded) unawaited(widget.dock.refresh());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _open(InstalledApp app) async {
    final ok = await widget.dock.launch(app.package);
    if (!mounted) return;
    if (ok) {
      widget.onClose();
    } else {
      holoToast(context, 'No se pudo abrir ${app.label}.');
      unawaited(widget.dock.refresh());
    }
  }

  Future<void> _newDivision() async {
    if (!GestureScope.read(context).isOn(Gesture.divisionDoubleTap)) return;
    final name = await askHoloText(context, title: 'Nueva división', hint: 'Nombre (Trabajo, Juegos…)', confirm: 'Crear');
    if (name == null || !mounted) return;
    await widget.divisions.create(name);
  }

  Future<void> _appMenu(InstalledApp app) async {
    unawaited(HapticFeedback.selectionClick());
    final current = widget.divisions.divisionOf(app.package);
    final choice = await showHoloMenu<String>(
      context,
      title: app.label,
      items: [
        const HoloMenuItem(value: 'open', label: 'Abrir', glyph: HoloGlyph.forward),
        const HoloMenuItem(value: 'dock', label: 'Poner en la barra…', glyph: HoloGlyph.apps),
        if (AppIconsScope.maybeOf(context) != null) const HoloMenuItem(value: 'icon', label: 'Cambiar icono…', glyph: HoloGlyph.image),
        for (final d in widget.divisions.divisions)
          if (d.id != current?.id) HoloMenuItem(value: 'to:${d.id}', label: 'Mover a ${d.name}', glyph: HoloGlyph.folder),
        if (current != null) HoloMenuItem(value: 'out', label: 'Quitar de ${current.name}', glyph: HoloGlyph.close),
        const HoloMenuItem(value: 'new', label: 'Nueva división con esta app', glyph: HoloGlyph.plus),
      ],
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'open':
        await _open(app);
      case 'dock':
        await _pickDockSlot(app);
      case 'icon':
        final icons = AppIconsScope.maybeOf(context);
        if (icons != null) await showIconPicker(context, app: app, icons: icons);
      case 'out':
        await widget.divisions.move(app.package, null);
      case 'new':
        final name = await askHoloText(context, title: 'Nueva división', hint: 'Nombre', confirm: 'Crear');
        if (name == null) return;
        final created = await widget.divisions.create(name);
        if (created != null) await widget.divisions.move(app.package, created.id);
      default:
        if (choice.startsWith('to:')) await widget.divisions.move(app.package, choice.substring(3));
    }
  }

  Future<void> _pickDockSlot(InstalledApp app) async {
    final slots = widget.dock.slots;
    final slot = await showHoloMenu<int>(
      context,
      title: 'Barra de apps',
      subtitle: '¿En qué lugar va ${app.label}?',
      items: [
        for (var i = 0; i < dockSlots; i++)
          HoloMenuItem(value: i, label: '${i + 1} · ${slots[i]?.label ?? 'vacío'}', selected: slots[i]?.package == app.package),
      ],
    );
    if (slot != null) await widget.dock.setSlot(slot, app.package);
  }

  Future<void> _divisionMenu(AppDivision division) async {
    final choice = await showHoloMenu<String>(
      context,
      title: division.name,
      items: const [
        HoloMenuItem(value: 'rename', label: 'Cambiar el nombre', glyph: HoloGlyph.edit),
        HoloMenuItem(value: 'remove', label: 'Borrar la división', glyph: HoloGlyph.trash, danger: true),
      ],
    );
    if (!mounted) return;
    if (choice == 'rename') {
      final name = await askHoloText(context, title: 'Cambiar el nombre', initial: division.name, confirm: 'Guardar');
      if (name != null) await widget.divisions.rename(division.id, name);
    } else if (choice == 'remove') {
      await widget.divisions.remove(division.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.dock, widget.divisions]),
      builder: (context, _) {
        final all = searchApps(widget.dock.alphabetical, _query);
        final present = {for (final app in widget.dock.alphabetical) letterOf(app.label)};
        bool shown(InstalledApp app) => _letter == null || letterOf(app.label) == _letter;
        final byPackage = {for (final app in all) app.package: app};
        final groups = <({AppDivision? division, List<InstalledApp> apps})>[];
        final placed = <String>{};
        for (final d in widget.divisions.divisions) {
          final apps = [for (final p in d.packages) if (byPackage[p] case final app? when shown(app)) app];
          placed.addAll(d.packages);
          // con un filtro o una búsqueda, una división sin coincidencias no sale
          if (apps.isNotEmpty || (_letter == null && _query.isEmpty)) groups.add((division: d, apps: apps));
        }
        groups.add((division: null, apps: [for (final app in all) if (!placed.contains(app.package) && shown(app)) app]));
        return Column(
          key: const Key('app-grid'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // la cabecera: el título, cuántas hay, el filtro de letra, el buscador y cerrar
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 16, 6),
              child: Row(
                children: [
                  HoloIcon(HoloGlyph.apps, size: 22, color: c.accent),
                  const SizedBox(width: 12),
                  Text('APPS', style: Holo.label(size: 16, color: c.ink)),
                  const SizedBox(width: 12),
                  Text(
                    _query.isNotEmpty || _letter != null ? '${groups.fold<int>(0, (n, g) => n + g.apps.length)} de ${widget.dock.installed.length}' : '${widget.dock.installed.length}',
                    key: const Key('app-grid-count'),
                    style: Holo.mono(size: 13, color: c.dim),
                  ),
                  if (_letter != null) ...[
                    const SizedBox(width: 12),
                    GestureDetector(
                      key: const Key('app-grid-clear-letter'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _letter = null),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                        decoration: BoxDecoration(border: Border.all(color: c.accent.withValues(alpha: 0.7))),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_letter!, style: Holo.label(size: 12, color: c.accent, glow: false)),
                            const SizedBox(width: 6),
                            HoloIcon(HoloGlyph.close, size: 11, color: c.accent, glow: false),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  SizedBox(
                    width: 260,
                    child: TextField(
                      key: const Key('app-grid-search'),
                      onChanged: (value) => setState(() => _query = value),
                      style: Holo.text(size: 15),
                      decoration: InputDecoration(
                        hintText: 'Buscar app',
                        isDense: true,
                        prefixIcon: Padding(padding: const EdgeInsets.all(10), child: HoloIcon(HoloGlyph.search, size: 18, color: c.dim)),
                        prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  HoloIconButton(key: const Key('app-grid-close'), icon: HoloIcon(HoloGlyph.close, size: 18, color: c.ink), onTap: widget.onClose, tooltip: 'Cerrar'),
                ],
              ),
            ),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 24), child: HoloLine(glow: false)),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final columns = ((box.maxWidth - AppGrid.gutter - 8) / AppGrid.cellWidth).floor().clamp(1, 26);
                        var row = 0;
                        return !widget.dock.loaded
                            ? Center(child: Text('BUSCANDO APPS…', style: Holo.label(size: 12, color: c.dim)))
                            : (_query.isNotEmpty && all.isEmpty)
                            ? Center(child: Text('NINGUNA APP SE LLAMA ASÍ', key: const Key('app-grid-empty'), style: Holo.label(size: 12, color: c.dim)))
                            : CustomScrollView(
                                controller: _scroll,
                                slivers: [
                                  SliverToBoxAdapter(child: _ColumnLetters(columns: columns)),
                                  for (final group in groups)
                                    SliverToBoxAdapter(
                                      child: _GroupView(
                                        key: ValueKey('group-${group.division?.id ?? 'all'}'),
                                        division: group.division,
                                        apps: group.apps,
                                        columns: columns,
                                        firstRow: (row += _rowsFor(group.apps.length, columns)) - _rowsFor(group.apps.length, columns),
                                        onOpen: _open,
                                        onMenu: _appMenu,
                                        onDivisionMenu: _divisionMenu,
                                        onDoubleTapEmpty: _newDivision,
                                        onDrop: (package) => unawaited(widget.divisions.move(package, group.division?.id)),
                                      ),
                                    ),
                                  // una zona libre al final: siempre hay dónde tocar dos veces para crear una división
                                  SliverToBoxAdapter(
                                    child: GestureDetector(
                                      key: const Key('app-grid-free'),
                                      behavior: HitTestBehavior.opaque,
                                      onDoubleTap: _newDivision,
                                      child: SizedBox(
                                        height: 120,
                                        child: CustomPaint(
                                          painter: _HatchPainter(c.accent.withValues(alpha: 0.05)),
                                          child: Center(child: Text('TOCA DOS VECES PARA CREAR UNA DIVISIÓN', style: Holo.label(size: 10.5, color: c.dim, glow: false))),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                                ],
                              );
                      },
                    ),
                  ),
                  _LetterRail(
                    present: present,
                    selected: _letter,
                    onPick: (letter) => setState(() => _letter = _letter == letter ? null : letter),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  static int _rowsFor(int count, int columns) => count == 0 ? 1 : (count / columns).ceil();
}

/// Las letras de las columnas (A, B, C…), tenues, sobre la cuadrícula.
class _ColumnLetters extends StatelessWidget {
  const _ColumnLetters({required this.columns});

  final int columns;

  @override
  Widget build(BuildContext context) {
    final dim = context.colors.accent.withValues(alpha: 0.4);
    return Padding(
      padding: const EdgeInsets.only(left: AppGrid.gutter, bottom: 2),
      child: Row(
        children: [
          for (var i = 0; i < columns; i++)
            SizedBox(width: AppGrid.cellWidth, child: Center(child: Text(String.fromCharCode(65 + i), style: Holo.mono(size: 11, color: dim)))),
        ],
      ),
    );
  }
}

/// Un grupo de la cuadrícula: la banda con el nombre de la división (o «Todas») y sus celdas. Es un sitio donde soltar apps.
class _GroupView extends StatelessWidget {
  const _GroupView({
    super.key,
    required this.division,
    required this.apps,
    required this.columns,
    required this.firstRow,
    required this.onOpen,
    required this.onMenu,
    required this.onDivisionMenu,
    required this.onDoubleTapEmpty,
    required this.onDrop,
  });

  final AppDivision? division;
  final List<InstalledApp> apps;
  final int columns;
  final int firstRow;
  final ValueChanged<InstalledApp> onOpen;
  final ValueChanged<InstalledApp> onMenu;
  final ValueChanged<AppDivision> onDivisionMenu;
  final VoidCallback onDoubleTapEmpty;
  final ValueChanged<String> onDrop;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final rows = apps.isEmpty ? 1 : (apps.length / columns).ceil();
    final cells = rows * columns;
    return DragTarget<String>(
      onWillAcceptWithDetails: (details) => !apps.any((a) => a.package == details.data),
      onAcceptWithDetails: (details) => onDrop(details.data),
      builder: (context, candidates, _) {
        final hovering = candidates.isNotEmpty;
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // la banda del nombre
              GestureDetector(
                key: Key('division-${division?.id ?? 'all'}'),
                behavior: HitTestBehavior.opaque,
                onLongPress: division == null || !GestureScope.of(context).isOn(Gesture.divisionHold) ? null : () => onDivisionMenu(division!),
                onDoubleTap: onDoubleTapEmpty,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(AppGrid.gutter, 10, 8, 6),
                  child: Row(
                    children: [
                      Container(width: 3, height: 14, color: c.accent),
                      const SizedBox(width: 10),
                      Text((division?.name ?? 'Todas').toUpperCase(), style: Holo.label(size: 12, color: hovering ? c.accent : c.ink)),
                      const SizedBox(width: 10),
                      Text('${apps.length}', style: Holo.mono(size: 12, color: c.dim)),
                      const SizedBox(width: 12),
                      Expanded(child: Container(height: 1, color: c.accent.withValues(alpha: hovering ? 0.8 : 0.18))),
                    ],
                  ),
                ),
              ),
              SizedBox(
                height: rows * AppGrid.cellHeight,
                child: Stack(
                  children: [
                    // las líneas de la cuadrícula y los números de fila
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _GridLinesPainter(
                          color: c.accent.withValues(alpha: hovering ? 0.22 : 0.09),
                          labels: c.accent.withValues(alpha: 0.4),
                          columns: columns,
                          rows: rows,
                          firstRow: firstRow,
                        ),
                      ),
                    ),
                    for (var i = 0; i < cells; i++)
                      Positioned(
                        left: AppGrid.gutter + (i % columns) * AppGrid.cellWidth,
                        top: (i ~/ columns) * AppGrid.cellHeight,
                        width: AppGrid.cellWidth,
                        height: AppGrid.cellHeight,
                        child: i < apps.length
                            ? _AppCell(app: apps[i], onOpen: onOpen, onMenu: onMenu)
                            : GestureDetector(
                                key: Key('empty-cell-${division?.id ?? 'all'}-$i'),
                                behavior: HitTestBehavior.opaque,
                                onDoubleTap: onDoubleTapEmpty,
                                child: CustomPaint(painter: _HatchPainter(c.accent.withValues(alpha: 0.10))),
                              ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Una app de la cuadrícula: su icono en holograma y su nombre. Mantenerla la arrastra; si se suelta donde estaba, abre su menú.
class _AppCell extends StatefulWidget {
  const _AppCell({required this.app, required this.onOpen, required this.onMenu});

  final InstalledApp app;
  final ValueChanged<InstalledApp> onOpen;
  final ValueChanged<InstalledApp> onMenu;

  @override
  State<_AppCell> createState() => _AppCellState();
}

class _AppCellState extends State<_AppCell> {
  Offset? _origin;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tile = HoloTap(
      key: Key('app-${widget.app.package}'),
      onTap: () => widget.onOpen(widget.app),
      builder: (context, pressed) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AppIconView(package: widget.app.package, label: widget.app.label, bytes: widget.app.icon, size: 54),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              widget.app.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: Holo.text(size: 13, color: pressed ? c.accent : c.ink),
            ),
          ),
        ],
      ),
    );
    if (!GestureScope.of(context).isOn(Gesture.appHold)) return tile;
    return LongPressDraggable<String>(
      data: widget.app.package,
      hapticFeedbackOnStart: true,
      onDragStarted: () {
        final box = context.findRenderObject() as RenderBox?;
        _origin = box?.localToGlobal(Offset.zero);
      },
      onDragEnd: (details) {
        final origin = _origin;
        if (!details.wasAccepted && origin != null && (details.offset - origin).distance < 28) widget.onMenu(widget.app);
      },
      feedback: Material(
        type: MaterialType.transparency,
        child: SizedBox(width: AppGrid.cellWidth, height: AppGrid.cellHeight, child: Center(child: AppIconView(package: widget.app.package, label: widget.app.label, bytes: widget.app.icon, size: 62))),
      ),
      childWhenDragging: Opacity(opacity: 0.25, child: tile),
      child: tile,
    );
  }
}

class _GridLinesPainter extends CustomPainter {
  _GridLinesPainter({required this.color, required this.labels, required this.columns, required this.rows, required this.firstRow});

  final Color color;
  final Color labels;
  final int columns;
  final int rows;
  final int firstRow;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..strokeWidth = 1;
    const left = AppGrid.gutter;
    final right = left + columns * AppGrid.cellWidth;
    for (var r = 0; r <= rows; r++) {
      final y = r * AppGrid.cellHeight;
      canvas.drawLine(Offset(left, y), Offset(right, y), line);
    }
    for (var col = 0; col <= columns; col++) {
      final x = left + col * AppGrid.cellWidth;
      canvas.drawLine(Offset(x, 0), Offset(x, rows * AppGrid.cellHeight), line);
    }
    for (var r = 0; r < rows; r++) {
      final text = TextPainter(
        text: TextSpan(text: '${firstRow + r + 1}', style: Holo.mono(size: 11, color: labels)),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, Offset(left - 8 - text.width, r * AppGrid.cellHeight + (AppGrid.cellHeight - text.height) / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _GridLinesPainter old) =>
      old.color != color || old.columns != columns || old.rows != rows || old.firstRow != firstRow || old.labels != labels;
}

/// La trama rayada en diagonal de los huecos vacíos (como las celdas tachadas de la referencia).
class _HatchPainter extends CustomPainter {
  _HatchPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    const step = 9.0;
    for (var d = -size.height; d < size.width; d += step) {
      canvas.drawLine(Offset(d, size.height), Offset(d + size.height, 0), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HatchPainter old) => old.color != color;
}

/// El riel de las letras: las que tienen apps brillan; la elegida va encendida. Tocar o deslizar el dedo elige.
class _LetterRail extends StatelessWidget {
  const _LetterRail({required this.present, required this.selected, required this.onPick});

  final Set<String> present;
  final String? selected;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      width: 40,
      child: LayoutBuilder(
        builder: (context, box) {
          final step = box.maxHeight / appLetters.length;
          String at(double dy) => appLetters[(dy / step).floor().clamp(0, appLetters.length - 1)];
          String? last;
          final rail = GestureScope.of(context).isOn(Gesture.letterRail);
          return GestureDetector(
            key: const Key('letter-rail'),
            behavior: HitTestBehavior.opaque,
            onTapUp: rail ? (d) => onPick(at(d.localPosition.dy)) : null,
            onVerticalDragStart: rail ? (d) => last = null : null,
            onVerticalDragUpdate: rail
                ? (d) {
                    final letter = at(d.localPosition.dy);
                    if (letter != last && present.contains(letter)) {
                      last = letter;
                      unawaited(HapticFeedback.selectionClick());
                      if (letter != selected) onPick(letter);
                    }
                  }
                : null,
            child: Column(
              children: [
                for (final letter in appLetters)
                  SizedBox(
                    height: step,
                    child: Center(
                      child: Text(
                        letter,
                        key: Key('rail-$letter'),
                        style: Holo.label(
                          size: (step * 0.55).clamp(8.0, 12.0),
                          spacing: 0,
                          color: letter == selected ? c.accent : (present.contains(letter) ? c.ink : c.dim.withValues(alpha: 0.35)),
                          glow: letter == selected,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
