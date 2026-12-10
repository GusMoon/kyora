import 'package:flutter/foundation.dart';

import '../data/app_icons_store.dart';
import '../ui/holo/holo_pack.dart';
import '../util/app_command.dart';

/// El icono que se le ha puesto a cada app (del paquete de iconos de Mobile). Una app sin icono elegido enseña el suyo de siempre, teñido de
/// holograma, salvo que se encienda «usar el paquete en todas»: entonces enseña el que sugiere su nombre.
class AppIconsController extends ChangeNotifier {
  AppIconsController(this._store) : _data = _store.load();

  final AppIconsStore _store;
  AppIconsData _data;

  /// Los iconos elegidos a mano (paquete de Android → icono).
  Map<String, PackGlyph> get chosen => {
    for (final e in _data.chosen.entries) e.key: ?PackGlyph.byId(e.value),
  };

  bool get suggestAll => _data.suggestAll;

  /// ¿Se eligió un icono para esta app?
  bool isCustom(String package) => PackGlyph.byId(_data.chosen[package]) != null;

  /// El icono del paquete que se enseña para esta app, o `null` si va el suyo de siempre.
  PackGlyph? glyphFor(String package, String label) => PackGlyph.byId(_data.chosen[package]) ?? (_data.suggestAll ? suggest(package, label) : null);

  Future<void> _commit(AppIconsData next) async {
    _data = next;
    notifyListeners();
    await _store.save(next);
  }

  /// Le pone ese icono a la app.
  Future<void> set(String package, PackGlyph glyph) => _commit(AppIconsData(chosen: {..._data.chosen, package: glyph.id}, suggestAll: _data.suggestAll));

  /// Le devuelve su icono de siempre.
  Future<void> clear(String package) => _commit(AppIconsData(chosen: {..._data.chosen}..remove(package), suggestAll: _data.suggestAll));

  /// Quita todos los iconos elegidos.
  Future<void> clearAll() => _commit(AppIconsData(suggestAll: _data.suggestAll));

  Future<void> setSuggestAll(bool on) => _commit(AppIconsData(chosen: _data.chosen, suggestAll: on));

  /// El icono que mejor le va a una app según su paquete y su nombre (el genérico si no se reconoce). Las palabras de menos de cinco letras
  /// tienen que ser una palabra entera («edge» no vale para «knowledge»); las largas valen dentro de otra («mensaje» vale para «mensajes»).
  static PackGlyph suggest(String package, String label) {
    final text = ' ${normalizeSpeech('$package $label')} ';
    for (final glyph in PackGlyph.values) {
      for (final word in glyph.keywords) {
        final key = normalizeSpeech(word);
        if (key.isEmpty) continue;
        if (key.length < 5 ? text.contains(' $key ') : text.contains(key)) return glyph;
      }
    }
    return PackGlyph.generic;
  }
}
