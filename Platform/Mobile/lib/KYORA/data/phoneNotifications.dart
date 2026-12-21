import 'dart:async';

import 'package:flutter/services.dart';

/// Una notificación del teléfono (la de cualquier app), tal como la pasa Android.
class PhoneNotification {
  const PhoneNotification({required this.key, required this.package, this.app, this.title, this.text, required this.time, this.openable = false, this.message = false, this.own = false});

  /// La clave de Android (única mientras la notificación exista; una app que actualiza la suya mantiene la clave).
  final String key;
  final String package;

  /// El nombre de la app, si Android lo dio.
  final String? app;
  final String? title;
  final String? text;
  final DateTime time;

  /// ¿Abre algo al tocarla?
  final bool openable;

  /// ¿Es un mensaje de alguien (chat o SMS)? Los de la propia app no cuentan.
  final bool message;

  /// ¿Es de esta misma app?
  final bool own;

  factory PhoneNotification.fromMap(Map<Object?, Object?> map) => PhoneNotification(
    key: map['key'] as String? ?? '',
    package: map['package'] as String? ?? '',
    app: _text(map['app']),
    title: _text(map['title']),
    text: _text(map['text']),
    time: DateTime.fromMillisecondsSinceEpoch((map['time'] as num?)?.toInt() ?? 0),
    openable: map['openable'] == true,
    message: map['message'] == true,
    own: map['own'] == true,
  );

  static String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
}

/// Lo que pasa con las notificaciones del teléfono: todas de golpe (al conectarse), una nueva (o actualizada) o una que se quitó.
sealed class PhoneNotificationEvent {
  const PhoneNotificationEvent();
}

class PhoneNotificationsReset extends PhoneNotificationEvent {
  const PhoneNotificationsReset(this.items);
  final List<PhoneNotification> items;
}

class PhoneNotificationPosted extends PhoneNotificationEvent {
  const PhoneNotificationPosted(this.item);
  final PhoneNotification item;
}

class PhoneNotificationRemoved extends PhoneNotificationEvent {
  const PhoneNotificationRemoved(this.key);
  final String key;
}

/// De dónde salen las notificaciones del teléfono. Android solo las da si el usuario activa a Mobile en «Acceso a notificaciones».
abstract class PhoneNotificationSource {
  /// Lo que va pasando (nuevas, quitadas…).
  Stream<PhoneNotificationEvent> get events;

  /// ¿Tiene Mobile el acceso a las notificaciones?
  Future<bool> enabled();

  /// Abre el ajuste de Android para darle el acceso.
  Future<bool> openSettings();

  /// Abre la ficha de esta app en los ajustes de Android (para «Permitir ajustes restringidos»).
  Future<bool> openAppInfo();

  /// Las que hay ahora en el teléfono.
  Future<List<PhoneNotification>> active();

  /// Quita una (también de la barra de Android).
  Future<bool> dismiss(String key);

  /// Quita todas las que se pueden quitar.
  Future<bool> dismissAll();

  /// Abre lo que abre tocarla en Android.
  Future<bool> open(String key);
}

/// El real: `kyoraNotificationListener.kt` (canales `kyora/notifications` y `kyora/notifications/stream`).
class AndroidPhoneNotifications implements PhoneNotificationSource {
  static const _channel = MethodChannel('kyora/notifications');
  static const _stream = EventChannel('kyora/notifications/stream');

  @override
  late final Stream<PhoneNotificationEvent> events = _stream.receiveBroadcastStream().map(_event).where((e) => e != null).cast<PhoneNotificationEvent>();

  static PhoneNotificationEvent? _event(Object? raw) {
    if (raw is! Map) return null;
    return switch (raw['type']) {
      'reset' => PhoneNotificationsReset([for (final m in (raw['items'] as List? ?? const [])) if (m is Map) PhoneNotification.fromMap(m)]),
      'posted' when raw['item'] is Map => PhoneNotificationPosted(PhoneNotification.fromMap(raw['item'] as Map)),
      'removed' => PhoneNotificationRemoved(raw['key'] as String? ?? ''),
      _ => null,
    };
  }

  Future<bool> _bool(String method, [Map<String, Object?>? args]) async {
    try {
      return (await _channel.invokeMethod<bool>(method, args)) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> enabled() => _bool('enabled');

  @override
  Future<bool> openSettings() => _bool('openSettings');

  @override
  Future<bool> openAppInfo() => _bool('openAppInfo');

  @override
  Future<List<PhoneNotification>> active() async {
    try {
      final raw = await _channel.invokeListMethod<Object?>('active') ?? const [];
      return [for (final m in raw) if (m is Map) PhoneNotification.fromMap(m)];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<bool> dismiss(String key) => _bool('dismiss', {'key': key});

  @override
  Future<bool> dismissAll() => _bool('dismissAll');

  @override
  Future<bool> open(String key) => _bool('open', {'key': key});
}

/// Un teléfono de mentira, para las pruebas.
class FakePhoneNotifications implements PhoneNotificationSource {
  final StreamController<PhoneNotificationEvent> _events = StreamController.broadcast();
  final List<PhoneNotification> current = [];
  final List<String> calls = [];
  bool access = true;

  void post(PhoneNotification n) {
    current
      ..removeWhere((e) => e.key == n.key)
      ..add(n);
    _events.add(PhoneNotificationPosted(n));
  }

  void remove(String key) {
    current.removeWhere((e) => e.key == key);
    _events.add(PhoneNotificationRemoved(key));
  }

  @override
  Stream<PhoneNotificationEvent> get events => _events.stream;

  @override
  Future<bool> enabled() async => access;

  @override
  Future<bool> openSettings() async {
    calls.add('settings');
    return true;
  }

  @override
  Future<bool> openAppInfo() async {
    calls.add('appInfo');
    return true;
  }

  @override
  Future<List<PhoneNotification>> active() async => List.of(current);

  @override
  Future<bool> dismiss(String key) async {
    calls.add('dismiss:$key');
    remove(key);
    return true;
  }

  @override
  Future<bool> dismissAll() async {
    calls.add('dismissAll');
    for (final n in List.of(current)) {
      remove(n.key);
    }
    return true;
  }

  @override
  Future<bool> open(String key) async {
    calls.add('open:$key');
    return true;
  }
}
