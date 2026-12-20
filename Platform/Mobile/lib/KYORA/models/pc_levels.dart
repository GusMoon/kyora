/// Los cuatro niveles del escritorio de Kyora en la PC (Básico, Chat, Archivos, Ajustes) y lo que hay en cada uno: la PC los describe
/// (mensaje `levels`, sale de `desk_levels_data.py`) y el móvil los pinta como botones. Así los dos siempre dicen lo mismo.
library;

class PcCard {
  const PcCard({required this.key, required this.title, this.glyph = '', this.section = ''});

  final String key;
  final String title;

  /// El nombre del icono en la PC (`music`, `folder`…); el móvil lo traduce a su propio icono.
  final String glyph;

  /// La sección de Kyora que lo enciende o apaga ('' ninguna).
  final String section;
}

class PcLevel {
  const PcLevel({required this.index, required this.code, required this.title, required this.word, this.subtitle = '', this.cards = const []});

  /// 0 es el de abajo.
  final int index;
  final String code;
  final String title;

  /// Una palabra para el botón («Básico», «Chat», «Archivos», «Ajustes»).
  final String word;
  final String subtitle;
  final List<PcCard> cards;
}

class PcPair {
  const PcPair(this.key, this.label, [this.note = '']);

  final String key;
  final String label;
  final String note;
}

class PcLevels {
  const PcLevels({this.items = const [], this.quick = const [], this.settings = const [], this.sections = const []});

  final List<PcLevel> items;

  /// Los accesos del equipo (Wi-Fi, Bluetooth, Buscar, Fondos, Energía) y los botones de Ajustes.
  final List<PcPair> quick;
  final List<PcPair> settings;

  /// Las secciones de Kyora que se encienden y apagan (clave, nombre, para qué sirve).
  final List<PcPair> sections;

  bool get isEmpty => items.isEmpty;

  PcLevel? level(int index) => items.where((l) => l.index == index).firstOrNull;

  static PcLevels parse(Map<String, Object?> json) {
    List<Map<Object?, Object?>> maps(Object? v) => [if (v is List) for (final e in v) if (e is Map) e];
    List<PcPair> pairs(Object? v, String label, [String note = '']) => [
      for (final e in maps(v))
        if (e['key'] is String) PcPair(e['key']! as String, '${e[label] ?? e['key']}', note.isEmpty ? '' : '${e[note] ?? ''}'),
    ];
    return PcLevels(
      items: [
        for (final l in maps(json['items']))
          if (l['index'] is num)
            PcLevel(
              index: (l['index']! as num).toInt(),
              code: '${l['code'] ?? ''}',
              title: '${l['title'] ?? ''}',
              word: '${l['word'] ?? l['title'] ?? ''}',
              subtitle: '${l['subtitle'] ?? ''}',
              cards: [
                for (final c in maps(l['cards']))
                  if (c['key'] is String) PcCard(key: c['key']! as String, title: '${c['title'] ?? c['key']}', glyph: '${c['glyph'] ?? ''}', section: '${c['section'] ?? ''}'),
              ],
            ),
      ]..sort((a, b) => a.index.compareTo(b.index)),
      quick: pairs(json['quick'], 'label'),
      settings: pairs(json['settings'], 'label'),
      sections: pairs(json['sections'], 'name', 'note'),
    );
  }
}
