import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/data_usage.dart';
import '../../state/data_usage_controller.dart';
import '../../state/system_controller.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';
import '../settings_rows.dart';

/// Lo que dice el resumen de la pestaña y el panel sobre la red de ahora.
String dataNetworkLabel(DataUsageController usage, SystemController? system) {
  final stats = system?.stats;
  if (usage.onMobile) return 'Datos móviles';
  if (stats == null) return 'Red sin leer';
  return switch (stats.transport) {
    'wifi' => 'Wi-Fi',
    'ethernet' => 'Cable',
    'cellular' => 'Datos móviles',
    null => stats.wifiConnected ? 'Wi-Fi' : 'Sin red',
    _ => 'Otra red',
  };
}

/// Config › **Uso de datos**: con datos móviles (fuera de casa) se dejan en pausa las funciones que gastan internet; cada una se puede dejar
/// funcionando o pausar. Con Wi-Fi todo sigue igual. Se lee la red cada pocos segundos (la lee el sistema, no hace falta ningún permiso).
class DataUsagePanel extends StatelessWidget {
  const DataUsagePanel({super.key, required this.usage, this.system});

  final DataUsageController usage;
  final SystemController? system;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: Listenable.merge([usage, ?system]),
      builder: (context, _) {
        final mobile = usage.onMobile;
        final network = dataNetworkLabel(usage, system);
        final paused = usage.paused;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 8),
              child: Text(
                'Cuando uses datos móviles, Kyora deja en pausa lo que gasta internet y se pone al día en cuanto vuelves al Wi-Fi. '
                'Elige qué sigue funcionando.',
                style: Holo.text(size: 14, color: c.dim),
              ),
            ),
            // dónde está conectado ahora
            HoloPanel(
              key: const Key('data-status'),
              padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
              glow: mobile,
              radius: 10,
              child: Row(
                children: [
                  HoloIcon(mobile ? HoloGlyph.data : HoloGlyph.wifi, size: 20, color: mobile ? c.warn : c.accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(network.toUpperCase(), key: const Key('data-network'), style: Holo.label(size: 12, color: c.ink)),
                        const SizedBox(height: 2),
                        Text(
                          !usage.saver
                              ? 'El ahorro está apagado: todo usa internet con normalidad.'
                              : mobile
                              ? (usage.overridden
                                    ? 'Todo permitido por ahora. Vuelve a pausarse al cambiar de red.'
                                    : paused.isEmpty
                                    ? 'Nada en pausa: elegiste dejar todo funcionando.'
                                    : '${paused.length} ${paused.length == 1 ? 'función en pausa' : 'funciones en pausa'}: ${paused.map((u) => u.label).join(', ')}.')
                              : 'Con Wi-Fi no se pausa nada.',
                          style: Holo.text(size: 13, color: c.dim),
                        ),
                      ],
                    ),
                  ),
                  if (usage.saver && mobile && paused.isNotEmpty && !usage.overridden)
                    HoloTextButton(key: const Key('data-allow-now'), label: 'Permitir ahora', onTap: usage.allowAllNow),
                  if (usage.overridden) HoloTextButton(key: const Key('data-pause-again'), label: 'Pausar', onTap: usage.resume),
                ],
              ),
            ),
            const SizedBox(height: 6),
            SettingsRow(
              key: const Key('data-saver'),
              icon: Icons.data_saver_on_outlined,
              title: 'Ahorrar datos móviles',
              subtitle: 'Pausa lo de abajo mientras uses datos móviles.',
              trailing: Switch(key: const Key('data-saver-switch'), value: usage.saver, onChanged: (on) => unawaited(usage.setSaver(on))),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 2),
              child: Text('CON DATOS MÓVILES, SEGUIR USANDO…', style: Holo.label(size: 10.5, color: c.accent, glow: false)),
            ),
            for (final use in DataUse.values)
              Opacity(
                opacity: usage.saver ? 1 : 0.45,
                child: SettingsRow(
                  key: Key('data-use-${use.name}'),
                  title: use.label,
                  subtitle: use.hint,
                  trailing: Switch(
                    key: Key('data-use-switch-${use.name}'),
                    value: usage.allowedOnMobile(use),
                    onChanged: usage.saver ? (on) => unawaited(usage.setAllowed(use, on)) : null,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Apagado = en pausa con datos móviles (se sigue viendo lo último que se bajó). Lo que ya está en el teléfono —la música guardada, '
                'tus notas y eventos— funciona siempre; los cambios que hagas suben solos al volver el Wi-Fi.',
                style: Holo.text(size: 12.5, color: c.dim),
              ),
            ),
          ],
        );
      },
    );
  }
}
