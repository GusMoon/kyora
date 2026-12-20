/// El Control: el móvil maneja la PC (escribir en tiempo real, volumen, brillo, ventanas y apps) por la Wi-Fi.
///
/// Se conecta al abrir la sección ([attach]) y se suelta al salir ([detach]). Si se corta, vuelve a probar con esperas crecientes. La
/// dirección de la PC sale del latido de Supabase ([address]), así que si la PC cambia de IP se usa la nueva en el siguiente intento.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/control_favorites_store.dart';
import '../data/control_link.dart';
import '../models/bridge.dart';
import '../models/pc_context.dart';
import '../models/pc_levels.dart';

enum ControlStatus {
  /// La sección no está abierta.
  idle,
  connecting,
  online,

  /// La PC no anunció su dirección (Kyora de escritorio sin el Control, o sin red).
  noAddress,

  /// No contesta: el móvil no está en la misma Wi-Fi, o el firewall de Windows lo bloquea.
  unreachable,

  /// La PC no aceptó la clave.
  refused,
}

/// Cuántas columnas y filas tiene la cuadrícula con que se acomodan las ventanas.
const gridCols = 4, gridRows = 3;

/// Qué mueve el dial: la rueda del ratón de la PC, el volumen o el brillo.
enum DialMode { scroll, volume, brightness }

/// Ctrl, Alt y Shift «de una vez»: se encienden con su tecla y se apagan al usarse.
enum ControlMod { ctrl, alt, shift }

class PcWindow {
  const PcWindow({required this.hwnd, required this.app, required this.title, this.minimized = false, this.focused = false});

  final int hwnd;
  final String app;
  final String title;
  final bool minimized;
  final bool focused;

  String get label => title.trim().isEmpty ? app : title;

  static PcWindow? parse(Object? json) {
    if (json is! Map) return null;
    final hwnd = json['hwnd'];
    if (hwnd is! num) return null;
    return PcWindow(
      hwnd: hwnd.toInt(),
      app: '${json['app'] ?? ''}',
      title: '${json['title'] ?? ''}',
      minimized: json['minimized'] == true,
      focused: json['focused'] == true,
    );
  }
}

class PcDesktop {
  const PcDesktop({required this.index, required this.name, required this.active, required this.windows});

  final int index;
  final String name;
  final bool active;
  final List<PcWindow> windows;

  static PcDesktop? parse(Object? json) {
    if (json is! Map) return null;
    final index = json['index'];
    if (index is! num) return null;
    final windows = json['windows'];
    return PcDesktop(
      index: index.toInt(),
      name: '${json['name'] ?? index}',
      active: json['active'] == true,
      windows: [if (windows is List) for (final w in windows) ?PcWindow.parse(w)],
    );
  }
}

class PcApp {
  const PcApp({required this.id, required this.name});

  final String id;
  final String name;
}

class ControlController extends ChangeNotifier {
  ControlController(
    this._link, {
    required this.address,
    this.retryMax = const Duration(seconds: 10),
    ControlFavoritesStore? favoritesStore,
  }) : _favoritesStore = favoritesStore ?? MemoryControlFavoritesStore() {
    favorites = _favoritesStore.load();
  }

  final ControlLink _link;
  final ControlFavoritesStore _favoritesStore;

  /// Dónde está la PC ahora mismo (del latido de Supabase); null si no lo dijo.
  final LanAddress? Function() address;
  final Duration retryMax;

  ControlStatus status = ControlStatus.idle;
  List<PcDesktop> desktops = const [];
  List<PcApp> apps = const [];
  bool appsLoaded = false;
  int? volume;
  bool muted = false;
  int? brightness;
  final Set<ControlMod> mods = {};

  /// Lo que la PC ve en la ventana de delante (pestañas, resultados…); se actualiza solo mientras hay conexión.
  PcContext context = const PcContext();

  /// Los ids de las apps favoritas, en el orden en que se marcaron.
  List<String> favorites = const [];

  /// Los niveles del escritorio de Kyora (la PC los describe al conectar) y qué secciones de Kyora están encendidas.
  PcLevels levels = const PcLevels();
  Map<String, bool> sections = const {};

  /// El nivel que el móvil abrió en el escritorio de la PC (null: ninguno) y qué mueve el dial.
  int? openedLevel;
  DialMode dialMode = DialMode.scroll;

  /// El último aviso de la PC («Esta pantalla no deja cambiar el brillo»…); se borra solo.
  String? notice;

  int? _chosen;
  ControlChannel? _channel;
  StreamSubscription<Map<String, Object?>>? _listening;
  Timer? _retry;
  Timer? _noticeTimer;
  int _attempt = 0;
  int _users = 0;
  bool _disposed = false;

  bool get online => status == ControlStatus.online;

  // ---------- conexión ----------

  /// La sección se abrió: conectar (si no lo estaba ya).
  void attach() {
    _users++;
    if (_users == 1) unawaited(_connect());
  }

  /// La sección se cerró: soltar la conexión cuando ya nadie la usa.
  void detach() {
    if (_users == 0) return;
    _users--;
    if (_users > 0) return;
    _retry?.cancel();
    unawaited(_drop());
    _set(ControlStatus.idle);
  }

  /// Probar otra vez ahora (el botón «Reintentar»).
  void retry() {
    if (_users == 0 || status == ControlStatus.online || status == ControlStatus.connecting) return;
    _retry?.cancel();
    _attempt = 0;
    unawaited(_connect());
  }

  Future<void> _connect() async {
    if (_disposed || _users == 0) return;
    final where = address();
    if (where == null) {
      _set(ControlStatus.noAddress);
      _schedule();
      return;
    }
    _set(ControlStatus.connecting);
    try {
      final channel = await _link.connect(where);
      if (_disposed || _users == 0) {
        unawaited(channel.close());
        return;
      }
      _channel = channel;
      _attempt = 0;
      _listening = channel.messages.listen(_receive, onDone: _lost);
      _set(ControlStatus.online);
      channel.send({'t': 'windows'});
      channel.send({'t': 'context'});
      channel.send({'t': 'levels'});
      channel.send({'t': 'apps'});
    } on ControlException catch (e) {
      _set(e.failure == ControlFailure.refused ? ControlStatus.refused : ControlStatus.unreachable);
      _schedule();
    }
  }

  void _lost() {
    _channel = null;
    _listening = null;
    if (_disposed || _users == 0) return;
    _set(ControlStatus.connecting);
    _schedule(soon: true);
  }

  void _schedule({bool soon = false}) {
    if (_disposed || _users == 0) return;
    _retry?.cancel();
    final seconds = soon ? 1 : (1 << _attempt.clamp(0, 4));
    _attempt++;
    final wait = Duration(seconds: seconds) > retryMax ? retryMax : Duration(seconds: seconds);
    _retry = Timer(wait, () => unawaited(_connect()));
  }

  Future<void> _drop() async {
    final channel = _channel;
    _channel = null;
    await _listening?.cancel();
    _listening = null;
    await channel?.close();
  }

  void _set(ControlStatus next) {
    if (status == next || _disposed) return;
    status = next;
    notifyListeners();
  }

  // ---------- lo que llega de la PC ----------

  void _receive(Map<String, Object?> message) {
    switch (message['t']) {
      case 'state':
        volume = (message['volume'] as num?)?.round();
        muted = message['muted'] == true;
        brightness = (message['brightness'] as num?)?.round();
      case 'windows':
        final list = message['desktops'];
        desktops = [if (list is List) for (final d in list) ?PcDesktop.parse(d)];
      case 'context':
        context = PcContext.parse(message);
      case 'levels':
        levels = PcLevels.parse(message);
      case 'sections':
        final on = message['on'];
        sections = {if (on is Map) for (final e in on.entries) '${e.key}': e.value == true};
      case 'apps':
        final list = message['items'];
        apps = [
          if (list is List)
            for (final a in list)
              if (a is Map && a['id'] is String) PcApp(id: a['id'] as String, name: '${a['name'] ?? a['id']}'),
        ];
        appsLoaded = true;
      case 'error':
        _tell('${message['message'] ?? 'No se pudo'}');
        return;
      default:
        return;
    }
    if (!_disposed) notifyListeners();
  }

  void _tell(String text) {
    notice = text;
    _noticeTimer?.cancel();
    _noticeTimer = Timer(const Duration(seconds: 4), () {
      notice = null;
      if (!_disposed) notifyListeners();
    });
    if (!_disposed) notifyListeners();
  }

  void _send(Map<String, Object?> message) => _channel?.send(message);

  // ---------- escribir ----------

  void toggleMod(ControlMod mod) {
    if (!mods.remove(mod)) mods.add(mod);
    notifyListeners();
  }

  List<String> _takeMods() {
    final names = [for (final m in ControlMod.values) if (mods.contains(m)) m.name];
    if (mods.isNotEmpty) {
      mods.clear();
      notifyListeners();
    }
    return names;
  }

  /// Un carácter (o un texto). Con Ctrl o Alt encendidos, una letra o cifra se manda como combinación (Ctrl+C…).
  void type(String text) {
    if (text.isEmpty) return;
    final combo = mods.contains(ControlMod.ctrl) || mods.contains(ControlMod.alt);
    if (combo && text.length == 1 && RegExp(r'^[a-zA-Z0-9]$').hasMatch(text)) {
      _send({'t': 'key', 'k': text.toLowerCase(), 'mods': _takeMods()});
      return;
    }
    if (mods.isNotEmpty) _takeMods();
    _send({'t': 'text', 's': text});
  }

  /// El campo de texto del móvil cambió de `before` a `after`: la PC recibe solo la diferencia (las letras que sobran se borran y se
  /// escribe lo nuevo), así lo que se teclea se ve en la PC al instante.
  void mirror(String before, String after) {
    if (before == after) return;
    var common = 0;
    while (common < before.length && common < after.length && before.codeUnitAt(common) == after.codeUnitAt(common)) {
      common++;
    }
    final erase = before.length - common;
    for (var i = 0; i < erase; i++) {
      _send({'t': 'key', 'k': 'backspace', 'mods': <String>[]});
    }
    final added = after.substring(common);
    if (added.isNotEmpty) _send({'t': 'text', 's': added});
  }

  /// Una tecla especial: enter, backspace, tab, esc, delete, left, right, up, down, home, end.
  void key(String name) => _send({'t': 'key', 'k': name, 'mods': _takeMods()});

  // ---------- volumen y brillo ----------

  void changeVolume(int delta) {
    if (volume != null) {
      volume = (volume! + delta).clamp(0, 100);
      notifyListeners();
    }
    _send({'t': 'volume', 'delta': delta});
  }

  void toggleMute() {
    muted = !muted;
    notifyListeners();
    _send({'t': 'volume', 'mute': muted});
  }

  void changeBrightness(int delta) {
    if (brightness == null) {
      _tell('Esta pantalla no deja cambiar el brillo');
      return;
    }
    brightness = (brightness! + delta).clamp(0, 100);
    notifyListeners();
    _send({'t': 'brightness', 'delta': delta});
  }

  // ---------- ventanas ----------

  Iterable<PcWindow> get allWindows => desktops.expand((d) => d.windows);

  PcDesktop? desktopOf(int hwnd) => desktops.where((d) => d.windows.any((w) => w.hwnd == hwnd)).firstOrNull;

  /// La ventana sobre la que actúan las teclas de ventana: la elegida en la lista o, si no, la que tiene el foco en la PC.
  PcWindow? get target {
    final all = allWindows.toList();
    return all.where((w) => w.hwnd == _chosen).firstOrNull ?? all.where((w) => w.focused).firstOrNull;
  }

  bool isChosen(PcWindow w) => w.hwnd == _chosen;

  /// Tocar una ventana: se trae al frente y las teclas de ventana (MIN, MAX, CERRAR…) actúan sobre ella.
  void bringToFront(PcWindow w) {
    _chosen = w.hwnd;
    notifyListeners();
    _send({'t': 'window', 'hwnd': w.hwnd, 'do': 'focus'});
  }

  // ---------- la cuadrícula para acomodar una ventana (se ve en la PC a la vez) ----------

  void gridOpen(PcWindow w) {
    _chosen = w.hwnd;
    notifyListeners();
    _send({'t': 'grid', 'do': 'open', 'hwnd': w.hwnd, 'cols': gridCols, 'rows': gridRows});
  }

  /// El dedo pasa por las celdas (de `c0,r0` a `c1,r1`, en cualquier orden): la PC lo marca en su pantalla.
  void gridHover(int c0, int r0, int c1, int r1) => _send({'t': 'grid', 'do': 'hover', 'c0': c0, 'r0': r0, 'c1': c1, 'r1': r1});

  /// Soltar: la ventana va a esas celdas.
  void gridDrop(PcWindow w, int c0, int r0, int c1, int r1) => _send({
    't': 'grid',
    'do': 'drop',
    'hwnd': w.hwnd,
    'cols': gridCols,
    'rows': gridRows,
    'c0': c0,
    'r0': r0,
    'c1': c1,
    'r1': r1,
  });

  void gridCancel() => _send({'t': 'grid', 'do': 'cancel'});

  void refreshWindows() => _send({'t': 'windows'});

  void _window(String action, [Map<String, Object?> extra = const {}]) {
    final w = target;
    if (w == null) {
      _tell('Elige una ventana en VENTANAS');
      return;
    }
    _send({'t': 'window', 'hwnd': w.hwnd, 'do': action, ...extra});
  }

  void focusTarget() => _window('focus');

  void minimizeTarget() => _window('minimize');

  void closeTarget() => _window('close');

  void placeTarget(String where) => _window('place', {'where': where});

  /// Pasa la ventana al escritorio de al lado (`step` -1 / +1) o a uno nuevo (`step` null).
  void moveTarget(int? step) {
    final w = target;
    final from = w == null ? null : desktopOf(w.hwnd);
    if (w == null || from == null) {
      _window('move');
      return;
    }
    final to = step == null ? desktops.length : from.index + step;
    if (to < 0 || (step != null && to >= desktops.length)) {
      _tell(to < 0 ? 'Ya está en el primer escritorio' : 'Ya está en el último escritorio');
      return;
    }
    _window('move', {'desktop': to});
  }

  // ---------- el escritorio de Kyora en la PC: los cuatro niveles ----------

  /// Abre un nivel en la PC (el escritorio pasa al frente en ese nivel), con una de sus tarjetas elegida si se dice.
  void openLevel(int level, [String? card]) {
    openedLevel = level;
    notifyListeners();
    _send({'t': 'desk', 'do': 'open', 'level': level, 'card': ?card});
  }

  /// Manda el escritorio de la PC otra vez detrás de las ventanas.
  void closeLevel() {
    openedLevel = null;
    notifyListeners();
    _send({'t': 'desk', 'do': 'close'});
  }

  /// Un botón del detalle de un nivel (`action:wifi`, `open:music`…).
  void deskAct(String key) => _send({'t': 'desk', 'do': 'act', 'key': key});

  void loadSections() => _send({'t': 'sections'});

  /// Enciende o apaga una sección de Kyora en la PC (se ve al momento y la PC confirma con su estado).
  void setSection(String key, bool on) {
    sections = {...sections, key: on};
    notifyListeners();
    _send({'t': 'section', 'key': key, 'on': on});
  }

  // ---------- el dial ----------

  void cycleDial() {
    dialMode = DialMode.values[(dialMode.index + 1) % DialMode.values.length];
    if (dialMode == DialMode.brightness && brightness == null) dialMode = DialMode.scroll; // pantalla sin brillo: se salta
    notifyListeners();
  }

  /// Giro del dial: `steps` pasos (positivo, en el sentido de las agujas del reloj = hacia abajo / más). Mueve lo que diga [dialMode].
  void turnDial(double steps) {
    switch (dialMode) {
      case DialMode.scroll:
        wheel(-steps);
      case DialMode.volume:
        final delta = (steps * 2).round();
        if (delta != 0) changeVolume(delta);
      case DialMode.brightness:
        final delta = (steps * 3).round();
        if (delta != 0) changeBrightness(delta);
    }
  }

  // ---------- el contexto: lo que se ve en la PC ----------

  /// Elegir una pestaña, un resultado o un perfil de lo que la PC enseña.
  void pick(PcContextItem item) => _send({'t': 'ctx_pick', 'id': item.id});

  /// Una acción del programa de delante (Buscar, Nueva pestaña, Atrás…).
  void act(PcContextAction action) => _send({'t': 'ctx_action', 'id': action.id});

  /// Girar la rueda del ratón en la PC (positivo = hacia arriba).
  void wheel(double notches) {
    if (notches != 0) _send({'t': 'wheel', 'dy': notches});
  }

  // ---------- apps ----------

  bool isFavorite(PcApp app) => favorites.contains(app.id);

  /// Las favoritas que la PC tiene, en el orden en que se marcaron.
  List<PcApp> get favoriteApps => [for (final id in favorites) ...apps.where((a) => a.id == id)];

  /// Las apps con las favoritas primero (en el orden en que se marcaron) y luego las demás.
  List<PcApp> get appsFavoritesFirst {
    final favs = [for (final id in favorites) ...apps.where((a) => a.id == id)];
    return [...favs, ...apps.where((a) => !favorites.contains(a.id))];
  }

  void toggleFavorite(PcApp app) {
    favorites = isFavorite(app) ? [for (final id in favorites) if (id != app.id) id] : [...favorites, app.id];
    notifyListeners();
    unawaited(_favoritesStore.save(favorites));
  }

  void loadApps() => _send({'t': 'apps'});

  void launch(PcApp app) {
    _send({'t': 'launch', 'id': app.id});
    _tell('Abriendo ${app.name}');
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _noticeTimer?.cancel();
    unawaited(_drop());
    super.dispose();
  }
}
