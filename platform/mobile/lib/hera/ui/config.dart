/// **Configuración**: perfil, conexión, carpetas, avisos, PIN, respaldo y cerrar sesión.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../kyora/util/format.dart';
import '../app.dart';
import '../state/heraState.dart';
import '../theme/widgets.dart';
import 'location.dart';
import 'pin.dart';
import 'shell.dart';

class ConfigScreen extends StatefulWidget {
  const ConfigScreen({super.key});

  @override
  State<ConfigScreen> createState() => _ConfigScreenState();
}

class _ConfigScreenState extends State<ConfigScreen> {
  int? _cacheBytes;
  bool _measured = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_measured) return;
    _measured = true;
    unawaited(_measureCache(HeraScope.of(context)));
  }

  Future<void> _measureCache(HeraState state) async {
    final path = await state.services.cacheDir?.call();
    var total = 0;
    if (path != null) {
      try {
        await for (final item in Directory(path).list(recursive: true, followLinks: false)) {
          if (item is File) total += await item.length();
        }
      } on FileSystemException {
        // lo que se pudo contar
      }
    }
    if (mounted) setState(() => _cacheBytes = total);
  }

  Future<void> _cleanCache(HeraState state) async {
    final path = await state.services.cacheDir?.call();
    if (path != null) {
      try {
        await for (final item in Directory(path).list(followLinks: false)) {
          await item.delete(recursive: true);
        }
      } on FileSystemException {
        // algo estaba en uso: se queda
      }
    }
    PaintingBinding.instance.imageCache.clear();
    if (!mounted) return;
    heraToast(context, 'Caché limpia.');
    await _measureCache(state);
  }

  Future<void> _toggleLock(HeraState state, bool on) async {
    if (on) {
      if (!state.lock.enabled) {
        final created = await heraPush<bool>(context, const NewPinScreen());
        if (created != true) return;
      }
      state.filesUnlocked = false;
      await state.settings.setLockFiles(true);
      return;
    }
    // quitarlo pide el PIN
    state.filesUnlocked = false;
    if (!await ensureFilesUnlocked(context)) return;
    await state.settings.setLockFiles(false);
    await state.lock.removePin();
  }

  /// Guarda recordatorios, mensajes y ajustes en un archivo dentro de Descargas/HERA.
  Future<void> _export(HeraState state) async {
    final root = state.library.root;
    if (root == null) {
      heraToast(context, 'Primero da acceso a tus archivos.');
      return;
    }
    final now = (state.services.now ?? DateTime.now)();
    String two(int n) => '$n'.padLeft(2, '0');
    final data = {
      'app': 'HERA',
      'fecha': now.toIso8601String(),
      'usuario': state.settings.username,
      'recordatorios': [for (final r in state.reminders.items) r.toJson()],
      'mensajes': [for (final m in state.chat.messages) m.toJson()],
      'ajustes': {'sinConexion': state.settings.offline, 'sincronizarConWifi': state.settings.wifiSync, 'avisos': state.settings.chatAlerts},
    };
    final name = 'respaldo-hera-${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}.json';
    try {
      final dir = Directory('$root/Download/HERA')..createSync(recursive: true);
      File('${dir.path}/$name').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(data));
      await state.library.mediaScan(['${dir.path}/$name']);
      await state.library.refresh();
      if (mounted) heraToast(context, 'Respaldo guardado en Descargas/HERA.');
    } on FileSystemException {
      if (mounted) heraToast(context, 'No se pudo guardar el respaldo.');
    }
  }

  Future<void> _toggleLocation(HeraState state, bool on) async {
    if (!on) {
      await state.location.disable();
      return;
    }
    final yes = await heraConfirm(context, title: 'Compartir tu ubicación', message: locationNotice, accept: 'Aceptar y compartir');
    if (!yes) return;
    if (await state.location.enable()) {
      if (!state.location.background) await state.location.askBackground();
    } else {
      await state.location.openSettings();
    }
  }

  /// El selector deja la foto en la caché, que Android vacía cuando quiere: se guarda una copia propia (y se quita la anterior).
  Future<String> _keepPhoto(String picked, String? previous) async {
    try {
      final dir = await getApplicationSupportDirectory();
      final kept = await File(picked).copy('${dir.path}/avatar_${DateTime.now().millisecondsSinceEpoch}${p.extension(picked)}');
      if (previous != null && previous.startsWith(dir.path) && await File(previous).exists()) await File(previous).delete();
      return kept.path;
    } on Object {
      return picked;
    }
  }

  Future<void> _signOut(HeraState state) async {
    final session = HeraSession.of(context);
    final ok = await heraConfirm(context, title: 'Cerrar sesión', message: 'Para volver a entrar necesitarás tu contraseña. Tus archivos y recordatorios se quedan en el teléfono.', accept: 'Salir');
    if (ok) await session.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    final settings = state.settings;
    return ListenableBuilder(
      listenable: Listenable.merge([settings, state.library, state.network, state.music, state.lock, state.location]),
      builder: (context, _) {
        final free = state.network.stats?.storageFree;
        final library = state.library;
        final folders = library.volumes.length;
        return HeraScaffold(
          header: const HeraBackHeader('Configuración', trailing: NetworkButton()),
          body: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              HeraCard(
                sand: true,
                radius: 20,
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    InkWell(
                      key: const Key('config-avatar'),
                      customBorder: const CircleBorder(),
                      onTap: () async {
                        final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 512);
                        if (picked != null) await settings.setAvatar(await _keepPhoto(picked.path, settings.avatarPath));
                      },
                      child: HeraAvatar(name: settings.displayName, imagePath: settings.avatarPath, size: 62),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          InkWell(
                            key: const Key('config-name'),
                            onTap: () async {
                              final name = await heraAskText(context, title: 'Tu nombre', initial: settings.displayName);
                              if (name != null) await settings.setDisplayName(name);
                            },
                            child: Text(settings.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: hTitle(18)),
                          ),
                          Text(state.guest ? 'Sin cuenta · solo lo del teléfono' : '@${settings.username} · ${state.signedIn ? 'Perfil local' : 'Sesión caducada: vuelve a entrar'}', style: hBody(12, color: Hc.muted)),
                          const SizedBox(height: 6),
                          HeraTag(free == null ? 'Espacio: calculando…' : '${humanSize(free)} disponibles', wine: true),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const HeraSection('Apariencia'),
              HeraChips(
                labels: const ['Automático', 'Claro', 'Oscuro'],
                selected: const ['auto', 'light', 'dark'].indexOf(settings.themeMode).clamp(0, 2),
                onSelected: (i) => unawaited(settings.setThemeMode(const ['auto', 'light', 'dark'][i])),
              ),
              const SizedBox(height: 6),
              Text('«Automático» sigue al teléfono.', style: hBody(12, color: Hc.muted)),
              const HeraSection('Conexión y sincronización'),
              HeraList(
                children: [
                  _Toggle(id: 'offline', icon: Icons.wifi_off_rounded, title: 'Modo sin conexión', subtitle: 'Usar solo archivos y MP3 locales', value: settings.offline, onChanged: settings.setOffline),
                  _Toggle(id: 'wifi-sync', icon: Icons.sync_rounded, title: 'Sincronizar al conectar Wi-Fi', subtitle: 'Enviar mensajes en espera', value: settings.wifiSync, onChanged: settings.setWifiSync),
                ],
              ),
              const HeraSection('Almacenamiento y carpetas'),
              HeraList(
                children: [
                  HeraRow(
                    key: const Key('config-music-folder'),
                    leading: const HeraIconBox.sand(Icons.library_music_rounded),
                    title: 'Carpeta de MP3 locales',
                    subtitle: state.music.settings.hasTree ? '/${state.music.settings.where}' : 'Sin elegir',
                    trailing: Icon(Icons.chevron_right_rounded, color: Hc.muted),
                    onTap: () async {
                      final picked = await state.music.pickFolder();
                      if (picked == null) return;
                      await state.music.updateSettings(state.music.settings.withTree(picked.uri, picked.name));
                      await state.local.refresh();
                    },
                  ),
                  HeraRow(
                    key: const Key('config-access'),
                    leading: const HeraIconBox(Icons.folder_open_rounded),
                    title: 'Acceso a archivos e imágenes',
                    subtitle: library.access == true ? 'Permiso activo · ${folders == 1 ? '1 almacenamiento' : '$folders almacenamientos'}' : 'Sin permiso: toca para darlo',
                    trailing: Icon(Icons.chevron_right_rounded, color: Hc.muted),
                    onTap: () => unawaited(library.askAccess()),
                  ),
                  HeraRow(
                    leading: const HeraIconBox.sand(Icons.cleaning_services_rounded),
                    title: 'Caché temporal',
                    subtitle: _cacheBytes == null ? 'Calculando…' : '${humanSize(_cacheBytes!)} ocupados',
                    trailing: HeraLink('Limpiar', onTap: () => unawaited(_cleanCache(state))),
                  ),
                ],
              ),
              if (!state.guest && state.location.available) ...[
                const HeraSection('Ubicación'),
                HeraList(
                  children: [
                    _Toggle(
                      id: 'location',
                      icon: Icons.location_on_rounded,
                      title: 'Compartir mi ubicación',
                      subtitle: settings.shareLocation ? 'El administrador la ve en tiempo real' : 'Nadie ve dónde estás',
                      value: settings.shareLocation,
                      onChanged: (on) => _toggleLocation(state, on),
                    ),
                    if (settings.shareLocation && !state.location.background)
                      HeraRow(
                        key: const Key('config-location-background'),
                        leading: const HeraIconBox.sand(Icons.restart_alt_rounded),
                        title: 'Permitir todo el tiempo',
                        subtitle: 'Para que siga tras reiniciar el teléfono',
                        trailing: Icon(Icons.chevron_right_rounded, color: Hc.muted),
                        onTap: () => unawaited(state.location.askBackground()),
                      ),
                  ],
                ),
                if (state.location.problem != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                    child: Text(state.location.problem!, key: const Key('config-location-problem'), style: hBody(12, color: Hc.danger, weight: 700)),
                  ),
              ],
              const HeraSection('Notificaciones y privacidad'),
              HeraList(
                children: [
                  _Toggle(id: 'alerts', icon: Icons.notifications_rounded, title: 'Avisos de chat', subtitle: 'Aviso cuando te escriben', value: settings.chatAlerts, onChanged: settings.setChatAlerts),
                  _Toggle(
                    id: 'lock',
                    icon: Icons.lock_rounded,
                    title: 'Bloqueo con PIN local',
                    subtitle: 'Pedir clave al abrir archivos',
                    value: settings.lockFiles && state.lock.enabled,
                    onChanged: (on) => _toggleLock(state, on),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              HeraButton(key: const Key('config-export'), label: 'Exportar respaldo local', pink: true, expand: true, onTap: () => unawaited(_export(state))),
              const SizedBox(height: 10),
              if (state.guest)
                HeraButton(key: const Key('config-sign-in'), label: 'Entrar con mi correo', icon: Icons.login_rounded, expand: true, onTap: HeraSession.of(context).signIn)
              else
                HeraButton(key: const Key('config-sign-out'), label: 'Cerrar sesión', icon: Icons.logout_rounded, soft: true, expand: true, onTap: () => unawaited(_signOut(state))),
            ],
          ),
        );
      },
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({required this.id, required this.icon, required this.title, required this.subtitle, required this.value, required this.onChanged});

  final String id;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final Future<void> Function(bool value) onChanged;

  @override
  Widget build(BuildContext context) => HeraRow(
    leading: HeraIconBox(icon, color: value ? Hc.pink : Hc.sand),
    title: title,
    subtitle: subtitle,
    trailing: Switch(key: Key('switch-$id'), value: value, onChanged: (v) => unawaited(onChanged(v))),
  );
}
