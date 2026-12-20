/// Las televisiones de la casa: las que ya se conocían (se recuerdan en el teléfono) y las que aparecen al buscar en la Wi-Fi.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/tv/tv_device.dart';
import '../data/tv/tv_discovery.dart';
import '../data/tv/tv_store.dart';

class TvDirectory extends ChangeNotifier {
  TvDirectory({required this.discovery, TvStore? store, this.searchTime = const Duration(seconds: 5)}) : _store = store ?? MemoryTvStore() {
    _devices = _store.load();
  }

  final TvDiscovery discovery;
  final TvStore _store;
  final Duration searchTime;

  List<TvDevice> _devices = [];
  final _found = <String>{};
  StreamSubscription<TvDevice>? _search;
  bool _searching = false;
  bool _disposed = false;

  /// Todas las teles conocidas, por nombre.
  List<TvDevice> get devices => List.unmodifiable(_devices);

  bool get searching => _searching;

  /// ¿Contestó en la última búsqueda? (Una tele recordada que no contesta está apagada o en otra red.)
  bool isFound(String id) => _found.contains(id);

  TvDevice? byId(String id) {
    for (final d in _devices) {
      if (d.id == id) return d;
    }
    return null;
  }

  /// Busca en la Wi-Fi. Mientras tanto va sumando las teles que contestan.
  Future<void> search() async {
    if (_searching) return;
    _searching = true;
    _found.clear();
    notifyListeners();
    final done = Completer<void>();
    _search = discovery
        .search(timeout: searchTime)
        .listen(
          _meet,
          onDone: () {
            if (!done.isCompleted) done.complete();
          },
          onError: (Object _) {
            if (!done.isCompleted) done.complete();
          },
        );
    await done.future;
    _search = null;
    _searching = false;
    if (!_disposed) notifyListeners();
  }

  void _meet(TvDevice seen) {
    _found.add(seen.id);
    final known = byId(seen.id);
    if (known == null) {
      _devices = [..._devices, seen];
      unawaited(_store.save(_devices));
    } else {
      // un nombre genérico no pisa al que ya tenía
      final generic = seen.name == 'LG webOS TV' || seen.name == 'Google TV';
      final name = generic ? known.name : seen.name;
      if (known.host != seen.host || name != known.name) update(known.copyWith(host: seen.host, name: name));
    }
    if (!_disposed) notifyListeners();
  }

  /// Añade una tele puesta a mano (por su dirección).
  void add(TvDevice device) => _meet(device);

  /// Guarda los cambios de una tele (su clave, su MAC, sus favoritas).
  void update(TvDevice device) {
    _devices = [for (final d in _devices) d.id == device.id ? device : d];
    unawaited(_store.save(_devices));
    if (!_disposed) notifyListeners();
  }

  /// Olvida una tele (si vuelve a aparecer, se pregunta otra vez).
  void forget(String id) {
    _devices = [for (final d in _devices) if (d.id != id) d];
    _found.remove(id);
    unawaited(_store.save(_devices));
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_search?.cancel());
    super.dispose();
  }
}
