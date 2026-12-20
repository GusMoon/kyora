import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/chat_backend.dart';
import '../theme.dart';
import 'holo/holo.dart';
import 'holo/holo_panel.dart';
import 'mobile_shell.dart' show BrandMark;
import 'widgets/pixel_glyph.dart';

/// El acceso del **administrador**: su correo y contraseña (los mismos que la PC). La sesión queda guardada en el teléfono; la contraseña no.
/// Ya no se puede crear una cuenta aquí: las cuentas las crea el administrador (los visitantes entran por Ajustes, con su nombre).
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.onSignIn, this.notice});

  final Future<void> Function(String email, String password) onSignIn;

  /// Un aviso de la puerta de acceso (por ejemplo, «esa cuenta no es de administrador»): sale aunque esta pantalla se haya vuelto a abrir.
  final ValueListenable<String?>? notice;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hide = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Escribe tu correo y tu contraseña.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSignIn(_email.text, _password.text);
      // Al entrar, la pantalla cambia sola (la puerta de acceso escucha la sesión).
    } on ChatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // en horizontal: la marca a la izquierda y el panel de acceso a la derecha; lo de dentro se desplaza si el teclado lo tapa
    final form = HoloPanel(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('ACCESO', style: Holo.label(size: 13, color: c.accent)),
          const SizedBox(height: 4),
          Text('Tu correo y tu contraseña de administrador.', style: Holo.text(size: 13, color: c.dim)),
          const SizedBox(height: 14),
          TextField(
            key: const Key('email'),
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(hintText: 'Correo', isDense: true),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('password'),
            controller: _password,
            obscureText: _hide,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: 'Contraseña',
              isDense: true,
              suffixIcon: IconButton(
                tooltip: _hide ? 'Mostrar' : 'Ocultar',
                icon: LcdIcon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: c.dim),
                onPressed: () => setState(() => _hide = !_hide),
              ),
            ),
          ),
          if (widget.notice != null)
            ValueListenableBuilder<String?>(
              valueListenable: widget.notice!,
              builder: (context, text, _) => text == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(text, key: const Key('login-notice'), textAlign: TextAlign.center, style: TextStyle(color: c.warn)),
                    ),
            ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, key: const Key('login-error'), textAlign: TextAlign.center, style: TextStyle(color: c.warn)),
          ],
          const SizedBox(height: 14),
          FilledButton(
            key: const Key('login-button'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            onPressed: _busy ? null : _submit,
            child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)) : const Text('Entrar'),
          ),
        ],
      ),
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const FittedBox(fit: BoxFit.scaleDown, child: BrandMark(size: 24)),
                    const SizedBox(height: 14),
                    Text('Kyora', style: Holo.text(size: 15, color: c.dim)),
                    const SizedBox(height: 4),
                    Text('Mobile · tu PC, tu música y tus archivos en el teléfono.', style: Holo.text(size: 13, color: c.dim)),
                  ],
                ),
              ),
              const SizedBox(width: 24),
              SizedBox(
                width: (MediaQuery.sizeOf(context).width * 0.5).clamp(240.0, 380.0),
                child: Center(child: SingleChildScrollView(child: form)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
