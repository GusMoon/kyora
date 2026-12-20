import '../models/presence.dart';
import 'contacts_source.dart';

const _accents = {'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'é': 'e', 'è': 'e', 'ë': 'e', 'ê': 'e', 'í': 'i', 'ì': 'i', 'ï': 'i', 'î': 'i', 'ó': 'o', 'ò': 'o', 'ö': 'o', 'ô': 'o', 'ú': 'u', 'ù': 'u', 'ü': 'u', 'û': 'u', 'ñ': 'n'};

/// Un nombre para comparar: en minúsculas, sin acentos y solo letras y cifras separadas por un espacio («Mamá  López» → «mama lopez»).
String normalizeName(String raw) {
  final lower = raw.toLowerCase();
  final out = StringBuffer();
  for (final ch in lower.split('')) {
    final plain = _accents[ch] ?? ch;
    out.write(RegExp(r'[a-z0-9]').hasMatch(plain) ? plain : ' ');
  }
  return out.toString().trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join(' ');
}

/// ¿Ese nombre de la agenda parece esa cuenta de Kyora? Casa si el usuario (sin acentos ni símbolos) es el nombre entero, una de sus
/// palabras (de 3 letras o más) o el nombre todo junto («Ana Ruiz» con «anaruiz»).
bool nameMatches(String contactName, String username) {
  final user = normalizeName(username).replaceAll(' ', '');
  if (user.length < 3) return false;
  final name = normalizeName(contactName);
  if (name.isEmpty) return false;
  if (name.replaceAll(' ', '') == user) return true;
  return name.split(' ').any((w) => w.length >= 3 && w == user);
}

/// Las sugerencias automáticas: contacto (id) → cuenta (id), solo cuando no hay duda (esa cuenta casa con **un único** contacto y ese
/// contacto con **una única** cuenta). Si hay dos «Ana», no se adivina: se enlaza a mano.
Map<String, String> autoLinks(List<Contact> contacts, List<PresenceEntry> users) {
  final byUser = <String, List<String>>{};
  final byContact = <String, List<String>>{};
  for (final u in users) {
    for (final c in contacts) {
      if (!nameMatches(c.name, u.username)) continue;
      (byUser[u.id] ??= []).add(c.id);
      (byContact[c.id] ??= []).add(u.id);
    }
  }
  return {
    for (final MapEntry(key: contactId, value: ids) in byContact.entries)
      if (ids.length == 1 && byUser[ids.first]!.length == 1) contactId: ids.first,
  };
}
