import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/contact_links.dart';
import '../data/contacts_source.dart';
import '../data/contacts_store.dart';
import '../models/presence.dart';
import '../util/format.dart';

/// En qué punto está la agenda: sin mirar, sin permiso, leyendo, lista o con un fallo.
enum ContactsStatus { idle, denied, loading, ready, failed }

/// Un contacto tal como se enseña: la persona de la agenda y, si la tiene, su cuenta de Kyora («CON APP»).
class ContactEntry {
  const ContactEntry(this.contact, {this.user, this.auto = false});

  final Contact contact;
  final PresenceEntry? user;

  /// El enlace con la cuenta lo sugirió el nombre (no se eligió a mano).
  final bool auto;

  bool get withApp => user != null;
  bool get online => user?.online ?? false;
}

/// Los contactos del teléfono: pide el permiso la primera vez, los lee, los busca por nombre o número, dice quién tiene Kyora (y si está en
/// línea) y abre el chat de WhatsApp o el marcador. Los que tienen Kyora van primero.
class ContactsController extends ChangeNotifier {
  ContactsController(
    this._source, {
    ContactsStore? store,
    Future<List<PresenceEntry>> Function()? presence,
    this.every = const Duration(seconds: 30),
  }) : _store = store ?? MemoryContactsStore(),
       _presence = presence; // ignore: prefer_initializing_formals

  final ContactsSource _source;
  final ContactsStore _store;
  final Future<List<PresenceEntry>> Function()? _presence;
  final Duration every;

  ContactsStatus _status = ContactsStatus.idle;
  List<Contact> _all = const [];
  String _query = '';
  String? _error;
  bool _disposed = false;
  ContactsPrefs _prefs = const ContactsPrefs();
  Future<void>? _loadingPrefs;
  List<PresenceEntry> _users = const [];
  Map<String, String> _auto = const {};
  Timer? _timer;

  ContactsStatus get status => _status;
  String? get error => _error;
  String get query => _query;
  String get countryCode => _prefs.countryCode;

  /// ¿Se sabe quién tiene Kyora? (sin la parte de administración no se puede preguntar).
  bool get knowsUsers => _presence != null;

  /// Las cuentas de Kyora (sin la tuya), para enlazar un contacto a mano.
  List<PresenceEntry> get users => _users;

  /// Cuántos contactos hay en total (sin filtrar).
  int get total => _all.length;

  int get withAppCount => _entries(_all).where((e) => e.withApp).length;

  /// Los contactos que casan con lo buscado (por nombre o por los números): primero los que tienen Kyora, luego de la A a la Z.
  List<ContactEntry> get entries {
    final q = _query.trim().toLowerCase();
    final digits = q.replaceAll(RegExp(r'[^0-9]'), '');
    final shown = q.isEmpty
        ? _all
        : [
            for (final c in _all)
              if (c.name.toLowerCase().contains(q) || (digits.isNotEmpty && c.phones.any((p) => p.replaceAll(RegExp(r'[^0-9]'), '').contains(digits)))) c,
          ];
    final list = _entries(shown);
    return [...list.where((e) => e.withApp), ...list.where((e) => !e.withApp)];
  }

  List<ContactEntry> _entries(List<Contact> contacts) {
    final byId = {for (final u in _users) u.id: u};
    return [
      for (final c in contacts)
        switch (_prefs.links[c.id]) {
          final String id when id.isEmpty => ContactEntry(c),
          final String id => ContactEntry(c, user: byId[id]),
          null => ContactEntry(c, user: byId[_auto[c.id]], auto: _auto.containsKey(c.id)),
        },
    ];
  }

  void _set(ContactsStatus status, {String? error}) {
    if (_disposed) return;
    _status = status;
    _error = error;
    notifyListeners();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _ensurePrefs() => _loadingPrefs ??= () async {
    try {
      _prefs = await _store.load();
    } catch (_) {
      // sin lo guardado se sigue con el prefijo de siempre
    }
  }();

  /// Al abrir la pestaña: si ya hay permiso, lee los contactos; si no, queda a la espera de que se pida. También pregunta quién tiene Kyora.
  Future<void> start() async {
    if (_status == ContactsStatus.loading) return;
    await _ensurePrefs();
    unawaited(refreshUsers());
    bool granted;
    try {
      granted = await _source.hasPermission();
    } catch (_) {
      granted = false;
    }
    if (granted) {
      await refresh();
    } else {
      _set(ContactsStatus.denied);
    }
  }

  /// Mientras la pestaña está a la vista, cada [every] vuelve a mirar quién está en línea.
  void watch() {
    _timer ??= Timer.periodic(every, (_) => unawaited(refreshUsers()));
  }

  void unwatch() {
    _timer?.cancel();
    _timer = null;
  }

  /// Pide el permiso (el aviso del sistema) y, si se da, lee los contactos.
  Future<void> grant() async {
    final granted = await _source.requestPermission();
    if (granted) {
      await refresh();
    } else {
      _set(ContactsStatus.denied);
    }
  }

  /// Vuelve a leer la agenda.
  Future<void> refresh() async {
    _set(ContactsStatus.loading);
    try {
      final read = [...await _source.list()]..sort((a, b) => compareAppNames(a.name, b.name));
      _all = read;
      _auto = autoLinks(_all, _users);
      _set(ContactsStatus.ready);
    } on PlatformException catch (e) {
      _set(ContactsStatus.failed, error: e.message ?? 'No se pudieron leer los contactos.');
    } catch (_) {
      _set(ContactsStatus.failed, error: 'No se pudieron leer los contactos.');
    }
  }

  /// Pregunta al servidor quién tiene Kyora y quién está en línea (sin conexión se queda con lo último que supo).
  Future<void> refreshUsers() async {
    final presence = _presence;
    if (presence == null) return;
    try {
      _users = [for (final u in await presence()) if (!u.me) u];
      _auto = autoLinks(_all, _users);
      _tell();
    } catch (_) {
      // sin conexión o sin permiso: se queda lo de antes
    }
  }

  void search(String text) {
    if (text == _query) return;
    _query = text;
    _tell();
  }

  /// Ese contacto es esa cuenta de Kyora.
  Future<void> link(Contact contact, PresenceEntry user) => _saveLinks({..._prefs.links, contact.id: user.id});

  /// Ese contacto no es usuario de Kyora (aunque el nombre se parezca).
  Future<void> markNotUser(Contact contact) => _saveLinks({..._prefs.links, contact.id: ''});

  /// Olvida lo elegido a mano: vuelve a valer la sugerencia por el nombre.
  Future<void> forget(Contact contact) => _saveLinks({..._prefs.links}..remove(contact.id));

  Future<void> _saveLinks(Map<String, String> links) async {
    await _ensurePrefs();
    _prefs = _prefs.copyWith(links: links);
    _tell();
    await _store.save(_prefs);
  }

  /// El prefijo del país que se pone a los números nacionales al abrir WhatsApp.
  Future<void> setCountryCode(String code) async {
    await _ensurePrefs();
    _prefs = _prefs.copyWith(countryCode: cleanCountryCode(code));
    _tell();
    await _store.save(_prefs);
  }

  /// Abre el marcador con ese número.
  Future<bool> call(String number) => _source.call(number);

  /// Abre el chat de WhatsApp con ese número (o el primero del contacto), ya con el prefijo del país.
  Future<bool> whatsapp(Contact contact, [String? phone]) async {
    final number = phone ?? (contact.phones.isEmpty ? null : contact.phones.first);
    if (number == null) return false;
    final digits = whatsappNumber(number, countryCode: countryCode);
    if (digits.isEmpty) return false;
    return _source.whatsapp(digits);
  }

  @override
  void dispose() {
    _disposed = true;
    unwatch();
    super.dispose();
  }
}
