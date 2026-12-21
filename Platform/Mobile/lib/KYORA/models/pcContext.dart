/// Lo que la PC ve en la ventana de delante (el mensaje `context`): el programa, qué cosas se pueden elegir (pestañas, resultados,
/// perfiles…) y qué acciones tiene. El móvil solo lo pinta: la PC es la que sabe leer cada programa.
library;

class PcContextItem {
  const PcContextItem({required this.id, required this.label, this.sub = '', this.group = ''});

  final String id;
  final String label;

  /// Una nota pequeña bajo el nombre («ahora» en la pestaña activa).
  final String sub;

  /// El título de su sección («Pestañas», «Página»…); los de un mismo grupo van juntos.
  final String group;
}

class PcContextAction {
  const PcContextAction({required this.id, required this.label, this.type = false});

  final String id;
  final String label;

  /// Después de pulsarlo se escribe (buscar, renombrar…): el móvil abre su teclado.
  final bool type;
}

class PcContext {
  const PcContext({
    this.app = '',
    this.kind = 'generic',
    this.title = '',
    this.editable = false,
    this.scroll = true,
    this.items = const [],
    this.actions = const [],
    this.common = const [],
  });

  final String app;

  /// Qué perfil lo leyó: `browser`, `browser_profiles`… o `generic` (la PC no entiende ese programa y solo hay desplazamiento).
  final String kind;
  final String title;

  /// El teclado de la PC está en una caja de texto: el móvil puede abrir su teclado.
  final bool editable;
  final bool scroll;
  final List<PcContextItem> items;
  final List<PcContextAction> actions;

  /// Los botones de cualquier programa (copiar, pegar, deshacer, guardar…).
  final List<PcContextAction> common;

  bool get isGeneric => kind == 'generic';

  /// Cómo se llama en el móvil: el programa o, sin él, «PC».
  String get name => app.trim().isEmpty ? 'PC' : app;

  /// Los elementos de un grupo, en su orden.
  List<PcContextItem> group(String name) => [for (final i in items) if (i.group == name) i];

  /// Los títulos de los grupos en el orden en que aparecen.
  List<String> get groups => {for (final i in items) i.group}.toList();

  static PcContext parse(Map<String, Object?> json) {
    final items = json['items'];
    List<PcContextAction> buttons(Object? v) => [
      if (v is List)
        for (final a in v)
          if (a is Map && a['id'] is String) PcContextAction(id: a['id'] as String, label: '${a['label'] ?? a['id']}', type: a['type'] == true),
    ];
    return PcContext(
      app: '${json['app'] ?? ''}',
      kind: '${json['kind'] ?? 'generic'}',
      title: '${json['title'] ?? ''}',
      editable: json['editable'] == true,
      scroll: json['scroll'] != false,
      items: [
        if (items is List)
          for (final i in items)
            if (i is Map && i['id'] is String)
              PcContextItem(id: i['id'] as String, label: '${i['label'] ?? ''}', sub: '${i['sub'] ?? ''}', group: '${i['group'] ?? ''}'),
      ],
      actions: buttons(json['actions']),
      common: buttons(json['common']),
    );
  }
}
