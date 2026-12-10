import 'dart:async';

import 'package:flutter/material.dart';

import '../../state/app_lock_controller.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';

/// Pide un PIN en un cuadro del holograma (solo cifras). `null` si se cancela.
Future<String?> askPin(BuildContext context, {required String title, String? subtitle}) => showGeneralDialog<String>(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Cerrar',
  barrierColor: Colors.black.withValues(alpha: 0.55),
  transitionDuration: Holo.fast,
  transitionBuilder: (context, animation, _, child) => FadeTransition(opacity: animation, child: child),
  pageBuilder: (context, _, _) => _PinDialog(title: title, subtitle: subtitle),
);

class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _pin = TextEditingController();

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  void _ok() => Navigator.of(context).pop(_pin.text.trim());

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: Material(
        type: MaterialType.transparency,
        child: SizedBox(
          width: 360,
          child: HoloPanel(
            key: const Key('pin-dialog'),
            active: true,
            radius: 14,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(widget.title.toUpperCase(), style: Holo.label(size: 12, color: c.accent)),
                if (widget.subtitle != null) ...[const SizedBox(height: 4), Text(widget.subtitle!, style: Holo.mono(size: 11, color: c.dim))],
                const SizedBox(height: 8),
                TextField(
                  key: const Key('pin-field'),
                  controller: _pin,
                  autofocus: true,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  style: Holo.mono(size: 20, color: c.ink),
                  decoration: const InputDecoration(isDense: true, counterText: ''),
                  onSubmitted: (_) => _ok(),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    HoloTextButton(key: const Key('pin-cancel'), label: 'Cancelar', onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 8),
                    HoloTextButton(key: const Key('pin-ok'), label: 'Aceptar', primary: true, onTap: _ok),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Config → Bloqueo: poner, cambiar o quitar el PIN de la app, y bloquear ahora.
class AppLockPanel extends StatelessWidget {
  const AppLockPanel({super.key, required this.controller});

  final AppLockController controller;

  Future<String?> _newPin(BuildContext context) async {
    final first = await askPin(context, title: 'PIN nuevo', subtitle: 'De 4 a 8 cifras.');
    if (first == null || !context.mounted) return null;
    if (!AppLockController.validPin(first)) {
      holoToast(context, 'El PIN tiene que ser de 4 a 8 cifras.');
      return null;
    }
    final again = await askPin(context, title: 'Repite el PIN');
    if (again == null || !context.mounted) return null;
    if (again != first) {
      holoToast(context, 'No coinciden: prueba otra vez.');
      return null;
    }
    return first;
  }

  /// Pide el PIN de ahora antes de cambiar nada.
  Future<bool> _current(BuildContext context) async {
    final pin = await askPin(context, title: 'PIN actual');
    if (pin == null || !context.mounted) return false;
    if (controller.waitLeft != null) {
      holoToast(context, 'Demasiados intentos: espera un poco.');
      return false;
    }
    if (await controller.verify(pin)) return true;
    if (context.mounted) holoToast(context, 'PIN incorrecto.');
    return false;
  }

  Future<void> _set(BuildContext context) async {
    if (controller.enabled && !await _current(context)) return;
    if (!context.mounted) return;
    final pin = await _newPin(context);
    if (pin == null) return;
    await controller.setPin(pin);
    if (context.mounted) holoToast(context, 'PIN guardado.');
  }

  Future<void> _remove(BuildContext context) async {
    if (!await _current(context)) return;
    await controller.removePin();
    if (context.mounted) holoToast(context, 'PIN quitado.');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Column(
        key: const Key('applock-panel'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            controller.enabled
                ? 'Mobile pide el PIN al abrirse y al volver tras 5 minutos fuera. Si lo olvidas: «¿Olvidaste el PIN?» con tu contraseña de Kyora, o Ajustes → Apps → Kyora → Borrar datos.'
                : 'Sin PIN: Mobile se abre directamente. Con uno, lo pide al abrirse y al volver tras 5 minutos fuera.',
            style: Holo.mono(size: 11.5, color: c.dim),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              HoloTextButton(
                key: const Key('applock-set'),
                label: controller.enabled ? 'Cambiar el PIN' : 'Poner un PIN',
                glyph: HoloGlyph.lock,
                primary: !controller.enabled,
                onTap: () => unawaited(_set(context)),
              ),
              if (controller.enabled) ...[
                HoloTextButton(key: const Key('applock-lock-now'), label: 'Bloquear ahora', glyph: HoloGlyph.lock, onTap: controller.lockNow),
                HoloTextButton(key: const Key('applock-remove'), label: 'Quitar el PIN', glyph: HoloGlyph.trash, danger: true, onTap: () => unawaited(_remove(context))),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
