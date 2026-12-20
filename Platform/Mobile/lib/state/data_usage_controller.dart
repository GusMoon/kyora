import 'package:flutter/foundation.dart';

import '../data/data_usage.dart';
import '../data/system_info.dart';

/// **Uso de datos**: sabe si el teléfono está con datos móviles y, entonces, qué funciones se quedan en pausa (según lo que se eligió en
/// Config › Uso de datos). Con Wi-Fi (o sin saber la red) nada se pausa. Quien gasta internet pregunta con [allows] antes de pedir nada.
class DataUsageController extends ChangeNotifier implements DataGate {
  DataUsageController(this._store);

  final DataUsageStore _store;

  bool _onMobile = false;
  bool _overridden = false;

  /// ¿El teléfono sale a internet por datos móviles ahora mismo?
  bool get onMobile => _onMobile;

  /// ¿Está encendido el ahorro de datos móviles?
  bool get saver => _store.saver;

  /// Se dejó pasar todo «por ahora» (hasta que el teléfono vuelva al Wi-Fi).
  bool get overridden => _overridden;

  /// ¿Hay algo en pausa ahora? (ahorro encendido, con datos móviles y sin haberlo dejado pasar).
  bool get restricted => saver && _onMobile && !_overridden;

  /// ¿Esta función sigue con datos móviles cuando hay ahorro?
  bool allowedOnMobile(DataUse use) => _store.allowed(use);

  @override
  bool allows(DataUse use) => !restricted || _store.allowed(use);

  /// Las funciones que ahora mismo están en pausa.
  List<DataUse> get paused => restricted ? [for (final u in DataUse.values) if (!_store.allowed(u)) u] : const [];

  /// El estado de red que lee el sistema (se llama cada vez que se vuelve a leer). Al volver al Wi-Fi se olvida lo de «por ahora».
  void network(SystemStats? stats) {
    final mobile = stats?.onMobileData ?? false;
    if (mobile == _onMobile) return;
    _onMobile = mobile;
    if (!mobile) _overridden = false;
    notifyListeners();
  }

  Future<void> setSaver(bool value) async {
    if (value == saver) return;
    await _store.setSaver(value);
    notifyListeners();
  }

  Future<void> setAllowed(DataUse use, bool value) async {
    if (value == _store.allowed(use)) return;
    await _store.setAllowed(use, value);
    notifyListeners();
  }

  /// Deja pasar todo hasta que el teléfono vuelva al Wi-Fi (o hasta que se vuelva a pausar a mano).
  void allowAllNow() {
    if (_overridden) return;
    _overridden = true;
    notifyListeners();
  }

  void resume() {
    if (!_overridden) return;
    _overridden = false;
    notifyListeners();
  }
}
