import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/installed_apps.dart';
import '../../theme.dart';
import '../../util/app_command.dart';
import '../../util/format.dart';
import '../hud/hud_button.dart';
import '../hud/hud_tokens.dart';

/// Las cuentas del **riel del abecedario** (A…Z y `#`).
abstract final class AppLetters {
  static final List<String> letters = [
    for (var c = 65; c <= 90; c++) String.fromCharCode(c),
    '#',
  ];

  /// La letra (de [count]) que hay a [dy] px del borde de arriba de un riel de [height] px.
  static int letterAt(double dy, double height, int count) => height <= 0 ? 0 : (dy / height * count).floor().clamp(0, count - 1);

  /// La letra con apps más cercana a la letra [index] de [letters] (ella misma si tiene), o `null` si no hay ninguna.
  static String? nearest(int index, Set<String> present) {
    if (present.isEmpty) return null;
    for (var d = 0; d < letters.length; d++) {
      for (final i in [index - d, index + d]) {
        if (i >= 0 && i < letters.length && present.contains(letters[i])) return letters[i];
      }
    }
    return null;
  }

  /// Cuánto se abomba una letra a [distance] letras del dedo (1 bajo el dedo → 0 lejos): la «ola» del riel.
  static double bulge(double distance) => math.exp(-(distance * distance) / 5.5);
}

/// Un renglón de la lista: el encabezado de una letra o una app.
sealed class _Entry {
  const _Entry();
}

class _Header extends _Entry {
  const _Header(this.letter);
  final String letter;
}

class _AppRow extends _Entry {
  const _AppRow(this.app);
  final InstalledApp app;
}

/// **Todas las apps, al estilo Niagara** (ronda 18; sustituye a la rueda): una lista vertical de nombres grandes alineados a la izquierda,
/// agrupados por su letra (el encabezado en mono y del acento), con un **buscador** arriba (el teclado del teléfono) y, a la derecha, un
/// **riel A–Z**: al pasar el dedo, las letras cercanas **se abomban en ola** hacia la izquierda, la de debajo del dedo crece y se pinta del
/// acento, y la lista salta a esa letra (con una vibración suave en cada cambio).
///
/// Tocar una app la abre ([onOpen]); mantenerla la ofrece para las apps rápidas ([onPin]); «✕» o «atrás» cierran ([onClose]).
class AppList extends StatefulWidget {
  const AppList({super.key, required this.apps, required this.onOpen, required this.onClose, this.onPin, this.initialQuery = ''});

  /// Las apps del teléfono, ya en orden alfabético.
  final List<InstalledApp> apps;
  final ValueChanged<InstalledApp> onOpen;
  final VoidCallback onClose;
  final ValueChanged<InstalledApp>? onPin;

  /// Lo que ya viene escrito en el buscador (p. ej. «busca la app …» por voz).
  final String initialQuery;

  /// El alto de un encabezado de letra y el de una app.
  static const headerExtent = 40.0;
  static const rowExtent = 56.0;

  /// Lo que se busca, ordenado por parecido (lo más parecido primero).
  static List<InstalledApp> search(List<InstalledApp> apps, String query) {
    final q = normalizeSpeech(query);
    if (q.isEmpty) return apps;
    final scored = [
      for (final app in apps)
        if (appScore(q, app.label) >= 0.55 || normalizeSpeech(app.label).contains(q)) (app: app, score: normalizeSpeech(app.label).contains(q) ? 1.0 + (normalizeSpeech(app.label).startsWith(q) ? 0.5 : 0) : appScore(q, app.label)),
    ]..sort((a, b) => b.score.compareTo(a.score));
    return [for (final s in scored) s.app];
  }

  @override
  State<AppList> createState() => _AppListState();
}

class _AppListState extends State<AppList> {
  final _scroll = ScrollController();
  late final _query = TextEditingController(text: widget.initialQuery);

  /// Dónde está el dedo sobre el riel (en px desde arriba) y la letra que toca, o `null` sin dedo.
  final ValueNotifier<double?> _touch = ValueNotifier(null);
  String? _letter;

  @override
  void dispose() {
    _scroll.dispose();
    _query.dispose();
    _touch.dispose();
    super.dispose();
  }

  List<_Entry> _entries(List<InstalledApp> apps, {required bool grouped}) {
    if (!grouped) return [for (final a in apps) _AppRow(a)];
    final out = <_Entry>[];
    String? last;
    for (final a in apps) {
      final l = letterOf(a.label);
      if (l != last) {
        out.add(_Header(l));
        last = l;
      }
      out.add(_AppRow(a));
    }
    return out;
  }

  /// Dónde empieza (en px) el encabezado de cada letra.
  Map<String, double> _offsets(List<_Entry> entries) {
    final out = <String, double>{};
    var y = 0.0;
    for (final e in entries) {
      if (e is _Header) out[e.letter] = y;
      y += e is _Header ? AppList.headerExtent : AppList.rowExtent;
    }
    return out;
  }

  void _railAt(double dy, double height, Map<String, double> offsets) {
    _touch.value = dy.clamp(0, height);
    final index = AppLetters.letterAt(dy, height, AppLetters.letters.length);
    final target = AppLetters.nearest(index, offsets.keys.toSet());
    if (target == null || target == _letter) return;
    _letter = target;
    unawaited(HapticFeedback.selectionClick().catchError((Object _) {}));
    if (_scroll.hasClients) _scroll.jumpTo(offsets[target]!.clamp(0, _scroll.position.maxScrollExtent));
  }

  void _railEnd() {
    _touch.value = null;
    _letter = null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final searching = _query.text.trim().isNotEmpty;
    final apps = AppList.search(widget.apps, _query.text);
    final entries = _entries(apps, grouped: !searching);
    final offsets = _offsets(entries);
    return ColoredBox(
      key: const Key('app-list'),
      color: Colors.black.withValues(alpha: 0.45),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
              child: Row(
                children: [
                  Text('APPS', style: Hud.title(context, size: 17)),
                  const SizedBox(width: 10),
                  HudTag('${widget.apps.length}'),
                  const Spacer(),
                  IconButton(key: const Key('app-list-close'), tooltip: 'Cerrar', icon: Icon(Icons.close_rounded, color: c.ink), onPressed: widget.onClose),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: TextField(
                key: const Key('app-list-search'),
                controller: _query,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.go,
                onSubmitted: (_) {
                  if (apps.isNotEmpty) widget.onOpen(apps.first);
                },
                style: TextStyle(fontFamily: bodyFont, color: c.ink, fontSize: 16),
                decoration: InputDecoration(
                  hintText: 'Buscar app',
                  isDense: true,
                  prefixIcon: Icon(Icons.search_rounded, color: c.dim),
                  suffixIcon: searching
                      ? IconButton(
                          key: const Key('app-list-clear'),
                          tooltip: 'Borrar',
                          icon: Icon(Icons.close_rounded, color: c.dim),
                          onPressed: () => setState(_query.clear),
                        )
                      : null,
                ),
              ),
            ),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: apps.isEmpty
                        ? Center(child: Text(widget.apps.isEmpty ? 'Buscando apps…' : 'No hay apps con ese nombre.', style: lcdStatus(color: c.dim)))
                        : ListView.builder(
                            key: const Key('app-list-scroll'),
                            controller: _scroll,
                            padding: const EdgeInsets.only(left: 20, right: 8, bottom: 32),
                            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                            itemCount: entries.length,
                            itemExtentBuilder: (i, _) => i >= entries.length ? null : (entries[i] is _Header ? AppList.headerExtent : AppList.rowExtent),
                            itemBuilder: (context, i) => switch (entries[i]) {
                              _Header(:final letter) => _LetterHeader(letter: letter),
                              _AppRow(:final app) => _AppTile(app: app, onOpen: widget.onOpen, onPin: widget.onPin),
                            },
                          ),
                  ),
                  if (!searching)
                    SizedBox(
                      width: 36,
                      child: LayoutBuilder(
                        builder: (context, box) => GestureDetector(
                          key: const Key('app-list-rail'),
                          behavior: HitTestBehavior.opaque,
                          onVerticalDragStart: (d) => _railAt(d.localPosition.dy, box.maxHeight, offsets),
                          onVerticalDragUpdate: (d) => _railAt(d.localPosition.dy, box.maxHeight, offsets),
                          onVerticalDragEnd: (_) => _railEnd(),
                          onVerticalDragCancel: _railEnd,
                          onTapDown: (d) => _railAt(d.localPosition.dy, box.maxHeight, offsets),
                          onTapUp: (_) => _railEnd(),
                          onTapCancel: _railEnd,
                          child: ValueListenableBuilder<double?>(
                            valueListenable: _touch,
                            builder: (context, touch, _) => CustomPaint(
                              painter: _RailPainter(
                                present: offsets.keys.toSet(),
                                touch: touch,
                                ink: c.ink,
                                dim: c.dim,
                                accent: c.accent,
                              ),
                              size: Size.infinite,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LetterHeader extends StatelessWidget {
  const _LetterHeader({required this.letter});

  final String letter;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Align(
      alignment: Alignment.bottomLeft,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: [
            Text(letter, key: Key('app-list-letter-$letter'), style: Hud.mono(color: c.accent, weight: FontWeight.w700, spacing: 2)),
            const SizedBox(width: 10),
            Expanded(child: Container(height: 1, color: Hud.line)),
          ],
        ),
      ),
    );
  }
}

class _AppTile extends StatelessWidget {
  const _AppTile({required this.app, required this.onOpen, this.onPin});

  final InstalledApp app;
  final ValueChanged<InstalledApp> onOpen;
  final ValueChanged<InstalledApp>? onPin;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      label: app.label,
      excludeSemantics: true,
      child: GestureDetector(
        key: Key('app-list-${app.package}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => onOpen(app),
        onLongPress: onPin == null
            ? null
            : () {
                unawaited(HapticFeedback.mediumImpact().catchError((Object _) {}));
                onPin!(app);
              },
        child: Row(
          children: [
            SizedBox.square(dimension: 30, child: Image.memory(app.icon, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox.shrink())),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                app.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: appFont, fontSize: 22, fontWeight: FontWeight.w400, letterSpacing: 0.2, color: c.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// El riel A–Z: cada letra en su sitio y, con el dedo encima, **la ola** (las cercanas se desplazan a la izquierda y crecen; la de debajo, del
/// acento). Las letras sin apps van tenues.
class _RailPainter extends CustomPainter {
  _RailPainter({required this.present, required this.touch, required this.ink, required this.dim, required this.accent});

  final Set<String> present;
  final double? touch;
  final Color ink;
  final Color dim;
  final Color accent;

  /// Lo más que se desplaza una letra a la izquierda bajo el dedo.
  static const swing = 64.0;

  @override
  void paint(Canvas canvas, Size size) {
    final letters = AppLetters.letters;
    final slot = size.height / letters.length;
    final under = touch == null ? null : AppLetters.letterAt(touch!, size.height, letters.length);
    for (var i = 0; i < letters.length; i++) {
      final y = (i + 0.5) * slot;
      final b = touch == null ? 0.0 : AppLetters.bulge((y - touch!) / slot);
      final has = present.contains(letters[i]);
      final active = i == under;
      final color = active ? accent : (has ? ink.withValues(alpha: 0.8 + 0.2 * b) : dim.withValues(alpha: 0.35));
      final fontSize = math.min(15.0, slot * 0.9) * (1 + 1.1 * b);
      final tp = TextPainter(
        text: TextSpan(
          text: letters[i],
          style: TextStyle(fontFamily: monoFont, fontSize: fontSize, fontWeight: active || b > 0.5 ? FontWeight.w700 : FontWeight.w500, color: color),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = size.width / 2 - b * swing - tp.width / 2;
      tp.paint(canvas, Offset(x, y - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _RailPainter old) =>
      old.touch != touch || old.ink != ink || old.dim != dim || old.accent != accent || old.present.length != present.length || !old.present.containsAll(present);
}
