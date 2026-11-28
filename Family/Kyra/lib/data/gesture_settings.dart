import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Los ajustes de los gestos (Configuración > Gestos): por ahora, si **tocar dos veces el fondo de Inicio apaga la pantalla** (apagado de
/// serie). Se guarda en el teléfono.
class GestureSettings extends ChangeNotifier {
  GestureSettings._(this._prefs, {bool doubleTapOff = false}) : _doubleTapOff = _prefs?.getBool(_key) ?? doubleTapOff;

  /// Los ajustes guardados en el teléfono.
  static Future<GestureSettings> open() async => GestureSettings._(await SharedPreferences.getInstance());

  /// En memoria (las pruebas).
  factory GestureSettings.memory({bool doubleTapOff = false}) => GestureSettings._(null, doubleTapOff: doubleTapOff);

  static const _key = 'gesture.double_tap_off';

  final SharedPreferences? _prefs;
  bool _doubleTapOff;

  /// Tocar dos veces el fondo de Inicio apaga la pantalla.
  bool get doubleTapOff => _doubleTapOff;

  Future<void> setDoubleTapOff(bool value) async {
    if (value == _doubleTapOff) return;
    _doubleTapOff = value;
    notifyListeners();
    await _prefs?.setBool(_key, value);
  }
}
