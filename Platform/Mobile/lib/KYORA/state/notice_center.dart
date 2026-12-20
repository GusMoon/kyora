import 'dart:async';

import 'package:flutter/widgets.dart';

import '../data/phone_notifications.dart';

/// De dónde viene un aviso: el teléfono (otra app) o la propia Mobile (lo que antes salía abajo: «Subido», «No se pudo…»).
enum NoticeKind { phone, info, success, error }

/// Un aviso de la campana de arriba.
class Notice {
  const Notice({
    required this.id,
    required this.kind,
    required this.title,
    required this.time,
    this.text,
    this.package,
    this.app,
    this.openable = false,
    this.actionLabel,
    this.action,
  });

  /// Las del teléfono, su clave de Android; las de la app, `app-N`.
  final String id;
  final NoticeKind kind;
  final String title;
  final String? text;
  final DateTime time;

  /// La app del teléfono que la puso (su paquete y su nombre).
  final String? package;
  final String? app;

  /// ¿Abre algo al tocarla? (las del teléfono).
  final bool openable;

  /// Un botón (los avisos de la app: «Abrir», «Activar»…).
  final String? actionLabel;
  final VoidCallback? action;

  bool get fromPhone => kind == NoticeKind.phone;

  factory Notice.fromPhone(PhoneNotification n) => Notice(
    id: n.key,
    kind: NoticeKind.phone,
    title: n.title ?? n.app ?? n.package,
    text: n.text,
    time: n.time,
    package: n.package,
    app: n.app,
    openable: n.openable,
  );
}

/// **Todos los avisos** dentro de Mobile: las notificaciones del teléfono (con el acceso a notificaciones activado) y los avisos de la
/// propia app. Cada uno que llega sale un momento en una **tarjeta flotante** ([popups], [popupFor]) y se queda en la lista de la campana
/// ([all]) hasta que se quite. Los de la app se olvidan al cerrarla; los del teléfono siguen lo que haga Android.
class NoticeCenter extends ChangeNotifier {
  NoticeCenter({this.popupFor = const Duration(seconds: 4), this.maxAppNotices = 40});

  /// El de la app (los avisos de cualquier pantalla van aquí).
  static NoticeCenter main = NoticeCenter();

  /// Cuánto se ve la tarjeta flotante (las que llevan botón, el doble).
  final Duration popupFor;

  /// Cuántos avisos de la app se recuerdan (los más viejos se olvidan).
  final int maxAppNotices;

  final Map<String, Notice> _phone = {};
  final List<Notice> _app = [];
  final List<Notice> _popups = [];
  final Map<String, Timer> _timers = {};
  int _counter = 0;
  bool _disposed = false;

  PhoneNotificationSource? _source;
  StreamSubscription<PhoneNotificationEvent>? _sub;
  AppLifecycleListener? _lifecycle;
  bool? _access;

  /// Cuántas pantallas lo están enseñando (el `NoticeHost`): sin ninguna, los avisos de la app salen como antes (abajo).
  int hosts = 0;

  /// ¿Hay quien enseñe las tarjetas?
  bool get hosted => hosts > 0;

  /// Todos, del más nuevo al más viejo.
  List<Notice> get all {
    final list = [..._phone.values, ..._app]..sort((a, b) => b.time.compareTo(a.time));
    return list;
  }

  /// Solo las del teléfono (para los iconos de la barra de arriba).
  List<Notice> get phone => all.where((n) => n.fromPhone).toList();

  /// Las tarjetas flotantes que se ven ahora (la más nueva arriba).
  List<Notice> get popups => List.unmodifiable(_popups);

  int get count => _phone.length + _app.length;

  /// ¿Tiene Mobile el acceso a las notificaciones del teléfono? (`null` sin saberlo aún o sin teléfono).
  bool? get phoneAccess => _access;

  /// Se conecta a las notificaciones del teléfono: las de ahora y las que lleguen. Al volver a la app vuelve a mirar si hay acceso.
  Future<void> connect(PhoneNotificationSource source) async {
    if (identical(_source, source)) return;
    await _sub?.cancel();
    _source = source;
    _sub = source.events.listen(_onEvent);
    _lifecycle ??= AppLifecycleListener(onResume: () => unawaited(recheck()));
    await recheck();
  }

  /// Vuelve a mirar el acceso y las que hay.
  Future<void> recheck() async {
    final source = _source;
    if (source == null) return;
    final access = await source.enabled();
    if (_disposed) return;
    _access = access;
    if (access) {
      final items = await source.active();
      if (_disposed) return;
      _phone
        ..clear()
        ..addEntries(items.map((n) => MapEntry(n.key, Notice.fromPhone(n))));
    } else {
      _phone.clear();
    }
    notifyListeners();
  }

  void _onEvent(PhoneNotificationEvent event) {
    if (_disposed) return;
    switch (event) {
      case PhoneNotificationsReset(:final items):
        _access = true;
        _phone
          ..clear()
          ..addEntries(items.map((n) => MapEntry(n.key, Notice.fromPhone(n))));
      case PhoneNotificationPosted(:final item):
        final before = _phone[item.key];
        final next = Notice.fromPhone(item);
        _phone[item.key] = next;
        // una app que actualiza la suya sin cambiar el texto (una barra de progreso, la hora) no salta otra vez
        if (before == null || before.title != next.title || before.text != next.text) _popup(next);
      case PhoneNotificationRemoved(:final key):
        _phone.remove(key);
        _unpop(key);
    }
    notifyListeners();
  }

  /// Un aviso de la app: sale en la tarjeta flotante y queda en la campana.
  Notice say(String message, {NoticeKind kind = NoticeKind.info, String? detail, String? actionLabel, VoidCallback? action}) {
    final notice = Notice(
      id: 'app-${_counter++}',
      kind: kind,
      title: message,
      text: detail,
      time: DateTime.now(),
      actionLabel: actionLabel,
      action: action,
    );
    _app.add(notice);
    if (_app.length > maxAppNotices) _app.removeAt(0);
    _popup(notice);
    notifyListeners();
    return notice;
  }

  void _popup(Notice notice) {
    _unpop(notice.id, notify: false);
    _popups.insert(0, notice);
    while (_popups.length > 3) {
      _timers.remove(_popups.removeLast().id)?.cancel();
    }
    _timers[notice.id] = Timer(notice.action != null ? popupFor * 2 : popupFor, () => _unpop(notice.id));
  }

  /// Quita la tarjeta flotante (el aviso sigue en la campana).
  void hidePopup(String id) => _unpop(id);

  void _unpop(String id, {bool notify = true}) {
    _timers.remove(id)?.cancel();
    final before = _popups.length;
    _popups.removeWhere((n) => n.id == id);
    if (notify && before != _popups.length && !_disposed) notifyListeners();
  }

  /// Quita un aviso (si es del teléfono, también de Android).
  Future<void> dismiss(String id) async {
    _unpop(id, notify: false);
    final phone = _phone.remove(id);
    _app.removeWhere((n) => n.id == id);
    notifyListeners();
    if (phone != null) await _source?.dismiss(id);
  }

  /// Quita todos (los del teléfono que se puedan quitar, también de Android).
  Future<void> clearAll() async {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    _popups.clear();
    _app.clear();
    final hadPhone = _phone.isNotEmpty;
    _phone.clear();
    notifyListeners();
    if (hadPhone) await _source?.dismissAll();
  }

  /// Toca un aviso: el del teléfono abre su app (lo que abriría en Android); el de la app hace su acción.
  Future<bool> open(Notice notice) async {
    _unpop(notice.id);
    if (notice.fromPhone) return await _source?.open(notice.id) ?? false;
    notice.action?.call();
    return notice.action != null;
  }

  /// Abre el ajuste de Android para dar el acceso a las notificaciones.
  Future<bool> openSettings() async => await _source?.openSettings() ?? false;

  @override
  void dispose() {
    _disposed = true;
    for (final t in _timers.values) {
      t.cancel();
    }
    unawaited(_sub?.cancel());
    _lifecycle?.dispose();
    super.dispose();
  }
}
