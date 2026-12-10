import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/gesture_settings.dart';
import '../../state/system_controller.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import '../settings_rows.dart';

/// Configuración > Gestos: si tocar dos veces el inicio apaga la pantalla, y si el servicio de accesibilidad de Kyora (el que la apaga) está
/// activado, con un botón para activarlo. Al volver de Ajustes se vuelve a mirar.
class GesturesPanel extends StatefulWidget {
  const GesturesPanel({super.key, required this.gestures, this.system});

  final GestureSettings gestures;
  final SystemController? system;

  @override
  State<GesturesPanel> createState() => _GesturesPanelState();
}

class _GesturesPanelState extends State<GesturesPanel> with WidgetsBindingObserver {
  /// Si el servicio está activado (`null`: aún no se sabe).
  bool? _service;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  Future<void> _check() async {
    final on = await widget.system?.canLockScreen();
    if (mounted) setState(() => _service = on);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final gestures = widget.gestures;
    return ListenableBuilder(
      listenable: gestures,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SettingsRow(
            key: const Key('settings-double-tap'),
            icon: Icons.touch_app_outlined,
            title: 'Tocar dos veces para apagar la pantalla',
            subtitle: 'En el inicio, fuera del estado y de las fichas.',
            trailing: Switch(value: gestures.doubleTapOff, onChanged: (on) => unawaited(gestures.setDoubleTapOff(on))),
          ),
          if (widget.system != null)
            SettingsRow(
              key: const Key('settings-lock-service'),
              icon: Icons.accessibility_new_rounded,
              title: 'Servicio de accesibilidad de Kyora',
              subtitle: switch (_service) {
                true => 'Activado: puede apagar la pantalla.',
                false => 'Desactivado: actívalo en Ajustes > Accesibilidad > Kyora.',
                null => 'Comprobando…',
              },
              danger: _service == false,
              onTap: () => unawaited(widget.system!.openLockSettings()),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'En Android 13 o más nuevo, si Kyora sale en gris en Accesibilidad: Ajustes > Apps > Kyora > ⋮ > «Permitir ajustes restringidos», '
              'y luego actívalo. Solo se usa para apagar la pantalla.',
              style: Holo.text(size: 12.5, color: c.dim),
            ),
          ),
        ],
      ),
    );
  }
}
