import 'dart:async';

import 'package:kyora_mobile/KYORA/data/control_link.dart';
import 'package:kyora_mobile/KYORA/models/bridge.dart';

/// Una PC falsa para el Control: guarda lo que manda el móvil y deja contestar como la PC.
class FakeControlLink implements ControlLink {
  /// Lo que pasa al conectar: null = entra; si no, falla así.
  ControlFailure? failure;
  final List<LanAddress> attempts = [];
  FakeControlChannel? channel;

  @override
  Future<ControlChannel> connect(LanAddress address) async {
    attempts.add(address);
    if (failure != null) throw ControlException(failure!);
    return channel = FakeControlChannel();
  }

  /// Lo que el móvil mandó por el último canal.
  List<Map<String, Object?>> get sent => channel?.sent ?? const [];
}

class FakeControlChannel implements ControlChannel {
  final _incoming = StreamController<Map<String, Object?>>();
  final List<Map<String, Object?>> sent = [];
  bool closed = false;

  @override
  Stream<Map<String, Object?>> get messages => _incoming.stream;

  @override
  void send(Map<String, Object?> message) => sent.add(message);

  /// La PC manda algo.
  void receive(Map<String, Object?> message) => _incoming.add(message);

  /// Se corta la conexión desde la PC.
  Future<void> drop() => _incoming.close();

  @override
  Future<void> close() async {
    closed = true;
    if (!_incoming.isClosed) await _incoming.close();
  }
}

const lan = LanAddress(host: '192.168.1.5', port: 47821, key: '0123456789abcdef0123456789abcdef');

/// Dos escritorios: en el 1 un Bloc de notas al frente y un Explorador minimizado; en el 2 un navegador.
Map<String, Object?> windowsMessage({bool focused = true}) => {
  't': 'windows',
  'desktops': [
    {
      'index': 0,
      'name': '1',
      'active': true,
      'windows': [
        {'hwnd': 11, 'app': 'Bloc de notas', 'title': 'notas.txt - Bloc de notas', 'minimized': false, 'focused': focused},
        {'hwnd': 12, 'app': 'Explorador', 'title': 'Descargas', 'minimized': true, 'focused': false},
      ],
    },
    {
      'index': 1,
      'name': '2',
      'active': false,
      'windows': [
        {'hwnd': 21, 'app': 'Chrome', 'title': 'Kyora - Google Chrome', 'minimized': false, 'focused': false},
      ],
    },
  ],
};

/// Lo que la PC ve cuando el navegador está delante: dos pestañas y dos resultados, con sus acciones.
Map<String, Object?> browserContext({bool editable = false, List<Map<String, Object?>>? items}) => {
  't': 'context',
  'app': 'Msedge',
  'exe': 'msedge.exe',
  'kind': 'browser',
  'title': 'Kyora - Edge',
  'editable': editable,
  'scroll': true,
  'items': items ??
      [
        {'id': 't0', 'label': 'Kyora', 'sub': 'ahora', 'group': 'Pestañas'},
        {'id': 't1', 'label': 'Correo', 'sub': '', 'group': 'Pestañas'},
        {'id': 'l0', 'label': 'Primer resultado', 'sub': '', 'group': 'Página'},
        {'id': 'l1', 'label': 'Segundo resultado', 'sub': '', 'group': 'Página'},
      ],
  'actions': [
    {'id': 'search', 'label': 'Buscar', 'type': true},
    {'id': 'new_tab', 'label': 'Nueva pestaña', 'type': true},
    {'id': 'back', 'label': 'Atrás', 'type': false},
  ],
  'common': [
    {'id': 'c_copy', 'label': 'Copiar', 'type': false},
    {'id': 'c_paste', 'label': 'Pegar', 'type': false},
  ],
};

/// Los cuatro niveles del escritorio como los manda la PC (de `desk_levels_data.py`).
Map<String, Object?> levelsMessage() => {
  't': 'levels',
  'items': [
    {
      'index': 0,
      'code': 'CPU-04',
      'title': 'Funciones básicas',
      'subtitle': 'Música, notas y accesos del equipo',
      'word': 'Básico',
      'cards': [
        {'key': 'music', 'title': 'Música', 'glyph': 'music', 'section': 'music'},
        {'key': 'notes', 'title': 'Notas', 'glyph': 'rows', 'section': 'notes'},
        {'key': 'quick', 'title': 'Accesos del equipo', 'glyph': 'chip', 'section': ''},
      ],
    },
    {
      'index': 1,
      'code': 'DOC-03',
      'title': 'Chat',
      'subtitle': 'Claude por proyecto y tu móvil',
      'word': 'Chat',
      'cards': [
        {'key': 'claude', 'title': 'Claude', 'glyph': 'terminal', 'section': 'chat'},
        {'key': 'phone', 'title': 'Móvil', 'glyph': 'bubble', 'section': 'chat'},
      ],
    },
    {
      'index': 2,
      'code': 'MED-02',
      'title': 'Almacenamiento',
      'subtitle': 'Los archivos del Server y las carpetas de la PC',
      'word': 'Archivos',
      'cards': [
        {'key': 'images', 'title': 'Imágenes', 'glyph': 'picture', 'section': 'server'},
        {'key': 'audio', 'title': 'Audio', 'glyph': 'music', 'section': 'server'},
        {'key': 'video', 'title': 'Videos', 'glyph': 'play', 'section': 'server'},
        {'key': 'docs', 'title': 'Documentos', 'glyph': 'copy', 'section': 'server'},
        {'key': 'folders', 'title': 'Carpetas', 'glyph': 'folder', 'section': 'files'},
      ],
    },
    {
      'index': 3,
      'code': 'GPU-01',
      'title': 'Configuración',
      'subtitle': 'La información del equipo y las secciones de Kyora',
      'word': 'Ajustes',
      'cards': [
        {'key': 'sections', 'title': 'Secciones', 'glyph': 'gear', 'section': ''},
        {'key': 'clock', 'title': 'Hora y clima', 'glyph': 'clock', 'section': ''},
        {'key': 'system', 'title': 'Equipo', 'glyph': 'gauge', 'section': ''},
        {'key': 'settings', 'title': 'Ajustes', 'glyph': 'keyboard', 'section': ''},
      ],
    },
  ],
  'quick': [
    {'key': 'wifi', 'label': 'Wi-Fi'},
    {'key': 'bluetooth', 'label': 'Bluetooth'},
    {'key': 'search', 'label': 'Buscar'},
    {'key': 'wallpaper', 'label': 'Fondos'},
    {'key': 'power', 'label': 'Energía'},
  ],
  'settings': [
    {'key': 'config', 'label': 'Atajos y ajustes'},
    {'key': 'wallpaper', 'label': 'Fondos de pantalla'},
    {'key': 'wifi', 'label': 'Wi-Fi'},
    {'key': 'bluetooth', 'label': 'Bluetooth'},
    {'key': 'power', 'label': 'Apagar o reiniciar'},
  ],
  'sections': [
    {'key': 'music', 'name': 'Música', 'note': 'Tus listas de YouTube'},
    {'key': 'notes', 'name': 'Notas', 'note': 'Tus notas en archivos .md'},
    {'key': 'chat', 'name': 'Chat y Claude', 'note': 'Claude por proyecto'},
    {'key': 'server', 'name': 'Servidor', 'note': 'Tus archivos entre la PC y el móvil'},
    {'key': 'files', 'name': 'Archivos', 'note': 'Las carpetas de la PC'},
  ],
};

/// El contexto de un programa con solo atajos (VS Code): botones propios y los comunes, sin lista.
Map<String, Object?> codeContext() => {
  't': 'context',
  'app': 'Code',
  'exe': 'code.exe',
  'kind': 'code',
  'title': 'main.py - kyora - Visual Studio Code',
  'editable': false,
  'scroll': true,
  'items': <Object?>[],
  'actions': [
    {'id': 'new', 'label': 'Nuevo archivo', 'type': false},
    {'id': 'open_folder', 'label': 'Abrir carpeta', 'type': false},
    {'id': 'quick_open', 'label': 'Ir a archivo', 'type': true},
  ],
  'common': [
    {'id': 'c_copy', 'label': 'Copiar', 'type': false},
    {'id': 'c_paste', 'label': 'Pegar', 'type': false},
  ],
};
