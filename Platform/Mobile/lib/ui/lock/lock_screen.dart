import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../state/app_lock_controller.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';
import '../mobile_shell.dart' show BrandMark;

/// Lo que la pantalla del PIN necesita de fuera: las salidas de emergencia y comprobar la contraseña de la cuenta.
class LockEscapes {
  const LockEscapes({this.openAppDetails, this.chooseLauncher, this.checkPassword});

  /// Los ajustes de Mobile en el teléfono (desde ahí se le borran los datos o se desinstala).
  final Future<bool> Function()? openAppDetails;

  /// Elegir otra pantalla de inicio (si Mobile lo es).
  final Future<bool> Function()? chooseLauncher;

  /// «¿Olvidaste el PIN?»: la cuenta (nombre de usuario o correo) y su contraseña. `true` si es la cuenta de este teléfono.
  final Future<bool> Function(String identifier, String password)? checkPassword;
}

/// Pone el PIN por encima de toda la app: mientras esté bloqueada, la app no se ve ni se toca. Lo pone `main.dart` en el `builder` del
/// MaterialApp (encima del Navigator). Bloquea al volver tras 5 minutos fuera.
class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key, required this.controller, required this.child, this.escapes = const LockEscapes()});

  final AppLockController controller;
  final Widget child;
  final LockEscapes escapes;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(widget.controller.start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused || AppLifecycleState.hidden:
        widget.controller.wentAway();
      case AppLifecycleState.resumed:
        widget.controller.cameBack();
      case _:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      child: widget.child,
      builder: (context, child) {
        final c = widget.controller;
        final covered = !c.ready || c.locked;
        return Stack(
          fit: StackFit.expand,
          children: [
            // la app sigue viva debajo (la música no se corta), pero no se ve ni recibe toques ni el foco
            ExcludeFocus(excluding: covered, child: IgnorePointer(ignoring: covered, child: child)),
            if (!c.ready) const ColoredBox(key: Key('lock-loading'), color: Colors.black),
            if (c.ready && c.locked) LockScreen(controller: c, escapes: widget.escapes),
          ],
        );
      },
    );
  }
}

/// La pantalla del PIN: el teclado numérico del holograma a la derecha; a la izquierda, la marca, los puntos del PIN y las salidas
/// («Configuración» y «¿Olvidaste el PIN?»).
class LockScreen extends StatefulWidget {
  const LockScreen({super.key, required this.controller, this.escapes = const LockEscapes()});

  final AppLockController controller;
  final LockEscapes escapes;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

enum _Mode { pin, escapes, forgot }

class _LockScreenState extends State<LockScreen> {
  String _pin = '';
  String? _message;
  bool _error = false;
  _Mode _mode = _Mode.pin;
  Timer? _tick;
  final _user = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  AppLockController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _startTick();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  /// Mientras hay que esperar, la cuenta atrás se refresca cada segundo.
  void _startTick() {
    _tick?.cancel();
    if (_c.waitLeft == null) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (_c.waitLeft == null) {
        t.cancel();
        _message = null;
        _error = false;
      }
      setState(() {});
    });
  }

  Future<void> _digit(String d) async {
    if (_c.checking || _c.waitLeft != null || _pin.length >= _c.pinLength) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _pin += d;
      _message = null;
      _error = false;
    });
    if (_pin.length == _c.pinLength) await _submit();
  }

  void _back() {
    if (_pin.isEmpty || _c.checking) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _submit() async {
    final result = await _c.unlock(_pin);
    if (!mounted) return;
    switch (result) {
      case UnlockResult.ok:
        break;
      case UnlockResult.wrong:
        unawaited(HapticFeedback.heavyImpact());
        setState(() {
          _pin = '';
          _error = true;
          _message = _c.waitLeft != null ? 'Demasiados intentos.' : 'PIN incorrecto · ${_c.maxFailures - _c.failures} intento${_c.maxFailures - _c.failures == 1 ? '' : 's'} antes de esperar';
        });
        _startTick();
      case UnlockResult.waiting:
        setState(() => _pin = '');
        _startTick();
    }
  }

  Future<void> _forgot() async {
    final check = widget.escapes.checkPassword;
    if (check == null || _busy) return;
    if (_user.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _message = 'Escribe tu usuario y tu contraseña.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    bool ok;
    try {
      ok = await check(_user.text.trim(), _password.text);
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    _password.clear();
    if (ok) {
      await _c.removePin(); // abre y quita el PIN: se pone otro en Config
      return;
    }
    setState(() {
      _busy = false;
      _error = true;
      _message = 'No es la cuenta de este teléfono o la contraseña no es correcta.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // con su propio Overlay: está encima del Navigator de la app (los campos de texto lo necesitan)
    return Overlay(
      initialEntries: [
        OverlayEntry(
          builder: (context) => ListenableBuilder(
            listenable: _c,
            builder: (context, _) => Material(
              key: const Key('lock-screen'),
              color: Colors.black,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(28, 16, 28, 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _left(context, c)),
                      const SizedBox(width: 24),
                      SizedBox(width: 300, child: _mode == _Mode.forgot ? _forgotForm(context, c) : _keypad(context, c)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _left(BuildContext context, KyoraColors c) {
    final wait = _c.waitLeft;
    final message = wait != null ? 'Espera ${wait.inSeconds + 1} s para volver a intentarlo.' : _message;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const BrandMark(size: 17),
        const SizedBox(height: 18),
        Row(
          children: [
            HoloIcon(HoloGlyph.lock, size: 20, color: c.accent),
            const SizedBox(width: 10),
            Text(_mode == _Mode.forgot ? 'OLVIDÉ EL PIN' : 'ESCRIBE TU PIN', style: Holo.label(size: 14, color: c.ink)),
          ],
        ),
        const SizedBox(height: 14),
        if (_mode != _Mode.forgot)
          Row(
            key: const Key('lock-dots'),
            children: [
              for (var i = 0; i < _c.pinLength; i++)
                Container(
                  margin: const EdgeInsets.only(right: 12),
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < _pin.length ? c.accent : Colors.transparent,
                    border: Border.all(color: (_error ? c.warn : c.accent).withValues(alpha: 0.8), width: 1.4),
                    boxShadow: i < _pin.length ? [BoxShadow(color: c.accent.withValues(alpha: 0.6), blurRadius: 8)] : null,
                  ),
                ),
              if (_c.checking) SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.6, color: c.accent)),
            ],
          ),
        const SizedBox(height: 10),
        SizedBox(
          height: 34,
          child: message == null
              ? null
              : Text(message, key: const Key('lock-message'), maxLines: 2, style: Holo.mono(size: 11.5, color: _error || wait != null ? c.warn : c.dim)),
        ),
        const Spacer(),
        if (_mode == _Mode.escapes) ...[
          Text('SALIDAS', style: Holo.label(size: 10, color: c.dim, glow: false)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (widget.escapes.openAppDetails case final open?)
                HoloTextButton(key: const Key('lock-app-details'), label: 'Ajustes de la app', glyph: HoloGlyph.config, onTap: () => unawaited(open())),
              if (widget.escapes.chooseLauncher case final choose?)
                HoloTextButton(key: const Key('lock-launcher'), label: 'Otra pantalla de inicio', glyph: HoloGlyph.home, onTap: () => unawaited(choose())),
            ],
          ),
          const SizedBox(height: 8),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            HoloTextButton(
              key: const Key('lock-settings'),
              label: _mode == _Mode.escapes ? 'Volver' : 'Configuración',
              glyph: _mode == _Mode.escapes ? HoloGlyph.back : HoloGlyph.config,
              onTap: () => setState(() => _mode = _mode == _Mode.escapes ? _Mode.pin : _Mode.escapes),
            ),
            if (widget.escapes.checkPassword != null)
              HoloTextButton(
                key: const Key('lock-forgot'),
                label: _mode == _Mode.forgot ? 'Volver al PIN' : '¿Olvidaste el PIN?',
                glyph: _mode == _Mode.forgot ? HoloGlyph.back : HoloGlyph.user,
                onTap: () => setState(() {
                  _mode = _mode == _Mode.forgot ? _Mode.pin : _Mode.forgot;
                  _message = null;
                  _error = false;
                }),
              ),
          ],
        ),
      ],
    );
  }

  Widget _keypad(BuildContext context, KyoraColors c) {
    final disabled = _c.checking || _c.waitLeft != null;
    Widget key(String label, {VoidCallback? onTap, Widget? child, Key? k}) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: HoloTap(
          key: k ?? Key('lock-key-$label'),
          onTap: disabled ? null : onTap,
          builder: (context, pressed) => HoloPanel(
            active: pressed,
            glow: pressed,
            radius: 12,
            fill: 0.5,
            padding: EdgeInsets.zero,
            child: Center(child: Opacity(opacity: disabled ? 0.35 : 1, child: child ?? Text(label, style: Holo.label(size: 20, color: c.ink)))),
          ),
        ),
      ),
    );
    Widget row(List<String> digits) => Expanded(child: Row(children: [for (final d in digits) key(d, onTap: () => unawaited(_digit(d)))]));
    return Column(
      key: const Key('lock-keypad'),
      children: [
        row(['1', '2', '3']),
        row(['4', '5', '6']),
        row(['7', '8', '9']),
        Expanded(
          child: Row(
            children: [
              const Expanded(child: SizedBox()),
              key('0', onTap: () => unawaited(_digit('0'))),
              key('back', k: const Key('lock-key-back'), onTap: _back, child: Icon(Icons.backspace_outlined, size: 20, color: c.dim)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _forgotForm(BuildContext context, KyoraColors c) {
    return Column(
      key: const Key('lock-forgot-form'),
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Entra con la cuenta de Kyora de este teléfono: se quita el PIN y pones otro en Config.', style: Holo.mono(size: 11.5, color: c.dim)),
        const SizedBox(height: 10),
        TextField(
          key: const Key('lock-forgot-user'),
          controller: _user,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Usuario o correo', isDense: true),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('lock-forgot-password'),
          controller: _password,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Contraseña', isDense: true),
          onSubmitted: (_) => unawaited(_forgot()),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: HoloTextButton(key: const Key('lock-forgot-send'), label: _busy ? 'Comprobando…' : 'Quitar el PIN', primary: true, onTap: _busy ? null : () => unawaited(_forgot())),
        ),
      ],
    );
  }
}
