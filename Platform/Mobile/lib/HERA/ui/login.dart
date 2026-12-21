/// La entrada: usuario y contraseña una sola vez. Las cuentas las crea el administrador desde Kyora.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../kyora/data/chatBackend.dart';
import '../state/heraState.dart';
import '../theme/widgets.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.onEntered, required this.onWithoutAccount});

  /// Entró bien.
  final VoidCallback onEntered;

  /// Prefiere usar HERA sin cuenta.
  final VoidCallback onWithoutAccount;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  bool _needsCode = false;
  bool _busy = false;
  bool _hidden = true;
  String? _error;

  @override
  void dispose() {
    _user.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _enter() async {
    final user = _user.text.trim();
    final password = _password.text;
    final code = _code.text.trim();
    if (_busy) return;
    if (user.isEmpty || password.isEmpty) {
      setState(() => _error = 'Escribe tu usuario o correo y tu contraseña.');
      return;
    }
    if (_needsCode && code.length != 6) {
      setState(() => _error = 'Escribe el código de 6 dígitos.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final state = HeraScope.of(context);
    final account = state.services.account;
    try {
      if (_needsCode) {
        await account.claimAccount(code);
      } else {
        await account.signIn(user, password);
      }
      final id = account.userId;
      if (id == null) throw const ChatException('No se pudo entrar. Vuelve a intentarlo.');
      // si no se puede leer el perfil, se usa lo escrito
      var name = user.split('@').first;
      try {
        final profile = await account.myProfile();
        // la primera vez de una cuenta nueva hay que canjear el código que dio el administrador
        if (profile != null && !profile.verified && !_needsCode) {
          if (mounted) setState(() => _needsCode = true);
          return;
        }
        name = profile?.username ?? name;
      } on ChatException {
        // sin perfil se entra igual
      }
      await state.settings.signedIn(username: name, userId: id);
      if (mounted) widget.onEntered();
    } on ChatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: heraOverlay,
    child: Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Hc.bgTop, Hc.bgBottom])),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(color: Hc.wine, borderRadius: BorderRadius.circular(22)),
                      child: Center(child: Text('H', style: hTitle(38, color: Hc.onWine))),
                    ),
                    const SizedBox(height: 14),
                    Text('HERA', style: hTitle(30, color: Hc.wine)),
                    const SizedBox(height: 4),
                    Text('Entra con la cuenta que te dieron', style: hBody(14, color: Hc.muted)),
                    const SizedBox(height: 22),
                    HeraCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          TextField(
                            key: const Key('login-user'),
                            controller: _user,
                            textInputAction: TextInputAction.next,
                            autocorrect: false,
                            keyboardType: TextInputType.emailAddress,
                            decoration: InputDecoration(labelText: 'Usuario o correo', prefixIcon: Icon(Icons.person_rounded, color: Hc.wine)),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            key: const Key('login-password'),
                            controller: _password,
                            obscureText: _hidden,
                            onSubmitted: (_) => _enter(),
                            decoration: InputDecoration(
                              labelText: 'Contraseña',
                              prefixIcon: Icon(Icons.lock_rounded, color: Hc.wine),
                              suffixIcon: IconButton(
                                tooltip: _hidden ? 'Ver contraseña' : 'Ocultar contraseña',
                                icon: Icon(_hidden ? Icons.visibility_rounded : Icons.visibility_off_rounded, color: Hc.muted),
                                onPressed: () => setState(() => _hidden = !_hidden),
                              ),
                            ),
                          ),
                          if (_needsCode) ...[
                            const SizedBox(height: 12),
                            Text('Es la primera vez: escribe el código de 6 dígitos que te dio el administrador.', style: hBody(13, color: Hc.muted)),
                            const SizedBox(height: 8),
                            TextField(
                              key: const Key('login-code'),
                              controller: _code,
                              keyboardType: TextInputType.number,
                              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                              textAlign: TextAlign.center,
                              style: hMono(20, color: Hc.ink),
                              onSubmitted: (_) => _enter(),
                              decoration: const InputDecoration(labelText: 'Código'),
                            ),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Text(_error!, key: const Key('login-error'), textAlign: TextAlign.center, style: hBody(13, color: Hc.danger, weight: 700)),
                          ],
                          const SizedBox(height: 16),
                          HeraButton(key: const Key('login-enter'), label: _busy ? 'Entrando…' : 'Entrar', expand: true, onTap: _busy ? null : _enter),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    HeraButton(key: const Key('login-guest'), label: 'Usar sin cuenta', icon: Icons.phone_android_rounded, soft: true, expand: true, onTap: _busy ? null : widget.onWithoutAccount),
                    const SizedBox(height: 8),
                    Text(
                      'Sin cuenta puedes usar la música, las imágenes, los archivos y la TV de tu teléfono. El chat y lo que te manda el administrador se activan cuando entras con tu correo.',
                      textAlign: TextAlign.center,
                      style: hBody(12, color: Hc.muted),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
