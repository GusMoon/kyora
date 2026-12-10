import 'package:flutter/foundation.dart';

import '../data/app_divisions_store.dart';

/// Las divisiones de la cuadrícula de apps: se crean con un nombre (dos toques en una zona vacía), se les arrastran apps y se renombran o
/// borran. Una app está como mucho en una división; las que no están en ninguna salen en «Todas».
class AppDivisionsController extends ChangeNotifier {
  AppDivisionsController(this._store, {String Function()? newId})
    : _divisions = _store.load(),
      _newId = newId ?? (() => DateTime.now().microsecondsSinceEpoch.toRadixString(36));

  final AppDivisionsStore _store;
  final String Function() _newId;
  List<AppDivision> _divisions;

  /// Las divisiones, en el orden en que se crearon.
  List<AppDivision> get divisions => List.unmodifiable(_divisions);

  /// La división de una app, o `null` si no está en ninguna.
  AppDivision? divisionOf(String package) {
    for (final d in _divisions) {
      if (d.packages.contains(package)) return d;
    }
    return null;
  }

  Future<void> _commit(List<AppDivision> next) async {
    _divisions = next;
    notifyListeners();
    await _store.save(next);
  }

  /// Crea una división nueva (al final). Un nombre vacío no crea nada.
  Future<AppDivision?> create(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return null;
    final division = AppDivision(id: _newId(), name: clean);
    await _commit([..._divisions, division]);
    return division;
  }

  /// Cambia el nombre. Un nombre vacío no cambia nada.
  Future<void> rename(String id, String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    await _commit([for (final d in _divisions) d.id == id ? d.copyWith(name: clean) : d]);
  }

  /// Borra la división: sus apps vuelven a «Todas».
  Future<void> remove(String id) => _commit([for (final d in _divisions) if (d.id != id) d]);

  /// Mete la app en la división [id] (al final), o la saca de todas con `null`.
  Future<void> move(String package, String? id) => _commit([
    for (final d in _divisions)
      d.id == id
          ? d.copyWith(packages: [for (final p in d.packages) if (p != package) p, package])
          : d.copyWith(packages: [for (final p in d.packages) if (p != package) p]),
  ]);
}
