import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart' show TileProvider;

import '../models/presence.dart';
import '../models/profile.dart';
import '../state/users_controller.dart';
import '../theme.dart';
import 'locations_page.dart';
import 'settings_rows.dart';

/// El panel **Usuarios** del administrador (en Configuración): todas las cuentas con un punto verde si están en línea (o hace cuánto se
/// vieron), su rol, si ya verificaron su código, su **correo** y su **contraseña** (oculta hasta tocar el ojo). Desde aquí se crea una cuenta
/// y se le entrega su código de 6 dígitos, se cambia la contraseña o el rol, se pide un código nuevo o se quita el acceso, y se abre el mapa
/// de **ubicaciones**.
class UsersPanel extends StatelessWidget {
  const UsersPanel({super.key, required this.controller, this.now, this.shrinkWrap = false, this.mapTiles});

  /// Los cuadros del mapa (en las pruebas, falsos).
  final TileProvider? mapTiles;

  final UsersController controller;

  /// Del alto de su contenido, sin desplazarse por sí mismo (dentro de algo que ya se desplaza, como Configuración con CyberKyora).
  final bool shrinkWrap;

  /// El reloj (en las pruebas, uno fijo).
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final entries = controller.entries;
        return ListView(
          shrinkWrap: shrinkWrap,
          physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'Las cuentas las creas tú. ${controller.onlineCount} en línea de ${entries.length}.',
                key: const Key('users-count'),
                style: lcdStatus(size: 15, color: c.dim),
              ),
            ),
            SettingsRow(
              key: const Key('users-create'),
              icon: Icons.person_add_alt_1_outlined,
              title: 'Crear cuenta',
              subtitle: 'Usuario o correo y contraseña; te da un código de 6 dígitos',
              trailing: Icon(Icons.chevron_right, color: c.dim),
              onTap: controller.busy ? null : () => unawaited(_create(context)),
            ),
            Divider(height: 1, thickness: 1, color: c.edge),
            SettingsRow(
              key: const Key('users-locations'),
              icon: Icons.map_outlined,
              title: 'Ubicaciones',
              subtitle: 'En tiempo real, de quien aceptó compartirla en HERA',
              trailing: Icon(Icons.chevron_right, color: c.dim),
              onTap: () => _openMap(context),
            ),
            Divider(height: 1, thickness: 1, color: c.edge),
            SettingsRow(
              key: const Key('users-refresh'),
              icon: Icons.refresh_rounded,
              title: 'Actualizar',
              onTap: () => unawaited(controller.refresh()),
            ),
            if (controller.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(controller.error!, key: const Key('users-error'), style: lcdStatus(size: 15, color: c.warn)),
              ),
            if (controller.credentialsError != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(controller.credentialsError!, key: const Key('users-credentials-error'), style: lcdStatus(size: 15, color: c.warn)),
              ),
            const SizedBox(height: 8),
            if (controller.loading)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)))
            else
              for (final e in entries) ...[
                Divider(height: 1, thickness: 1, color: c.edge),
                _Row(key: ValueKey(e.id), entry: e, credential: controller.credentials[e.id], now: (now ?? DateTime.now)(), onTap: () => unawaited(_actions(context, e))),
              ],
          ],
        );
      },
    );
  }

  void _openMap(BuildContext context, {String? focus}) =>
      unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LocationsPage(users: controller, focus: focus, tiles: mapTiles, now: now))));

  Future<void> _create(BuildContext context) async {
    final request = await showDialog<_NewAccount>(context: context, builder: (_) => const _CreateDialog());
    if (request == null || !context.mounted) return;
    final issued = await controller.create(username: request.username, password: request.password, role: request.role, email: request.email);
    if (!context.mounted) return;
    if (issued == null) return; // el motivo queda en controller.error
    await _showCode(context, issued, created: true, password: request.password);
  }

  Future<void> _changePassword(BuildContext context, PresenceEntry e) async {
    final password = await showDialog<String>(context: context, builder: (_) => _PasswordDialog(username: e.username));
    if (password == null) return;
    await controller.changePassword(e.id, password);
  }

  Future<void> _actions(BuildContext context, PresenceEntry e) async {
    if (e.me) return; // con tu propia cuenta no se hace nada desde aquí
    final choice = await showDialog<_Action>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(e.username),
        children: [
          SimpleDialogOption(key: const Key('users-act-password'), onPressed: () => Navigator.of(context).pop(_Action.password), child: const Text('Cambiar contraseña')),
          SimpleDialogOption(key: const Key('users-act-location'), onPressed: () => Navigator.of(context).pop(_Action.location), child: const Text('Ver ubicación')),
          SimpleDialogOption(
            key: const Key('users-act-role'),
            onPressed: () => Navigator.of(context).pop(_Action.role),
            child: Text(e.role == Role.admin ? 'Pasar a visitante' : 'Pasar a administrador'),
          ),
          SimpleDialogOption(key: const Key('users-act-code'), onPressed: () => Navigator.of(context).pop(_Action.code), child: const Text('Código nuevo (pide verificar otra vez)')),
          SimpleDialogOption(key: const Key('users-act-remove'), onPressed: () => Navigator.of(context).pop(_Action.remove), child: Text('Quitar acceso', style: TextStyle(color: context.colors.warn))),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case _Action.password:
        await _changePassword(context, e);
      case _Action.location:
        _openMap(context, focus: e.id);
      case _Action.role:
        await controller.changeRole(e, e.role == Role.admin ? Role.intern : Role.admin);
      case _Action.code:
        final issued = await controller.newCode(e);
        if (issued != null && context.mounted) await _showCode(context, issued, created: false);
      case _Action.remove:
        final yes = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('¿Quitar a ${e.username}?'),
            content: const Text('Pierde el acceso y su cuenta se borra.'),
            actions: [
              TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancelar')),
              TextButton(key: const Key('users-confirm-remove'), onPressed: () => Navigator.of(context).pop(true), child: Text('Quitar', style: TextStyle(color: context.colors.warn))),
            ],
          ),
        );
        if (yes == true) await controller.remove(e);
    }
  }

  Future<void> _showCode(BuildContext context, IssuedCode issued, {required bool created, String? password}) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(created ? 'Cuenta creada' : 'Código nuevo'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (password != null) ...[
                SelectableText('Correo: ${issued.email ?? issued.username}\nContraseña: $password', key: const Key('users-new-credentials'), style: TextStyle(fontFamily: monoFont, fontSize: 16, color: context.colors.ink)),
                const SizedBox(height: 12),
              ],
              Text('Entrégale a ${issued.username} este código. Lo escribe una sola vez al entrar y caduca en 72 horas.'),
              const SizedBox(height: 16),
              Center(
                child: SelectableText(
                  issued.code,
                  key: const Key('users-code'),
                  style: TextStyle(fontFamily: monoFont, fontSize: 40, fontWeight: FontWeight.w700, letterSpacing: 8, color: context.colors.accent),
                ),
              ),
              const SizedBox(height: 12),
              Text('No se vuelve a mostrar. Si se pierde, pide uno nuevo.', style: lcdStatus(size: 14, color: context.colors.dim)),
            ],
          ),
          actions: [
            if (password != null)
              TextButton(
                key: const Key('users-copy-all'),
                onPressed: () => unawaited(Clipboard.setData(ClipboardData(text: 'Correo: ${issued.email ?? issued.username}\nContraseña: $password\nCódigo: ${issued.code}'))),
                child: const Text('Copiar datos'),
              ),
            TextButton(key: const Key('users-code-done'), onPressed: () => Navigator.of(context).pop(), child: const Text('Listo')),
          ],
        ),
      );
}

enum _Action { password, location, role, code, remove }

class _Row extends StatefulWidget {
  const _Row({super.key, required this.entry, required this.credential, required this.now, required this.onTap});

  final PresenceEntry entry;
  final Credential? credential;
  final DateTime now;
  final VoidCallback onTap;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _show = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final entry = widget.entry;
    final credential = widget.credential;
    final status = lastSeenText(entry, widget.now);
    final extra = [
      roleLabel(entry.role),
      if (!entry.verified) (entry.codePending ? 'código pendiente' : 'sin verificar'),
      status,
    ].join(' · ');
    return SettingsRow(
      key: Key('users-row-${entry.username}'),
      leading: Padding(padding: const EdgeInsets.all(5), child: Icon(Icons.circle, size: 14, color: entry.online ? c.ok : c.dim)),
      title: entry.me ? '${entry.username} (tú)' : entry.username,
      subtitle: extra,
      trailing: entry.me ? null : Icon(Icons.more_horiz, color: c.dim),
      onTap: entry.me ? null : widget.onTap,
      below: credential == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 6, left: 38),
              child: Column(
                children: [
                  _line(context, id: 'email', label: 'Correo', value: credential.email, copy: credential.email),
                  // la tuya no se guarda aquí
                  if (!entry.me)
                    _line(
                      context,
                      id: 'password',
                      label: 'Contraseña',
                      value: credential.password == null ? 'no guardada: cámbiala para verla' : (_show ? credential.password! : '••••••••'),
                      copy: credential.password,
                      eye: credential.password != null,
                    ),
                ],
              ),
            ),
    );
  }

  Widget _line(BuildContext context, {required String id, required String label, required String value, String? copy, bool eye = false}) {
    final c = context.colors;
    Widget button(String key, String tooltip, IconData icon, VoidCallback onPressed) => IconButton(
          key: Key(key),
          tooltip: tooltip,
          visualDensity: VisualDensity.compact,
          icon: Icon(icon, size: 18, color: c.accent),
          onPressed: onPressed,
        );
    final name = widget.entry.username;
    return Row(
      children: [
        SizedBox(width: 108, child: Text(label, maxLines: 1, style: lcdStatus(size: 14, color: c.dim))),
        Expanded(child: Text(value, key: Key('users-$id-$name'), style: TextStyle(fontFamily: monoFont, fontSize: 14, color: c.ink))),
        if (eye) button('users-eye-$name', _show ? 'Ocultar' : 'Ver contraseña', _show ? Icons.visibility_off_rounded : Icons.visibility_rounded, () => setState(() => _show = !_show)),
        if (copy != null) button('users-copy-$id-$name', 'Copiar', Icons.copy_rounded, () => unawaited(Clipboard.setData(ClipboardData(text: copy)))),
      ],
    );
  }
}

class _NewAccount {
  const _NewAccount(this.username, this.password, this.role, {this.email});

  final String username;
  final String password;
  final Role role;
  final String? email;
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.username});

  final String username;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (_password.text.length < 6) {
      setState(() => _error = 'La contraseña debe tener al menos 6 caracteres.');
      return;
    }
    Navigator.of(context).pop(_password.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Contraseña de ${widget.username}'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(key: const Key('users-password'), controller: _password, autofocus: true, onSubmitted: (_) => _submit(), decoration: const InputDecoration(hintText: 'Contraseña nueva')),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: context.colors.warn))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
          TextButton(key: const Key('users-password-submit'), onPressed: _submit, child: const Text('Guardar')),
        ],
      );
}

class _CreateDialog extends StatefulWidget {
  const _CreateDialog();

  @override
  State<_CreateDialog> createState() => _CreateDialogState();
}

class _CreateDialogState extends State<_CreateDialog> {
  final _name = TextEditingController();
  final _password = TextEditingController();
  Role _role = Role.intern;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    var name = _name.text.trim().toLowerCase();
    String? email;
    if (name.contains('@')) {
      if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(name)) {
        setState(() => _error = 'Ese correo no parece válido.');
        return;
      }
      email = name;
      name = usernameFromEmail(name);
    }
    if (!RegExp(r'^[a-z0-9][a-z0-9._-]{1,22}[a-z0-9]$').hasMatch(name) || name.contains('..')) {
      setState(() => _error = 'El nombre: 3 a 24 caracteres, minúsculas, números, punto, guion o guion bajo.');
      return;
    }
    if (_password.text.length < 6) {
      setState(() => _error = 'La contraseña debe tener al menos 6 caracteres.');
      return;
    }
    Navigator.of(context).pop(_NewAccount(name, _password.text, _role, email: email));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Crear cuenta'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(key: const Key('users-new-name'), controller: _name, autofocus: true, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(hintText: 'Usuario o correo')),
            const SizedBox(height: 12),
            TextField(key: const Key('users-new-password'), controller: _password, decoration: const InputDecoration(hintText: 'Contraseña')),
            const SizedBox(height: 14),
            SegmentedButton<Role>(
              key: const Key('users-new-role'),
              segments: const [
                ButtonSegment(value: Role.intern, label: Text('Visitante')),
                ButtonSegment(value: Role.admin, label: Text('Admin')),
              ],
              selected: {_role},
              onSelectionChanged: (s) => setState(() => _role = s.first),
            ),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, key: const Key('users-new-error'), style: TextStyle(color: context.colors.warn))),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        TextButton(key: const Key('users-new-submit'), onPressed: _submit, child: const Text('Crear')),
      ],
    );
  }
}

/// El nombre de usuario que sale de un correo: lo de antes de la @, solo con lo que admite un nombre (3 a 24 caracteres).
String usernameFromEmail(String email) {
  var name = email.split('@').first.toLowerCase().replaceAll(RegExp(r'[^a-z0-9._-]'), '').replaceAll(RegExp(r'\.{2,}'), '.');
  name = name.replaceAll(RegExp(r'^[._-]+'), '');
  if (name.length > 24) name = name.substring(0, 24);
  name = name.replaceAll(RegExp(r'[._-]+$'), '');
  // muy corto: se completa para que valga como nombre
  if (name.length < 3) name = '${name.isEmpty ? 'u' : name}-01';
  return name;
}
