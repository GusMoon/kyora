import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/installed_apps.dart';
import '../../state/app_icons_controller.dart';
import '../../theme.dart';
import '../holo/app_icon_view.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_pack.dart';
import '../holo/holo_panel.dart';

/// El selector del icono de una app: arriba, cómo se ve ahora y los botones «Original» (su icono de siempre) y «Sugerido» (el que le va por su
/// nombre); debajo, los 45 iconos del paquete por categorías. Tocar uno se lo pone y lo cierra.
Future<void> showIconPicker(BuildContext context, {required InstalledApp app, required AppIconsController icons}) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Cerrar',
  barrierColor: Colors.black.withValues(alpha: 0.6),
  transitionDuration: Holo.fast,
  transitionBuilder: (context, animation, _, child) => FadeTransition(opacity: animation, child: child),
  pageBuilder: (context, _, _) => _IconPicker(app: app, icons: icons),
);

class _IconPicker extends StatelessWidget {
  const _IconPicker({required this.app, required this.icons});

  final InstalledApp app;
  final AppIconsController icons;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final size = MediaQuery.sizeOf(context);
    final suggestion = AppIconsController.suggest(app.package, app.label);
    final groups = <String, List<PackGlyph>>{};
    for (final g in PackGlyph.values) {
      groups.putIfAbsent(g.category, () => []).add(g);
    }
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 720, maxHeight: size.height * 0.92),
        child: Material(
          type: MaterialType.transparency,
          child: ListenableBuilder(
            listenable: icons,
            builder: (context, _) {
              final chosen = icons.chosen[app.package];
              return HoloPanel(
                key: const Key('icon-picker'),
                padding: const EdgeInsets.fromLTRB(16, 12, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        AppIconView(package: app.package, label: app.label, bytes: app.icon, size: 40),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(app.label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 12.5, color: c.ink)),
                              Text(chosen == null ? (icons.suggestAll ? 'Icono sugerido' : 'Icono original') : 'Icono: ${chosen.label}', key: const Key('icon-current'), style: Holo.mono(size: 11, color: c.dim)),
                            ],
                          ),
                        ),
                        HoloTextButton(key: const Key('icon-original'), label: 'Original', glyph: HoloGlyph.refresh, primary: chosen == null && !icons.suggestAll, onTap: () => unawaited(icons.clear(app.package))),
                        const SizedBox(width: 8),
                        HoloTextButton(key: const Key('icon-suggested'), label: 'Sugerido', glyph: HoloGlyph.check, onTap: () => unawaited(icons.set(app.package, suggestion))),
                        const SizedBox(width: 6),
                        HoloIconButton(key: const Key('icon-close'), size: 34, icon: HoloIcon(HoloGlyph.close, size: 16, color: c.dim), onTap: () => Navigator.of(context).pop(), tooltip: 'Cerrar'),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const HoloLine(glow: false),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.only(top: 6, right: 6),
                        children: [
                          for (final group in groups.entries) ...[
                            Padding(padding: const EdgeInsets.only(top: 8, bottom: 6), child: Text(group.key.toUpperCase(), style: Holo.label(size: 9.5, color: c.dim, glow: false))),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final g in group.value)
                                  HoloTap(
                                    key: Key('icon-pick-${g.id}'),
                                    onTap: () {
                                      unawaited(icons.set(app.package, g));
                                      Navigator.of(context).pop();
                                    },
                                    builder: (context, pressed) => SizedBox(
                                      width: 70,
                                      child: Column(
                                        children: [
                                          PackTile(glyph: g, size: 46, selected: g == chosen || pressed),
                                          const SizedBox(height: 4),
                                          Text(g.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 11, color: g == chosen ? c.accent : c.dim)),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
