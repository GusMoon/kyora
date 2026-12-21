/// Los mensajes del teléfono (WhatsApp, SMS, Telegram…) y sus demás notificaciones. Solo viven en memoria: no se guardan, no se
/// suben a ningún sitio y el administrador no las ve.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../kyora/data/phoneNotifications.dart';

class PhoneMessages extends ChangeNotifier {
  PhoneMessages(this.source);

  final PhoneNotificationSource? source;
  final Map<String, PhoneNotification> _items = {};
  StreamSubscription<PhoneNotificationEvent>? _events;
  bool _disposed = false;

  /// ¿Activó la persona el acceso a notificaciones? (`null` = aún no se sabe).
  bool? access;

  bool get available => source != null;

  /// Los mensajes, lo más nuevo primero.
  List<PhoneNotification> get items => _sorted(message: true);

  /// Las demás notificaciones, lo más nuevo primero.
  List<PhoneNotification> get others => _sorted(message: false);

  List<PhoneNotification> _sorted({required bool message}) =>
      _items.values.where((n) => n.message == message).toList()..sort((a, b) => b.time.compareTo(a.time));

  Future<void> start() async {
    final from = source;
    if (from == null || _events != null) return;
    _events = from.events.listen(_on, onError: (Object _) {});
    await refresh();
  }

  /// Vuelve a mirar el permiso y lo que hay en la barra de avisos.
  Future<void> refresh() async {
    final from = source;
    if (from == null) return;
    final enabled = await from.enabled();
    final now = enabled ? await from.active() : const <PhoneNotification>[];
    if (_disposed) return;
    access = enabled;
    // sin el servicio conectado todavía la lista llega vacía: el aviso de «reset» la completará
    _items.clear();
    for (final n in now) {
      _put(n);
    }
    notifyListeners();
  }

  void _put(PhoneNotification n) {
    // las de HERA no: su chat y sus recordatorios ya se ven en su sitio
    if (n.own) {
      _items.remove(n.key);
    } else {
      _items[n.key] = n;
    }
  }

  void _on(PhoneNotificationEvent event) {
    switch (event) {
      case PhoneNotificationsReset(:final items):
        access = true;
        _items.clear();
        for (final n in items) {
          _put(n);
        }
      case PhoneNotificationPosted(:final item):
        access = true;
        _put(item);
      case PhoneNotificationRemoved(:final key):
        _items.remove(key);
    }
    notifyListeners();
  }

  /// Abre el mensaje en su app.
  Future<bool> open(String key) async => await source?.open(key) ?? false;

  Future<void> openAccessSettings() async => source?.openSettings();

  Future<void> openAppInfo() async => source?.openAppInfo();

  @override
  void dispose() {
    _disposed = true;
    unawaited(_events?.cancel());
    super.dispose();
  }
}
