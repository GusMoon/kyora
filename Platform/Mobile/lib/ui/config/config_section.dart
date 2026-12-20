import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../data/account_backend.dart';
import '../../data/background_playback.dart';
import '../../data/gesture_settings.dart';
import '../../data/password_vault.dart';
import '../../models/profile.dart';
import '../../state/app_lock_controller.dart';
import '../../state/contacts_controller.dart';
import '../../state/data_usage_controller.dart';
import '../../state/dock_controller.dart';
import '../../state/music_controller.dart';
import '../../state/server_controller.dart';
import '../../state/system_controller.dart';
import '../../state/users_controller.dart';
import '../../state/vault_controller.dart';
import '../../state/weather_controller.dart';
import '../../theme.dart';
import '../folder_settings.dart';
import 'data_usage_panel.dart';
import 'gestures_panel.dart';
import '../lock/app_lock_settings.dart';
import '../holo/app_icon_view.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';
import '../passwords_page.dart';
import '../settings_rows.dart';
import '../users_panel.dart';
import '../widgets/quick_apps.dart';
import '../widgets/hack_text.dart';

/// Una pestaña de Config.
class ConfigTab {
  const ConfigTab({required this.id, required this.label, required this.glyph, required this.builder, this.status});

  final String id;
  final String label;
  final HoloGlyph glyph;
  final WidgetBuilder builder;

  /// Un resumen corto bajo el nombre («ACTIVO», «Lima 21°»…).
  final String Function()? status;
}

/// **Config**: una columna de **pestañas** con sus iconos a la izquierda y, a la derecha, el **panel** de la elegida:
///
/// * **Cuenta**: con quién has entrado, cerrar sesión (o entrar si la sesión caducó).
/// * **Barra de apps**: los 6 lugares de la barra de abajo.
/// * **Pantalla de inicio**: que Mobile sea el launcher del teléfono.
/// * **Clima**: la ciudad.
/// * **Música**: la carpeta, «Reproducir al entrar» y la música en segundo plano.
/// * **Uso de datos**: qué se pausa cuando el teléfono usa datos móviles.
/// * **Servidor**: los límites del plan de Supabase.
/// * **Carpeta local**: la carpeta del teléfono que se ve en el Server.
/// * **Contraseñas**: la bóveda cifrada.
/// * **Usuarios**: las cuentas (solo el administrador).
class ConfigSection extends StatefulWidget {
  const ConfigSection({
    super.key,
    required this.music,
    required this.role,
    required this.onSignOut,
    this.username,
    this.account,
    this.expired,
    this.onSignIn,
    this.background,
    this.weather,
    this.dock,
    this.server,
    this.users,
    this.vault,
    this.passwords,
    this.gestures,
    this.system,
    this.contacts,
    this.appLock,
    this.dataUsage,
    this.initialTab,
  });

  final MusicController music;
  final Role role;
  final String? username;
  final Future<void> Function() onSignOut;
  final AccountBackend? account;
  final ValueListenable<bool>? expired;
  final VoidCallback? onSignIn;
  final BackgroundPlayback? background;
  final WeatherController? weather;
  final DockController? dock;
  final ServerController? server;
  final UsersController? users;
  final VaultController? vault;
  final PasswordBackend? passwords;
  final GestureSettings? gestures;
  final SystemController? system;
  final ContactsController? contacts;
  final AppLockController? appLock;
  final DataUsageController? dataUsage;
  final String? initialTab;

  @override
  State<ConfigSection> createState() => _ConfigSectionState();
}

class _ConfigSectionState extends State<ConfigSection> {
  late String _tab = widget.initialTab ?? 'account';

  @override
  void initState() {
    super.initState();
    widget.users?.start(); // al día mientras Config esté abierta
    unawaited(widget.vault?.checkAccess());
  }

  @override
  void dispose() {
    widget.users?.stop();
    super.dispose();
  }

  List<ConfigTab> _tabs() {
    final dock = widget.dock;
    final weather = widget.weather;
    final server = widget.server;
    final vault = widget.vault;
    final users = widget.users;
    final passwords = widget.passwords;
    return [
      ConfigTab(id: 'account', label: 'Cuenta', glyph: HoloGlyph.user, builder: _account, status: () => widget.username ?? roleLabel(widget.role)),
      if (dock != null) ...[
        ConfigTab(id: 'dock', label: 'Barra de apps', glyph: HoloGlyph.apps, builder: (_) => QuickAppsRows(dock: dock), status: () => '${dock.slots.whereType<Object>().length} de 6'),
        ConfigTab(id: 'icons', label: 'Iconos', glyph: HoloGlyph.image, builder: _icons, status: _iconsStatus),
        ConfigTab(
          id: 'launcher',
          label: 'Pantalla de inicio',
          glyph: HoloGlyph.home,
          builder: (context) => _column([_hint(context, 'Que Mobile sea lo primero que ves al abrir el teléfono.'), LauncherRow(dock: dock)]),
          status: () => dock.isLauncher ? 'Activa' : 'Inactiva',
        ),
      ],
      if (widget.gestures case final gestures?)
        ConfigTab(
          id: 'gestures',
          label: 'Gestos',
          glyph: HoloGlyph.home,
          builder: (_) => GesturesPanel(gestures: gestures, system: widget.system),
          status: () => '${gestures.onCount} de ${Gesture.values.length} activos',
        ),
      if (weather != null)
        ConfigTab(
          id: 'weather',
          label: 'Clima',
          glyph: HoloGlyph.weather,
          builder: (context) => _column([_hint(context, 'La ciudad del clima del panel de estado y del calendario.'), CityRow(weather: weather)]),
          status: () => weather.city ?? 'Sin ciudad',
        ),
      if (widget.dataUsage case final usage?)
        ConfigTab(
          id: 'data',
          label: 'Uso de datos',
          glyph: HoloGlyph.data,
          builder: (_) => DataUsagePanel(usage: usage, system: widget.system),
          status: () => !usage.saver
              ? 'Ahorro apagado'
              : usage.onMobile
              ? (usage.overridden ? 'Datos · todo permitido' : 'Datos · ${usage.paused.length} en pausa')
              : 'Wi-Fi · sin pausas',
        ),
      if (widget.appLock case final lock?)
        ConfigTab(
          id: 'applock',
          label: 'Bloqueo',
          glyph: HoloGlyph.lock,
          builder: (context) => _column([AppLockPanel(controller: lock)]),
          status: () => lock.enabled ? 'Con PIN' : 'Sin PIN',
        ),
      if (widget.contacts case final contacts?)
        ConfigTab(
          id: 'contacts',
          label: 'Contactos',
          glyph: HoloGlyph.phone,
          builder: (context) => _column([
            _hint(context, 'Chat → Contactos abre WhatsApp. A los números sin prefijo de país se les pone este.'),
            CountryCodeRow(contacts: contacts),
          ]),
          status: () => 'WhatsApp +${contacts.countryCode}',
        ),
      ConfigTab(id: 'music', label: 'Música', glyph: HoloGlyph.music, builder: _music, status: () => widget.music.settings.where),
      if (server != null)
        ConfigTab(
          id: 'server',
          label: 'Servidor',
          glyph: HoloGlyph.server,
          builder: (context) => _column([_hint(context, 'Los límites de tu plan de Supabase: se avisa al llegar al 80 %.'), ServerLimitsRow(controller: server)]),
          status: () => '${server.limits.dbMb} MB · ${server.limits.filesMb} MB',
        ),
      if (vault != null)
        ConfigTab(
          id: 'vault',
          label: 'Carpetas locales',
          glyph: HoloGlyph.folder,
          builder: (context) => _vault(context, vault),
          status: () => '${vault.favorites.length} favorita${vault.favorites.length == 1 ? '' : 's'}',
        ),
      if (passwords != null)
        ConfigTab(
          id: 'passwords',
          label: 'Contraseñas',
          glyph: HoloGlyph.lock,
          builder: (context) => _column([
            _hint(context, 'Tus contraseñas, cifradas en el teléfono con una contraseña maestra que nunca sale de él. Se abre a pantalla completa.'),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: HoloTextButton(
                key: const Key('config-open-passwords'),
                label: 'Abrir la bóveda',
                glyph: HoloGlyph.lock,
                primary: true,
                onTap: () => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PasswordsPage(backend: passwords)))),
              ),
            ),
          ]),
          status: () => 'Bóveda cifrada',
        ),
      if (users != null && widget.role == Role.admin)
        ConfigTab(id: 'users', label: 'Usuarios', glyph: HoloGlyph.users, builder: (_) => UsersPanel(controller: users), status: () => '${users.onlineCount} en línea'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tabs = _tabs();
    final current = tabs.firstWhere((t) => t.id == _tab, orElse: () => tabs.first);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.music, ?widget.gestures, ?widget.dock, ?widget.weather, ?widget.server, ?widget.vault, ?widget.users, ?widget.contacts, ?widget.appLock, ?widget.dataUsage]),
      builder: (context, _) => Material(
        type: MaterialType.transparency,
        child: Padding(
        key: const Key('settings-page'),
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: (MediaQuery.sizeOf(context).width * 0.28).clamp(150.0, 230.0),
              child: ListView(
                key: const Key('config-tabs'),
                padding: EdgeInsets.zero,
                children: [
                  for (final t in tabs)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: HoloTap(
                        key: Key('config-tab-${t.id}'),
                        onTap: () => setState(() => _tab = t.id),
                        builder: (context, pressed) {
                          final on = t.id == current.id;
                          return HoloPanel(
                            active: on || pressed,
                            glow: on,
                            radius: 10,
                            fill: on ? 1 : 0.4,
                            padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
                            child: Row(
                              children: [
                                HoloIcon(t.glyph, size: 18, color: on ? c.accent : c.ink),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(t.label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 10, color: c.ink, glow: on)),
                                      if (t.status != null)
                                        Text(t.status!(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.mono(size: 10.5, color: c.dim)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: HoloPanel(
                key: ValueKey('config-panel-${current.id}'),
                padding: const EdgeInsets.fromLTRB(16, 10, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        HoloIcon(current.glyph, size: 18),
                        const SizedBox(width: 10),
                        Expanded(child: HackText(current.label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 13, color: c.accent))),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const HoloLine(glow: false),
                    Expanded(
                      child: current.id == 'users'
                          // estas pantallas ya se desplazan solas
                          ? current.builder(context)
                          : SingleChildScrollView(padding: const EdgeInsets.only(right: 6, top: 4), child: current.builder(context)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  String _iconsStatus() {
    final icons = AppIconsScope.maybeOf(context);
    if (icons == null) return '';
    return icons.suggestAll ? 'Paquete en todas' : '${icons.chosen.length} elegidos';
  }

  /// «Iconos»: usar el paquete en todas las apps, y quitar los que se eligieron a mano.
  Widget _icons(BuildContext context) {
    final icons = AppIconsScope.maybeOf(context);
    if (icons == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: icons,
      builder: (context, _) => _column([
        _hint(context, 'Cambia el icono de cualquier app: mantenla en la cuadrícula (o en la barra) y elige «Cambiar icono…». Aquí, el paquete entero.'),
        SettingsRow(
          key: const Key('settings-icons-all'),
          icon: Icons.auto_awesome_outlined,
          title: 'Usar el paquete en todas las apps',
          subtitle: icons.suggestAll ? 'Cada app lleva el icono del paquete que mejor le va.' : 'Cada app lleva su icono de siempre, teñido de holograma.',
          trailing: Switch(value: icons.suggestAll, onChanged: (on) => unawaited(icons.setSuggestAll(on))),
        ),
        SettingsRow(
          key: const Key('settings-icons-reset'),
          icon: Icons.restart_alt_rounded,
          title: 'Quitar los iconos elegidos',
          subtitle: icons.chosen.isEmpty ? 'No has elegido ninguno.' : '${icons.chosen.length} ${icons.chosen.length == 1 ? 'app tiene' : 'apps tienen'} un icono elegido a mano.',
          danger: icons.chosen.isNotEmpty,
          onTap: icons.chosen.isEmpty ? null : () => unawaited(icons.clearAll()),
        ),
      ]),
    );
  }

  Widget _column(List<Widget> children) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children);

  Widget _hint(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 4),
    child: Text(text, style: Holo.text(size: 14, color: context.colors.dim)),
  );

  /// Pinta la cuenta según haya sesión o no (escucha la cuenta: al entrar o salir cambia sola).
  Widget _account(BuildContext context) {
    final account = widget.account;
    Widget build(bool signedIn, bool expired) => _column([
      _hint(
        context,
        signedIn
            ? 'Con quién has entrado.'
            : expired
            ? 'La sesión caducó. Entra de nuevo para el Server, la música de la PC y el calendario.'
            : 'Entra para el Server, la música de la PC y el calendario.',
      ),
      if (!signedIn) Text(expired ? 'SESIÓN CADUCADA' : 'SIN SESIÓN', style: Holo.label(size: 12, color: context.colors.warn)),
      if (signedIn) ...[
        SettingsRow(key: const Key('settings-account'), icon: Icons.person_outline, title: widget.username ?? 'Tu cuenta', subtitle: roleLabel(widget.role)),
        Text(widget.role == Role.admin ? 'ADMIN' : 'VISITANTE', style: Holo.label(size: 11, color: context.colors.accent)),
        const SizedBox(height: 8),
        SettingsRow(
          key: const Key('settings-sign-out'),
          icon: Icons.logout,
          title: 'Cerrar sesión',
          danger: true,
          onTap: () async {
            Navigator.of(context).popUntil((route) => route.isFirst);
            await widget.onSignOut();
          },
        ),
      ] else if (widget.onSignIn != null)
        SettingsRow(key: const Key('settings-sign-in'), icon: Icons.login, title: 'Iniciar sesión', subtitle: 'Con tu cuenta de administrador', onTap: widget.onSignIn),
    ]);
    if (account == null) return build(true, false);
    return StreamBuilder<void>(
      stream: account.authChanges,
      builder: (context, _) => widget.expired == null
          ? build(account.signedIn, false)
          : ValueListenableBuilder<bool>(valueListenable: widget.expired!, builder: (context, expired, _) => build(account.signedIn, expired)),
    );
  }

  Widget _music(BuildContext context) {
    final music = widget.music;
    return _column([
      _hint(context, 'Dónde se guardan las canciones y cómo empiezan a sonar.'),
      SettingsRow(
        key: const Key('settings-folder'),
        icon: Icons.folder_open_outlined,
        title: 'Carpeta de las canciones',
        subtitle: music.settings.where,
        onTap: () => showFolderSettings(context, music),
      ),
      AutoShuffleRow(music: music),
      AlbumDoubleTapRow(music: music),
      if (widget.background != null) BackgroundRow(background: widget.background!),
    ]);
  }

  Widget _vault(BuildContext context, VaultController vault) {
    final c = context.colors;
    final favorites = vault.favorites;
    return _column([
      _hint(context, 'Server › Local recorre todas las carpetas del teléfono. Tus favoritas salen arriba, en este orden: la primera es la de más prioridad.'),
      SettingsRow(
        key: const Key('settings-vault-access'),
        icon: Icons.sd_storage_outlined,
        title: 'Acceso a todos los archivos',
        subtitle: switch (vault.allFiles) {
          true => 'Concedido: se ven todas las carpetas.',
          false => 'Sin permiso: toca para darlo en Ajustes de Android.',
          null => 'Comprobando…',
        },
        danger: vault.allFiles == false,
        onTap: vault.allFiles == true ? null : () => unawaited(vault.askAllFiles()),
      ),
      for (var i = 0; i < favorites.length; i++)
        SettingsRow(
          key: Key('settings-favorite-$i'),
          icon: Icons.star_rounded,
          title: favorites[i].name,
          subtitle: favorites[i].uri.startsWith('/') ? favorites[i].uri : 'Elegida con el selector',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                key: Key('settings-favorite-up-$i'),
                tooltip: 'Subir',
                icon: Icon(Icons.keyboard_arrow_up_rounded, color: i == 0 ? c.dim : c.ink),
                onPressed: i == 0 ? null : () => unawaited(vault.moveFavorite(favorites[i].uri, -1)),
              ),
              IconButton(
                key: Key('settings-favorite-remove-$i'),
                tooltip: 'Quitar de favoritas',
                icon: Icon(Icons.close_rounded, color: c.warn),
                onPressed: () => unawaited(vault.removeFavorite(favorites[i].uri)),
              ),
            ],
          ),
        ),
      SettingsRow(
        key: const Key('settings-vault-folder'),
        icon: Icons.create_new_folder_outlined,
        title: 'Añadir una favorita con el selector',
        subtitle: 'También puedes añadir la carpeta en la que estés desde Server › Local.',
        onTap: () => unawaited(vault.pick()),
      ),
      if (vault.error != null)
        Padding(padding: const EdgeInsets.only(top: 8), child: Text(vault.error!, key: const Key('settings-vault-error'), style: Holo.text(size: 14, color: c.warn))),
    ]);
  }
}
