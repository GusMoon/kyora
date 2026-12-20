/// El PIN de HERA: protege archivos e imágenes. Teclado propio, grande.
library;

import 'package:flutter/material.dart';

import '../../KYORA/state/app_lock_controller.dart';
import '../state/hera_state.dart';
import '../theme/widgets.dart';

/// Los puntos y el teclado. [onPin] recibe el PIN completo y devuelve el aviso si no vale (o `null` si vale).
class PinPad extends StatefulWidget {
  const PinPad({super.key, required this.title, required this.length, required this.onPin});

  final String title;
  final int length;
  final Future<String?> Function(String pin) onPin;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '';
  String? _error;
  bool _busy = false;

  Future<void> _press(String digit) async {
    if (_busy || _pin.length >= widget.length) return;
    setState(() {
      _pin += digit;
      _error = null;
    });
    if (_pin.length < widget.length) return;
    setState(() => _busy = true);
    final error = await widget.onPin(_pin);
    if (mounted) {
      setState(() {
        _busy = false;
        _pin = '';
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget key(String digit) => Padding(
      padding: const EdgeInsets.all(8),
      child: Material(
        key: Key('pin-$digit'),
        color: Hc.surface,
        shape: const CircleBorder(side: BorderSide(color: Hc.sandLine)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: () => _press(digit), child: SizedBox(width: 68, height: 68, child: Center(child: Text(digit, style: hTitle(24))))),
      ),
    );

    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const HeraIconBox.wine(Icons.lock_rounded, size: 54),
            const SizedBox(height: 12),
            Text(widget.title, textAlign: TextAlign.center, style: hTitle(17)),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < widget.length; i++)
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: i < _pin.length ? Hc.wine : Colors.transparent, border: Border.all(color: Hc.wine, width: 1.5)),
                  ),
              ],
            ),
            SizedBox(height: 28, child: Center(child: _error == null ? null : Text(_error!, style: hBody(13, color: Hc.danger, weight: 700)))),
            for (final row in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9']])
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final d in row) key(d)]),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(width: 84),
                key('0'),
                SizedBox(
                  width: 84,
                  child: IconButton(
                    tooltip: 'Borrar',
                    onPressed: _pin.isEmpty || _busy ? null : () => setState(() => _pin = _pin.substring(0, _pin.length - 1)),
                    icon: const Icon(Icons.backspace_outlined, color: Hc.wine),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Lo que se le dice a quien se equivoca.
String pinError(AppLockController lock) {
  final wait = lock.waitLeft;
  return wait == null ? 'PIN incorrecto.' : 'Demasiados intentos: espera ${wait.inSeconds + 1} s.';
}

/// Antes de abrir un archivo: si el bloqueo está puesto y aún no se abrió, se pide el PIN. `false` si no se puso.
Future<bool> ensureFilesUnlocked(BuildContext context) async {
  final state = HeraScope.of(context);
  if (!state.settings.lockFiles || !state.lock.enabled || state.filesUnlocked) return true;
  final ok = await Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      builder: (context) => Scaffold(
        backgroundColor: Hc.bgTop,
        appBar: AppBar(backgroundColor: Hc.bgTop),
        body: SafeArea(
          child: PinPad(
            title: 'Escribe tu PIN para abrirlo',
            length: state.lock.pinLength,
            onPin: (pin) async {
              if (!await state.lock.verify(pin)) return pinError(state.lock);
              state.filesUnlocked = true;
              if (context.mounted) Navigator.pop(context, true);
              return null;
            },
          ),
        ),
      ),
    ),
  );
  return ok == true;
}

/// Enseña [child] solo si no hace falta el PIN o ya se puso.
class FilesGate extends StatefulWidget {
  const FilesGate({super.key, required this.child});

  final Widget child;

  @override
  State<FilesGate> createState() => _FilesGateState();
}

class _FilesGateState extends State<FilesGate> {
  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([state.settings, state.lock]),
      builder: (context, _) {
        final locked = state.settings.lockFiles && state.lock.enabled && !state.filesUnlocked;
        if (!locked) return widget.child;
        return PinPad(
          title: 'Escribe tu PIN para ver tus archivos',
          length: state.lock.pinLength,
          onPin: (pin) async {
            if (await state.lock.verify(pin)) {
              state.filesUnlocked = true;
              if (mounted) setState(() {});
              return null;
            }
            return pinError(state.lock);
          },
        );
      },
    );
  }
}

/// Crear un PIN nuevo (se escribe dos veces). `true` si quedó puesto.
class NewPinScreen extends StatefulWidget {
  const NewPinScreen({super.key});

  @override
  State<NewPinScreen> createState() => _NewPinScreenState();
}

class _NewPinScreenState extends State<NewPinScreen> {
  String? _first;

  @override
  Widget build(BuildContext context) {
    final lock = HeraScope.of(context).lock;
    return Scaffold(
      backgroundColor: Hc.bgTop,
      appBar: AppBar(backgroundColor: Hc.bgTop, title: Text('Bloqueo con PIN', style: hTitle(18))),
      body: SafeArea(
        child: PinPad(
          key: ValueKey(_first),
          title: _first == null ? 'Elige un PIN de 4 cifras' : 'Escríbelo otra vez',
          length: 4,
          onPin: (pin) async {
            final first = _first;
            if (first == null) {
              setState(() => _first = pin);
              return null;
            }
            if (first != pin) {
              setState(() => _first = null);
              return 'No coinciden: empieza otra vez.';
            }
            await lock.setPin(pin);
            if (context.mounted) Navigator.pop(context, true);
            return null;
          },
        ),
      ),
    );
  }
}
