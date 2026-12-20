import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/app_lock_store.dart';
import '../data/password_vault.dart';

enum UnlockResult { ok, wrong, waiting }

/// El **PIN de la app**: con uno puesto, Mobile se bloquea al abrirse y al volver tras [awayLimit] o más fuera. Cada [maxFailures] fallos
/// seguidos hay que esperar [wait]. Si no se puede leer el PIN guardado, **no se bloquea** (mejor abierta que dejar a alguien fuera de su
/// teléfono, sobre todo si Mobile es la pantalla de inicio).
class AppLockController extends ChangeNotifier {
  AppLockController(
    this._store, {
    DateTime Function()? now,
    this.rounds = 150000,
    this.awayLimit = const Duration(minutes: 5),
    this.maxFailures = 5,
    this.wait = const Duration(seconds: 30),
  }) : _now = now ?? DateTime.now;

  final AppLockStore _store;
  final DateTime Function() _now;
  final int rounds;
  final Duration awayLimit;
  final int maxFailures;
  final Duration wait;

  LockRecord? _record;
  bool _ready = false;
  bool _locked = false;
  bool _checking = false;
  DateTime? _awaySince;
  Future<void>? _starting;
  bool _disposed = false;

  /// Ya se sabe si hay PIN (hasta entonces no se enseña la app, para que no se vea ni un instante).
  bool get ready => _ready;
  bool get enabled => _record != null;
  bool get locked => _locked;

  /// Comprobando un PIN (la derivación tarda un poco).
  bool get checking => _checking;
  int get pinLength => _record?.length ?? 4;
  int get failures => _record?.failures ?? 0;

  /// Lo que falta para poder volver a intentarlo, o `null` si se puede ya.
  Duration? get waitLeft {
    final until = _record?.waitUntil;
    if (until == null) return null;
    final left = until.difference(_now());
    return left > Duration.zero ? left : null;
  }

  Future<void> start() => _starting ??= () async {
    try {
      _record = await _store.load();
    } catch (_) {
      _record = null; // no se pudo leer: abierta
    }
    _locked = _record != null;
    _ready = true;
    _tell();
  }();

  /// Un PIN válido: de 4 a 8 cifras.
  static bool validPin(String pin) => RegExp(r'^[0-9]{4,8}$').hasMatch(pin);

  /// Intenta abrir con [pin]. Los fallos se cuentan (y se recuerdan) aunque se cierre la app.
  Future<UnlockResult> unlock(String pin) async {
    final ok = await _check(pin);
    if (ok == null) return UnlockResult.waiting;
    if (ok) {
      _locked = false;
      _tell();
      return UnlockResult.ok;
    }
    return UnlockResult.wrong;
  }

  /// Comprueba el PIN sin abrir nada (Config lo pide para cambiarlo o quitarlo). Cuenta como intento.
  Future<bool> verify(String pin) async => await _check(pin) ?? false;

  /// `null` si hay que esperar; si no, si el PIN es el bueno.
  Future<bool?> _check(String pin) async {
    final record = _record;
    if (record == null) return true;
    if (waitLeft != null) return null;
    _checking = true;
    _tell();
    try {
      final hash = await pinHash(pin, base64Decode(record.salt), record.rounds);
      final ok = sameHash(hash, record.hash);
      if (ok) {
        if (record.failures != 0 || record.waitUntil != null) await _save(record.copyWith(failures: 0, clearWait: true));
        return true;
      }
      final failures = record.failures + 1;
      await _save(failures >= maxFailures ? record.copyWith(failures: 0, waitUntil: _now().add(wait)) : record.copyWith(failures: failures, clearWait: true));
      return false;
    } finally {
      _checking = false;
      _tell();
    }
  }

  /// Pone (o cambia) el PIN. `false` si no es de 4 a 8 cifras.
  Future<bool> setPin(String pin) async {
    if (!validPin(pin)) return false;
    final salt = VaultCrypto.randomBytes(16);
    final hash = await pinHash(pin, salt, rounds);
    await _save(LockRecord(salt: base64Encode(salt), hash: hash, rounds: rounds, length: pin.length));
    _locked = false;
    _tell();
    return true;
  }

  /// Quita el PIN (y abre).
  Future<void> removePin() async {
    await _save(null);
    _locked = false;
    _tell();
  }

  Future<void> _save(LockRecord? record) async {
    _record = record;
    try {
      await _store.save(record);
    } catch (_) {
      // se queda en memoria; la próxima vez se intenta otra vez
    }
  }

  /// «Bloquear ahora» (Config).
  void lockNow() {
    if (!enabled) return;
    _locked = true;
    _tell();
  }

  /// La app se fue a segundo plano.
  void wentAway() {
    _awaySince ??= _now();
  }

  /// La app volvió: si estuvo fuera [awayLimit] o más (y hay PIN), se bloquea.
  void cameBack() {
    final since = _awaySince;
    _awaySince = null;
    if (since == null || !enabled || _locked) return;
    if (_now().difference(since) >= awayLimit) {
      _locked = true;
      _tell();
    }
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
