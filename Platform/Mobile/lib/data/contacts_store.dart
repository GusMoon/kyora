import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'contacts_source.dart';

/// Lo que Contactos recuerda en el teléfono: el prefijo del país para WhatsApp y qué contacto es qué cuenta de Kyora.
class ContactsPrefs {
  const ContactsPrefs({this.countryCode = defaultCountryCode, this.links = const {}});

  final String countryCode;

  /// Contacto (su id) → cuenta de Kyora (su id). Una cadena vacía quiere decir «no es usuario de Kyora» (aunque el nombre se parezca).
  final Map<String, String> links;

  ContactsPrefs copyWith({String? countryCode, Map<String, String>? links}) =>
      ContactsPrefs(countryCode: countryCode ?? this.countryCode, links: links ?? this.links);
}

abstract class ContactsStore {
  Future<ContactsPrefs> load();
  Future<void> save(ContactsPrefs prefs);
}

/// En memoria (para las pruebas, o si no hay dónde guardar).
class MemoryContactsStore implements ContactsStore {
  MemoryContactsStore([this.prefs = const ContactsPrefs()]);

  ContactsPrefs prefs;

  @override
  Future<ContactsPrefs> load() async => prefs;

  @override
  Future<void> save(ContactsPrefs prefs) async => this.prefs = prefs;
}

class PrefsContactsStore implements ContactsStore {
  PrefsContactsStore(this._prefs);

  final SharedPreferences _prefs;

  static Future<PrefsContactsStore> open() async => PrefsContactsStore(await SharedPreferences.getInstance());

  static const _code = 'contacts.countryCode', _links = 'contacts.links';

  @override
  Future<ContactsPrefs> load() async {
    final links = <String, String>{};
    try {
      final raw = _prefs.getString(_links);
      if (raw != null && raw.isNotEmpty) {
        for (final MapEntry(:key, :value) in (jsonDecode(raw) as Map).entries) {
          if (value is String) links['$key'] = value;
        }
      }
    } catch (_) {
      // si no se entiende, se empieza sin enlaces
    }
    return ContactsPrefs(countryCode: cleanCountryCode(_prefs.getString(_code) ?? defaultCountryCode), links: links);
  }

  @override
  Future<void> save(ContactsPrefs prefs) async {
    await _prefs.setString(_code, prefs.countryCode);
    await _prefs.setString(_links, jsonEncode(prefs.links));
  }
}

/// Un almacén que se abre la primera vez que se usa.
class LazyContactsStore implements ContactsStore {
  LazyContactsStore(this._open);

  final Future<ContactsStore> Function() _open;
  late final Future<ContactsStore> _store = _open();

  @override
  Future<ContactsPrefs> load() async => (await _store).load();

  @override
  Future<void> save(ContactsPrefs prefs) async => (await _store).save(prefs);
}
