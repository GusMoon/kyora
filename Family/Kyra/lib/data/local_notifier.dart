import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Un aviso del teléfono al momento (hoy, solo el de que el servidor se está llenando). Lo real usa las notificaciones de Android; las
/// pruebas usan uno falso.
abstract class LocalNotifier {
  /// Pide el permiso de notificaciones. `true` si los avisos van a poder salir.
  Future<bool> ensurePermissions();

  /// Muestra la notificación ahora mismo.
  Future<void> showNow({required int id, required String title, required String body});
}

class AndroidLocalNotifier implements LocalNotifier {
  AndroidLocalNotifier([FlutterLocalNotificationsPlugin? plugin]) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  Future<void>? _ready;

  static const _serverChannel = AndroidNotificationDetails(
    'com.kyora.kyora_chat.server',
    'Servidor',
    channelDescription: 'Aviso de cuando tu proyecto de Supabase se está llenando',
    importance: Importance.high,
    priority: Priority.high,
  );

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  Future<void> _init() => _ready ??= () async {
    await _android?.initialize(settings: const AndroidInitializationSettings('@mipmap/ic_launcher'));
  }();

  @override
  Future<bool> ensurePermissions() async {
    await _init();
    final android = _android;
    if (android == null) return false;
    return await android.requestNotificationsPermission() ?? true;
  }

  @override
  Future<void> showNow({required int id, required String title, required String body}) async {
    await _init();
    await _android?.show(id: id, title: title, body: body, notificationDetails: _serverChannel);
  }
}
