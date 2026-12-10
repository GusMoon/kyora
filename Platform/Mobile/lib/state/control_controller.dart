/// El Control: el móvil maneja la PC (escribir en tiempo real, volumen, brillo, ventanas y apps) por la Wi-Fi.
///
/// Se conecta al abrir la sección ([attach]) y se suelta al salir ([detach]). Si se corta, vuelve a probar con esperas crecientes. La
/// dirección de la PC sale del latido de Supabase ([address]), así que si la PC cambia de IP se usa la nueva en el siguiente intento.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/control_link.dart';
import '../models/bridge.dart';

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
  ControlController(this._link, {required this.address, this.retryMax = const Duration(seconds: 10)});

  final ControlLink _link;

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

  void choose(PcWindow w) {
    _chosen = _chosen == w.hwnd ? null : w.hwnd;
    notifyListeners();
  }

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

  // ---------- apps ----------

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
