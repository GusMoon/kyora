import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/admin_backend.dart';
import '../data/chat_backend.dart';
import '../models/presence.dart';

/// Las posiciones en vivo de quienes comparten: llegan al instante (Realtime) y, por si se corta, se releen cada pocos segundos.
class LocationsController extends ChangeNotifier {
  LocationsController(this._backend, {this.every = const Duration(seconds: 15)});

  final AdminBackend _backend;
  final Duration every;

  Map<String, PersonLocation> byUser = const {};
  bool loading = true;
  String? error;

  Timer? _timer;
  StreamSubscription<void>? _changes;
  bool _disposed = false;

  void start() {
    unawaited(refresh());
    _changes ??= _backend.locationChanges().listen((_) => unawaited(refresh()), onError: (_) {});
    _timer ??= Timer.periodic(every, (_) => unawaited(refresh()));
  }

  Future<void> refresh() async {
    try {
      final list = await _backend.listLocations();
      byUser = {for (final l in list) l.userId: l};
      error = null;
    } on ChatException catch (e) {
      error = e.message;
    }
    loading = false;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_changes?.cancel());
    super.dispose();
  }
}
