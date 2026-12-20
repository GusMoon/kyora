import 'dart:math' as math;

import '../data/installed_apps.dart';

/// Lo que se entendió de un comando «abre …»: la app, lo que se oyó y lo seguro que es (0 → 1).
class AppMatch {
  const AppMatch(this.app, this.heard, this.score);

  final InstalledApp app;
  final String heard;
  final double score;
}

/// Lo mínimo que tiene que parecerse lo oído al nombre de una app para abrirla.
const minAppScore = 0.7;

const _accents = {'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'é': 'e', 'è': 'e', 'ë': 'e', 'ê': 'e', 'í': 'i', 'ì': 'i', 'ï': 'i', 'î': 'i', 'ó': 'o', 'ò': 'o', 'ö': 'o', 'ô': 'o', 'ú': 'u', 'ù': 'u', 'ü': 'u', 'û': 'u', 'ñ': 'n', 'ç': 'c'};

/// Un texto para comparar: en minúsculas, sin acentos ni signos, con un solo espacio entre palabras.
String normalizeSpeech(String text) {
  final lower = text.toLowerCase();
  final buf = StringBuffer();
  for (final ch in lower.split('')) {
    final plain = _accents[ch] ?? ch;
    buf.write(RegExp(r'[a-z0-9]').hasMatch(plain) ? plain : ' ');
  }
  return buf.toString().trim().replaceAll(RegExp(r'\s+'), ' ');
}

/// Cómo se llama a Mobile y cómo se pide abrir algo (ya normalizado), de lo más largo a lo más corto.
const _wakeWords = ['oye kyra', 'oye kira', 'oye quira', 'hey kira', 'kyra', 'kira', 'quira', 'kaira'];
const _verbs = [
  'quiero abrir', 'puedes abrir', 'me abres', 'entra a', 'entra en', 'ir a', 've a', 'abreme', 'abrime', 'abrir', 'abre', 'abra',
  'iniciar', 'inicia', 'lanzar', 'lanza', 'ejecutar', 'ejecuta', 'ponme', 'pon', 'muestrame', 'muestra', 'open',
];
const _fillers = ['la aplicacion de', 'la aplicacion', 'la app de', 'la app', 'aplicacion de', 'aplicacion', 'app de', 'app', 'el', 'la', 'los', 'las', 'mi', 'a'];

/// Lo que se quiere abrir en una frase como «oye Kira, ábreme la aplicación de Spotify, por favor» → `spotify`. Sin verbo, la frase entera
/// (se puede decir solo el nombre).
String commandTarget(String text) {
  var t = normalizeSpeech(text).replaceAll('por favor', ' ').trim();
  String strip(String s, List<String> words) {
    for (final w in words) {
      if (s == w) return '';
      if (s.startsWith('$w ')) return s.substring(w.length + 1).trim();
    }
    return s;
  }

  t = strip(t, _wakeWords);
  t = strip(t, _verbs);
  // los artículos y «la aplicación de», tantos como haya delante
  for (var before = ''; before != t;) {
    before = t;
    t = strip(t, _fillers);
  }
  return t.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Lo que se parece lo oído [target] (ya sin verbos) al nombre [label] de una app: 1 igual; casi 1 si uno empieza por el otro o lo
/// contiene; si no, lo parecidas que son las letras (también palabra a palabra: «maps» con «Google Maps»), sin contar los espacios
/// («whats app» con «WhatsApp»).
double appScore(String target, String label) {
  final t = target.replaceAll(' ', '');
  final l = normalizeSpeech(label);
  final lc = l.replaceAll(' ', '');
  if (t.isEmpty || lc.isEmpty) return 0;
  if (t == lc) return 1;
  final shorter = math.min(t.length, lc.length);
  if (shorter >= 3 && (lc.startsWith(t) || t.startsWith(lc))) return 0.92;
  if (shorter >= 3 && (lc.contains(t) || t.contains(lc))) return 0.85;
  var best = _similarity(t, lc);
  for (final word in l.split(' ')) {
    if (word.length >= 3) best = math.max(best, _similarity(t, word) * 0.95);
  }
  return best;
}

/// La app que se pide en un comando de voz, mirando todas las [alternatives] del reconocedor (la más probable primero), o `null` si nada
/// se parece lo bastante.
AppMatch? matchAppCommand(List<String> alternatives, List<InstalledApp> apps) {
  AppMatch? best;
  for (var k = 0; k < alternatives.length; k++) {
    final target = commandTarget(alternatives[k]);
    if (target.isEmpty) continue;
    // las alternativas menos probables pesan un poco menos
    final weight = 1 - 0.03 * k;
    for (final app in apps) {
      final score = appScore(target, app.label) * weight;
      if (score >= minAppScore && (best == null || score > best.score)) best = AppMatch(app, target, score);
    }
  }
  return best;
}

double _similarity(String a, String b) {
  final longest = math.max(a.length, b.length);
  if (longest == 0) return 1;
  return 1 - _levenshtein(a, b) / longest;
}

int _levenshtein(String a, String b) {
  var prev = List<int>.generate(b.length + 1, (j) => j);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      cur[j] = math.min(math.min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost);
    }
    prev = cur;
  }
  return prev[b.length];
}
