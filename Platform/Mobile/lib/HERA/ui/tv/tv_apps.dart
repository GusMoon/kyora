/// **Apps y teclado**: abrir Netflix, YouTube y compañía en la tele, y escribir en su buscador con un teclado grande.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../KYORA/data/tv/tv_device.dart';
import '../../../KYORA/data/tv/tv_driver.dart';
import '../../../KYORA/state/tv_controller.dart';
import '../../theme/widgets.dart';
import '../shell.dart';
import 'tv_widgets.dart';

/// Las apps que se enseñan primero, con su color.
const _favorites = [
  ('netflix', 'Netflix', Color(0xFFB20710)),
  ('youtube', 'YouTube', Color(0xFFD62222)),
  ('prime', 'Prime Video', Color(0xFF1A6FA8)),
  ('disney', 'Disney+', Color(0xFF14306B)),
  ('spotify', 'Spotify', Color(0xFF1E7A43)),
  ('twitch', 'Twitch', Color(0xFF6441A5)),
];

/// La app de la tele que corresponde a [key] (por nombre), buscando en lo que la tele tiene y, si no, en las de siempre.
TvApp? findTvApp(String key, List<TvApp> apps) {
  for (final app in apps) {
    if (app.name.toLowerCase().contains(key)) return app;
  }
  return null;
}

class TvAppsScreen extends StatefulWidget {
  const TvAppsScreen(this.control, {super.key});

  final TvController control;

  @override
  State<TvAppsScreen> createState() => _TvAppsScreenState();
}

class _TvAppsScreenState extends State<TvAppsScreen> {
  String _text = '';
  bool _symbols = false;
  bool _all = false;

  TvController get _c => widget.control;

  void _type(String value) {
    setState(() => _text = value);
    // la tele se queda con el texto entero: así borrar también se ve
    unawaited(_c.text(value, replace: true));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) {
      final on = _c.online;
      final known = _c.appsLoaded ? _c.apps : commonTvApps(_c.device.brand);
      return HeraScaffold(
        bottom: false,
        header: HeraBackHeader('Apps y teclado', trailing: TvPowerButton(_c, size: 38)),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            TvStatusCard(_c),
            LayoutBuilder(
              builder: (context, box) {
                final width = (box.maxWidth - 16) / 3;
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (key, name, color) in _favorites)
                      if (findTvApp(key, known) case final app?)
                        SizedBox(
                          width: width,
                          child: Opacity(
                            opacity: on ? 1 : 0.45,
                            child: HeraCard(
                              key: Key('tv-app-$key'),
                              color: color,
                              padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 4),
                              onTap: on ? () => tvTap(() => unawaited(_c.launch(app.id))) : null,
                              child: Text(name, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: hTitle(14, color: Colors.white)),
                            ),
                          ),
                        ),
                  ],
                );
              },
            ),
            if (known.length > _favorites.length) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: HeraLink(_all ? 'Ocultar' : 'Todas las apps (${known.length})', onTap: () => setState(() => _all = !_all)),
              ),
              if (_all)
                HeraList(
                  children: [
                    for (final app in _c.orderedApps)
                      HeraRow(
                        key: Key('tv-all-${app.id}'),
                        title: app.name,
                        trailing: Icon(_c.isFavorite(app.id) ? Icons.star_rounded : Icons.chevron_right_rounded, color: Hc.wine, size: 18),
                        onTap: on ? () => unawaited(_c.launch(app.id)) : null,
                        onLongPress: () => _c.toggleFavorite(app.id),
                      ),
                  ],
                ),
            ],
            const HeraSection('Teclado de la tele'),
            HeraCard(
              key: const Key('tv-typed'),
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
              child: Row(
                children: [
                  Expanded(child: Text(_text.isEmpty ? 'Abre un buscador en la tele y escribe…' : _text, maxLines: 2, overflow: TextOverflow.ellipsis, style: hBody(15, color: _text.isEmpty ? Hc.muted : Hc.ink))),
                  HeraButton(
                    key: const Key('tv-send'),
                    label: 'Enviar',
                    small: true,
                    onTap: on
                        ? () {
                            tvTap(() => unawaited(_c.enter()));
                            setState(() => _text = '');
                          }
                        : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            _keyboard(on),
          ],
        ),
      );
    },
  );

  Widget _keyboard(bool on) {
    final rows = _symbols ? const ['1234567890', '-/.,@\'=;', ''] : const ['qwertyuiop', 'asdfghjklñ', 'zxcvbnm'];
    Widget key(String id, Widget child, VoidCallback onTap, {int flex = 2, bool sand = false}) => Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Material(
          color: sand ? Hc.sand : Hc.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9), side: const BorderSide(color: Hc.sandLine)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(key: Key('tv-key-$id'), onTap: on ? () => tvTap(onTap) : null, child: SizedBox(height: 40, child: Center(child: child))),
        ),
      ),
    );

    return Opacity(
      opacity: on ? 1 : 0.45,
      child: Column(
        children: [
          for (final (i, row) in rows.indexed)
            if (row.isNotEmpty || i == 2)
              Row(
                children: [
                  for (final c in row.split('')) key(c, Text(c, style: hBody(15, weight: 700)), () => _type('$_text$c')),
                  if (i == 2) key('delete', const Icon(Icons.backspace_outlined, size: 18), () => _type(_text.isEmpty ? '' : _text.substring(0, _text.length - 1)), flex: 3, sand: true),
                ],
              ),
          Row(
            children: [
              key('symbols', Text(_symbols ? 'ABC' : '123', style: hBody(13, weight: 800)), () => setState(() => _symbols = !_symbols), flex: 3, sand: true),
              key('space', Text('Espacio', style: hBody(13, weight: 700)), () => _type('$_text '), flex: 8),
              key('clear', Text('Limpiar', style: hBody(13, weight: 700)), () => _type(''), flex: 4, sand: true),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              HeraButton(label: 'Atrás en la tele', icon: Icons.undo_rounded, soft: true, small: true, onTap: on ? () => tvTap(() => unawaited(_c.button(TvButton.back))) : null),
              HeraButton(label: 'Inicio TV', icon: Icons.tv_rounded, soft: true, small: true, onTap: on ? () => tvTap(() => unawaited(_c.button(TvButton.home))) : null),
            ],
          ),
        ],
      ),
    );
  }
}
