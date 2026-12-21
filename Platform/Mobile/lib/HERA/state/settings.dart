/// Los ajustes de HERA y el estado de la red: de ellos sale si se puede hablar con el servidor.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../kyora/data/dataUsage.dart';
import '../../kyora/data/systemInfo.dart';
import '../data/store.dart';

class HeraSettings extends ChangeNotifier {
  HeraSettings(this._store);

  final HeraStore _store;

  String get displayName => _store.get('name') ?? (username.isEmpty ? 'Invitado' : username);
  String get username => _store.get('username') ?? '';
  String? get avatarPath => _store.get('avatar');

  /// Cómo llama esta persona a quien le escribe en el chat.
  String get adminName => _store.get('adminName') ?? 'Administrador';

  /// La tele preferida (su identificador).
  String? get favoriteTv => _store.get('favoriteTv');

  /// Apariencia: «auto» (como el teléfono), «light» o «dark».
  String get themeMode => _store.get('theme') ?? 'auto';

  /// Entró sin cuenta: solo usa lo que no necesita internet.
  bool get withoutAccount => _store.get('guest') == 'true';

  /// La cuenta que entró en este teléfono (con ella se puede usar lo local aunque la sesión caduque).
  String? get userId => _store.get('userId');

  /// «Modo sin conexión»: usar solo lo que hay en el teléfono.
  bool get offline => _store.get('offline') == 'true';

  /// Con el modo sin conexión, mandar lo pendiente al conectar a una Wi-Fi.
  bool get wifiSync => _store.get('wifiSync') != 'false';

  bool get chatAlerts => _store.get('chatAlerts') != 'false';

  /// Pedir el PIN al abrir archivos e imágenes.
  bool get lockFiles => _store.get('lockFiles') == 'true';

  /// ¿Comparte su ubicación? (lo aceptó y no lo ha quitado).
  bool get shareLocation => _store.get('shareLocation') == 'true';

  /// ¿Ya se le preguntó al entrar?
  bool get locationAsked => _store.get('locationAsked') == 'true';

  /// Quitó la ubicación sin conexión: falta avisar al servidor.
  bool get locationStopPending => _store.get('locationStop') == 'true';

  Future<void> _set(String key, String? value) async {
    await _store.set(key, value);
    notifyListeners();
  }

  Future<void> setDisplayName(String value) => _set('name', value.trim().isEmpty ? null : value.trim());
  Future<void> setAvatar(String? path) => _set('avatar', path);
  Future<void> setAdminName(String value) => _set('adminName', value.trim().isEmpty ? null : value.trim());
  Future<void> setWithoutAccount(bool value) => _set('guest', value ? 'true' : null);
  Future<void> setFavoriteTv(String? id) => _set('favoriteTv', id);
  Future<void> setThemeMode(String value) => _set('theme', value == 'auto' ? null : value);
  Future<void> setOffline(bool value) => _set('offline', '$value');
  Future<void> setWifiSync(bool value) => _set('wifiSync', '$value');
  Future<void> setChatAlerts(bool value) => _set('chatAlerts', '$value');
  Future<void> setLockFiles(bool value) => _set('lockFiles', '$value');

  Future<void> setShareLocation(bool value) => _set('shareLocation', '$value');
  Future<void> setLocationAsked() => _set('locationAsked', 'true');
  Future<void> setLocationStopPending(bool value) => _set('locationStop', value ? 'true' : null);

  Future<void> signedIn({required String username, required String userId}) async {
    await _store.set('username', username);
    await _store.set('guest', null);
    await _set('userId', userId);
  }

  /// Cerrar sesión: se olvida la cuenta y lo que era solo suyo (mensajes); los ajustes y recordatorios se quedan.
  Future<void> signedOut() async {
    for (final key in const ['guest', 'userId', 'username', 'name', 'adminName', 'chat.messages', 'chat.outbox', 'shareLocation', 'locationAsked', 'locationStop']) {
      await _store.set(key, null);
    }
    notifyListeners();
  }
}

/// Cómo está la red. Se mira cada pocos segundos.
class HeraNetwork extends ChangeNotifier implements DataGate {
  HeraNetwork(this._system, this.settings, {this.every = const Duration(seconds: 5)}) {
    settings.addListener(_changed);
    _allowed = serverAllowed;
  }

  final SystemInfo _system;
  final HeraSettings settings;
  final Duration every;

  Timer? _timer;
  SystemStats? stats;
  bool _disposed = false;
  late bool _allowed;
  bool? _lastWifi;

  /// ¿Hay Wi-Fi? (Sin saberlo, se supone que sí.)
  bool get wifi => stats == null || stats!.wifiConnected;

  /// ¿Hay alguna red?
  bool get connected => stats == null || stats!.wifiConnected || stats!.onMobileData || stats!.mobileData == true;

  /// ¿Puede HERA hablar con el servidor ahora?
  bool get serverAllowed => !settings.offline || (settings.wifiSync && wifi);

  /// Lo que se le dice a la persona cuando no.
  bool get online => serverAllowed && connected;

  @override
  bool allows(DataUse use) => serverAllowed;

  void start() {
    unawaited(poll());
    _timer ??= Timer.periodic(every, (_) => unawaited(poll()));
  }

  Future<void> poll() async {
    final next = await _system.stats();
    if (_disposed) return;
    stats = next;
    _changed();
  }

  void _changed() {
    if (_disposed) return;
    final allowed = serverAllowed;
    final w = wifi;
    if (allowed == _allowed && w == _lastWifi) return;
    _allowed = allowed;
    _lastWifi = w;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    settings.removeListener(_changed);
    super.dispose();
  }
}
