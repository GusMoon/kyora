/// Las páginas de la consola que son cuadrículas de botones: INICIO (los 4 niveles del escritorio de Kyora, tus apps favoritas y lo básico
/// de las ventanas) y el nivel que se abre desde ahí (sus tarjetas y lo que se hace con cada una). Las demás pestañas (apps, ventanas,
/// teclas y el programa de delante) están en `control_panels.dart` y `context_panel.dart`.
library;

import 'package:flutter/material.dart';

import '../../models/pc_levels.dart';
import '../../state/control_controller.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import 'control_buttons.dart';
import 'tile_grid.dart';

/// El icono del móvil para el nombre de icono que manda la PC (`music`, `folder`…).
HoloGlyph glyphOf(String name) => switch (name) {
  'music' => HoloGlyph.music,
  'rows' => HoloGlyph.notes,
  'chip' => HoloGlyph.speed,
  'terminal' => HoloGlyph.chat,
  'bubble' => HoloGlyph.phone,
  'picture' => HoloGlyph.image,
  'play' => HoloGlyph.video,
  'copy' => HoloGlyph.file,
  'folder' => HoloGlyph.folder,
  'gear' => HoloGlyph.config,
  'clock' => HoloGlyph.history,
  'gauge' => HoloGlyph.speed,
  'keyboard' => HoloGlyph.edit,
  'wifi' => HoloGlyph.wifi,
  'bluetooth' => HoloGlyph.bluetooth,
  'search' => HoloGlyph.search,
  'wallpaper' => HoloGlyph.image,
  'power' => HoloGlyph.battery,
  'config' => HoloGlyph.config,
  _ => HoloGlyph.apps,
};

/// Lo que se ve de cada nivel antes de que la PC mande los suyos (y mientras no los tiene).
const _fallbackLevels = [('Básico', HoloGlyph.apps), ('Chat', HoloGlyph.chat), ('Archivos', HoloGlyph.folder), ('Ajustes', HoloGlyph.config)];
const _levelGlyphs = [HoloGlyph.apps, HoloGlyph.chat, HoloGlyph.folder, HoloGlyph.config];

class ControlHomePage extends StatelessWidget {
  const ControlHomePage({super.key, required this.control, required this.onLevel, required this.onApps, required this.onLaunched});

  final ControlController control;
  final void Function(int level) onLevel;

  /// Una favorita libre: ir a la lista de apps para marcar una.
  final VoidCallback onApps;

  /// Se abrió una app desde aquí.
  final VoidCallback onLaunched;

  static const slots = 5;

  @override
  Widget build(BuildContext context) {
    final c = control;
    final loaded = !c.levels.isEmpty;
    final hasWindow = c.target != null;
    final favorites = c.favoriteApps;
    return TileGrid(
      key: const Key('home-grid'),
      tiles: [
        for (var i = 0; i < 4; i++)
          ControlTile(
            key: Key('level-$i'),
            label: loaded ? (c.levels.level(i)?.word ?? _fallbackLevels[i].$1) : _fallbackLevels[i].$1,
            sub: loaded ? (c.levels.level(i)?.code ?? '') : '',
            glyph: _levelGlyphs[i],
            kind: TileKind.level,
            active: c.openedLevel == i,
            enabled: loaded,
            onTap: () => onLevel(i),
          ),
        ControlTile(key: const Key('home-search'), label: 'Buscar', glyph: HoloGlyph.search, kind: TileKind.level, onTap: () => c.deskAct('action:search')),
        for (var i = 0; i < slots; i++)
          if (i < favorites.length)
            ControlTile(
              key: Key('fav-tile-${favorites[i].id}'),
              label: favorites[i].name,
              glyph: HoloGlyph.apps,
              kind: TileKind.app,
              onTap: () {
                c.launch(favorites[i]);
                onLaunched();
              },
            )
          else
            ControlTile(key: Key('fav-empty-$i'), label: '+ Favorita', empty: true, kind: TileKind.quiet, onTap: onApps),
        ControlTile(key: const Key('win-min'), label: 'Minimizar', icon: Icons.remove_rounded, kind: TileKind.window, enabled: hasWindow, onTap: c.minimizeTarget),
        ControlTile(key: const Key('win-max'), label: 'Maximizar', icon: Icons.crop_square_rounded, kind: TileKind.window, enabled: hasWindow, onTap: () => c.placeTarget('max')),
        ControlTile(key: const Key('win-left'), label: 'Mitad izq.', icon: Icons.vertical_split_outlined, kind: TileKind.window, enabled: hasWindow, onTap: () => c.placeTarget('left')),
        ControlTile(key: const Key('win-right'), label: 'Mitad der.', icon: Icons.vertical_split_outlined, kind: TileKind.window, enabled: hasWindow, onTap: () => c.placeTarget('right')),
        ControlTile(key: const Key('win-close'), label: 'Cerrar', icon: Icons.close_rounded, kind: TileKind.window, enabled: hasWindow, onTap: c.closeTarget),
      ],
    );
  }
}

/// Un nivel abierto: sus tarjetas arriba (tocar una la elige en la PC) y debajo lo que se hace con la elegida.
class ControlLevelPage extends StatefulWidget {
  const ControlLevelPage({super.key, required this.control, required this.level, required this.onBack});

  final ControlController control;
  final int level;

  /// «‹ Inicio»: vuelve y manda el escritorio de la PC atrás.
  final VoidCallback onBack;

  @override
  State<ControlLevelPage> createState() => _ControlLevelPageState();
}

class _ControlLevelPageState extends State<ControlLevelPage> {
  int _card = 0;

  ControlController get _c => widget.control;

  @override
  void initState() {
    super.initState();
    _c.loadSections();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final level = _c.levels.level(widget.level);
    if (level == null) return const SizedBox.shrink();
    final cards = level.cards;
    final card = cards.isEmpty ? null : cards[_card.clamp(0, cards.length - 1)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            ControlButton(key: const Key('level-back'), label: '‹ INICIO', onTap: widget.onBack),
            const SizedBox(width: 10),
            Expanded(child: Text('${level.code} · ${level.title}'.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 10.5, color: c.ink, glow: false, spacing: 1.6))),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 74,
          child: TileGrid(
            columns: cards.length.clamp(1, 5),
            rows: 1,
            tiles: [
              for (var i = 0; i < cards.length; i++)
                ControlTile(
                  key: Key('card-${cards[i].key}'),
                  label: cards[i].title,
                  glyph: glyphOf(cards[i].glyph),
                  kind: TileKind.level,
                  active: i == _card,
                  onTap: () {
                    setState(() => _card = i);
                    _c.openLevel(level.index, cards[i].key);
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(child: card == null ? const SizedBox.shrink() : _Detail(control: _c, card: card)),
      ],
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({required this.control, required this.card});

  final ControlController control;
  final PcCard card;

  Widget _tiles(List<ControlTile> tiles) => TileGrid(columns: 5, rows: 2, tiles: tiles);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final levels = control.levels;
    switch (card.key) {
      case 'music':
        return _tiles([ControlTile(key: const Key('open-music'), label: 'Abrir Música', glyph: HoloGlyph.music, onTap: () => control.deskAct('open:music'))]);
      case 'notes':
        return _tiles([ControlTile(key: const Key('open-notes'), label: 'Abrir Notas', glyph: HoloGlyph.notes, onTap: () => control.deskAct('open:notes'))]);
      case 'clock':
        return _tiles([ControlTile(key: const Key('open-clock'), label: 'Hora y clima', glyph: HoloGlyph.history, onTap: () => control.deskAct('action:calendar'))]);
      case 'quick':
        return _tiles([
          for (final q in levels.quick) ControlTile(key: Key('quick-${q.key}'), label: q.label, glyph: glyphOf(q.key), onTap: () => control.deskAct('action:${q.key}')),
        ]);
      case 'settings':
        return _tiles([
          for (final s in levels.settings) ControlTile(key: Key('setting-${s.key}'), label: s.label, glyph: glyphOf(s.key), onTap: () => control.deskAct('action:${s.key}')),
        ]);
      case 'sections':
        return ListView(
          key: const Key('sections-list'),
          padding: EdgeInsets.zero,
          children: [
            for (final s in levels.sections)
              Container(
                margin: const EdgeInsets.only(bottom: 4),
                padding: const EdgeInsets.fromLTRB(10, 2, 4, 2),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), color: c.accent.withValues(alpha: 0.05), border: Border.all(color: c.accent.withValues(alpha: 0.3))),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(s.label, style: Holo.text(size: 12.5, color: c.ink)),
                          Text(s.note, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 9.5, color: c.dim)),
                        ],
                      ),
                    ),
                    Switch(key: Key('section-${s.key}'), value: control.sections[s.key] ?? true, onChanged: (on) => control.setSection(s.key, on)),
                  ],
                ),
              ),
          ],
        );
      default:
        return Center(child: Text('${card.title}: elegida en la PC. Míralo en su pantalla.', textAlign: TextAlign.center, style: Holo.text(size: 12, color: c.dim)));
    }
  }
}
