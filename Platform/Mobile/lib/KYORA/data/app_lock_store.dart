import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'password_vault.dart';

/// El PIN de la app, tal como se guarda: **nunca el PIN**, solo su huella (PBKDF2 con sal) y cuántos fallos lleva.
class LockRecord {
  const LockRecord({required this.salt, required this.hash, required this.rounds, required this.length, this.failures = 0, this.waitUntil});

  /// La sal y la huella, en base64.
  final String salt;
  final String hash;
  final int rounds;

  /// Cuántas cifras tiene (para comprobar en cuanto se teclea la última).
  final int length;

  /// Los fallos seguidos y hasta cuándo hay que esperar (se recuerdan aunque se cierre la app).
  final int failures;
  final DateTime? waitUntil;

  LockRecord copyWith({int? failures, DateTime? waitUntil, bool clearWait = false}) => LockRecord(
    salt: salt,
    hash: hash,
    rounds: rounds,
    length: length,
    failures: failures ?? this.failures,
    waitUntil: clearWait ? null : (waitUntil ?? this.waitUntil),
  );

  Map<String, Object?> toJson() => {
    'salt': salt,
    'hash': hash,
    'rounds': rounds,
    'length': length,
    'failures': failures,
    if (waitUntil != null) 'waitUntil': waitUntil!.millisecondsSinceEpoch,
  };

  factory LockRecord.fromJson(Map<String, Object?> json) {
    final wait = json['waitUntil'];
    return LockRecord(
      salt: json['salt']! as String,
      hash: json['hash']! as String,
      rounds: (json['rounds']! as num).toInt(),
      length: (json['length']! as num).toInt(),
      failures: (json['failures'] as num?)?.toInt() ?? 0,
      waitUntil: wait is num ? DateTime.fromMillisecondsSinceEpoch(wait.toInt()) : null,
    );
  }
}

/// La huella de un PIN: PBKDF2-SHA256 con [salt] y [rounds] vueltas (la misma derivación que la bóveda de contraseñas).
Future<String> pinHash(String pin, List<int> salt, int rounds) async {
  final key = await VaultCrypto.deriveKey(pin, salt, rounds: rounds);
  return base64Encode(await key.extractBytes());
}

/// Compara dos huellas sin cortar al primer carácter distinto.
bool sameHash(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

abstract class AppLockStore {
  /// El PIN guardado (`null` = sin PIN). Lanza si no se puede leer.
  Future<LockRecord?> load();
  Future<void> save(LockRecord? record);
}

class MemoryAppLockStore implements AppLockStore {
  MemoryAppLockStore([this.record]);

  LockRecord? record;

  /// Si leer falla (para probar que entonces no se bloquea).
  bool failing = false;

  @override
  Future<LockRecord?> load() async {
    if (failing) throw StateError('no se pudo leer');
    return record;
  }

  @override
  Future<void> save(LockRecord? record) async => this.record = record;
}

class PrefsAppLockStore implements AppLockStore {
  PrefsAppLockStore(this._prefs);

  final SharedPreferences _prefs;

  static Future<PrefsAppLockStore> open() async => PrefsAppLockStore(await SharedPreferences.getInstance());

  static const _key = 'applock.pin';

  @override
  Future<LockRecord?> load() async {
    final raw = _prefs.getString(_key);
    if (raw == null || raw.isEmpty) return null;
    return LockRecord.fromJson((jsonDecode(raw) as Map).cast<String, Object?>());
  }

  @override
  Future<void> save(LockRecord? record) async {
    if (record == null) {
      await _prefs.remove(_key);
    } else {
      await _prefs.setString(_key, jsonEncode(record.toJson()));
    }
  }
}

/// Un almacén que se abre la primera vez que se usa.
class LazyAppLockStore implements AppLockStore {
  LazyAppLockStore(this._open);

  final Future<AppLockStore> Function() _open;
  late final Future<AppLockStore> _store = _open();

  @override
  Future<LockRecord?> load() async => (await _store).load();

  @override
  Future<void> save(LockRecord? record) async => (await _store).save(record);
}
