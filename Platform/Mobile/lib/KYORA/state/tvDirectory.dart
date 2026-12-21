/// Las televisiones de la casa: las que ya se conocían (se recuerdan en el teléfono) y las que aparecen al buscar en la Wi-Fi.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/tv/tvDevice.dart';
import '../data/tv/tvDiscovery.dart';
import '../data/tv/tvStore.dart';

class TvDirectory extends ChangeNotifier {
  TvDirectory({required this.discovery, TvStore? store, this.searchTime = const Duration(seconds: 5)}) : _store = store ?? MemoryTvStore() {
    final saved = _store.load();
    _devices = _merged(saved);
    if (_devices.length != saved.length) unawaited(_store.save(_devices));
  }

  /// La misma tele apuntada dos veces (una LG contesta a la búsqueda por varios de sus servicios, cada uno con su identificador; y
  /// «vincular por IP» crea otro): misma marca y misma dirección es la misma, y se queda con lo que sepa cualquiera de las dos.
  static List<TvDevice> _merged(List<TvDevice> list) {
    final out = <TvDevice>[];
    for (final device in list) {
      final i = out.indexWhere((o) => o.brand == device.brand && o.host == device.host);
      if (i < 0) {
        out.add(device);
      } else {
        out[i] = _joined(out[i], device);
      }
    }
    return out;
  }

  static TvDevice _joined(TvDevice a, TvDevice b) {
    // manda la que ya está emparejada: su identificador es el que tiene la clave
    final (base, other) = a.clientKey == null && b.clientKey != null ? (b, a) : (a, b);
    // el nombre que dice la tele: el de cualquiera de las dos, mejor si no es el genérico
    final announced = [for (final d in [base, other]) ?d.original];
    return base.copyWith(
      originalName: announced.where((n) => !_generic(n)).firstOrNull ?? announced.firstOrNull,
      name: !base.renamed && (other.renamed || _generic(base.name)) ? other.name : base.name,
      mac: base.mac ?? other.mac,
      clientKey: base.clientKey ?? other.clientKey,
      favorites: base.favorites.isEmpty ? other.favorites : base.favorites,
      renamed: base.renamed || other.renamed,
    );
  }

  static bool _generic(String name) => name == 'LG webOS TV' || name == 'Google TV';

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

  TvDevice _meet(TvDevice seen) {
    var known = byId(seen.id);
    final sameId = known != null;
    if (known == null) {
      for (final d in _devices) {
        if (d.brand == seen.brand && d.host == seen.host) {
          known = d;
          break;
        }
      }
    }
    if (known == null) {
      known = seen.copyWith(originalName: seen.original);
      _devices = [..._devices, known];
      unawaited(_store.save(_devices));
    } else {
      // ni un nombre genérico ni el de otro de sus servicios pisan al que ya tenía; el que puso la persona, nada
      final keep = known.renamed || _generic(seen.name) || (!sameId && !_generic(known.name));
      final name = keep ? known.name : seen.name;
      // lo que dice la tele que se llama, aunque se le haya puesto otro nombre
      var original = known.originalName;
      if (!_generic(seen.name) && (sameId || original == null || _generic(original))) original = seen.name;
      original ??= known.renamed ? seen.name : name;
      if (known.host != seen.host || name != known.name || original != known.originalName) {
        known = known.copyWith(host: seen.host, name: name, originalName: original);
        update(known);
      }
    }
    _found.add(known.id);
    if (!_disposed) notifyListeners();
    return known;
  }

  /// Añade una tele puesta a mano (por su dirección). Devuelve cómo quedó apuntada (puede que ya estuviera).
  TvDevice add(TvDevice device) => _meet(device);

  /// Guarda los cambios de una tele (su clave, su MAC, sus favoritas).
  void update(TvDevice device) {
    // quien guarda puede tener una copia de antes: el nombre original no se pierde
    _devices = [for (final d in _devices) d.id == device.id ? device.copyWith(originalName: device.originalName ?? d.originalName) : d];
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
