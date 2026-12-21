import 'profile.dart';

/// Una cuenta en el panel del administrador: quién es, su rol, si ya verificó su código y si está en línea (`list_presence`).
class PresenceEntry {
  const PresenceEntry({
    required this.id,
    required this.username,
    required this.role,
    required this.verified,
    required this.online,
    this.lastSeen,
    this.codePending = false,
    this.me = false,
  });

  final String id;
  final String username;
  final Role role;
  final bool verified;

  /// Visto en los últimos 90 segundos.
  final bool online;
  final DateTime? lastSeen;

  /// Tiene un código de 6 dígitos vigente que aún no canjeó.
  final bool codePending;

  /// Es la cuenta de quien mira el panel.
  final bool me;

  factory PresenceEntry.fromJson(Map<String, dynamic> json) {
    final seen = json['last_seen'] as String?;
    return PresenceEntry(
      id: json['id'] as String,
      username: (json['username'] as String?) ?? '',
      role: roleFromName(json['role'] as String?),
      verified: (json['verified'] as bool?) ?? false,
      online: (json['online'] as bool?) ?? false,
      lastSeen: seen == null ? null : DateTime.parse(seen).toUtc(),
      codePending: (json['code_pending'] as bool?) ?? false,
      me: (json['me'] as bool?) ?? false,
    );
  }
}

/// Lo que devuelve crear una cuenta (o pedir otro código): el código de 6 dígitos se enseña **una sola vez**.
class IssuedCode {
  const IssuedCode({required this.username, required this.code, this.userId, this.email});

  final String username;
  final String code;

  /// Al crear una cuenta: su id y el correo con el que entra.
  final String? userId;
  final String? email;
}

/// El correo de una cuenta y su contraseña (`admin_credentials`, hera.sql); `null` si nunca se guardó.
class Credential {
  const Credential({required this.email, this.password});

  final String email;
  final String? password;
}

/// La última posición de quien acepta compartirla en HERA (tabla `locations`, hera.sql).
class PersonLocation {
  const PersonLocation({required this.userId, this.sharing = false, this.lat, this.lng, this.accuracy, this.battery, this.recordedAt, this.updatedAt});

  final String userId;
  final bool sharing;
  final double? lat;
  final double? lng;

  /// Margen de error en metros.
  final double? accuracy;
  final int? battery;

  /// Cuándo midió el teléfono esa posición, y cuándo se supo de él por última vez.
  final DateTime? recordedAt;
  final DateTime? updatedAt;

  bool get hasPosition => sharing && lat != null && lng != null;

  factory PersonLocation.fromJson(Map<String, dynamic> json) {
    DateTime? time(String key) => json[key] == null ? null : DateTime.parse(json[key] as String).toUtc();
    return PersonLocation(
      userId: json['user_id'] as String,
      sharing: (json['sharing'] as bool?) ?? false,
      lat: (json['lat'] as num?)?.toDouble(),
      lng: (json['lng'] as num?)?.toDouble(),
      accuracy: (json['accuracy'] as num?)?.toDouble(),
      battery: (json['battery'] as num?)?.toInt(),
      recordedAt: time('recorded_at'),
      updatedAt: time('updated_at'),
    );
  }
}

String _ago(Duration gap) {
  if (gap.inSeconds < 60) return 'hace ${gap.inSeconds < 0 ? 0 : gap.inSeconds} s';
  if (gap.inMinutes < 60) return 'hace ${gap.inMinutes} min';
  if (gap.inHours < 24) return 'hace ${gap.inHours} h';
  return 'hace ${gap.inDays} d';
}

/// Cómo se dice dónde está alguien: «hace 20 s · ±12 m · batería 80 %», «sin señal hace 8 min…» o que no comparte.
String locationText(PersonLocation? location, DateTime now) {
  if (location == null || !location.sharing) return 'no comparte su ubicación';
  if (!location.hasPosition) return 'esperando la primera posición';
  final at = location.updatedAt ?? now;
  final quiet = now.toUtc().difference(at);
  // el teléfono avisa cada minuto: tres sin saber nada es que se apagó o se quedó sin red
  final head = quiet.inMinutes >= 3 ? 'sin señal ${_ago(quiet)}' : _ago(now.toUtc().difference(location.recordedAt ?? at));
  return [
    head,
    if (location.accuracy != null) '±${location.accuracy!.round()} m',
    if (location.battery != null) 'batería ${location.battery} %',
  ].join(' · ');
}

/// «en línea», «hace 5 min», «hace 3 h», «hace 2 d» o «nunca».
String lastSeenText(PresenceEntry entry, DateTime now) {
  if (entry.online) return 'en línea';
  final seen = entry.lastSeen;
  if (seen == null) return 'nunca entró';
  final gap = now.toUtc().difference(seen);
  if (gap.inMinutes < 1) return 'hace un momento';
  if (gap.inMinutes < 60) return 'hace ${gap.inMinutes} min';
  if (gap.inHours < 24) return 'hace ${gap.inHours} h';
  return 'hace ${gap.inDays} d';
}
