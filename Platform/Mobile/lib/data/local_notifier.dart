import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'alarm_scheduler.dart';

/// Por qué canal de Android sale un aviso: el del servidor (que se está llenando) o el de Claude Code (terminó o pide permiso). Cada uno
/// se puede silenciar aparte desde los ajustes de Android.
enum NotifyChannel { server, claude }

/// Un aviso del teléfono al momento. Lo real usa las notificaciones de Android; las pruebas usan uno falso.
abstract class LocalNotifier {
  /// Pide el permiso de notificaciones. `true` si los avisos van a poder salir.
  Future<bool> ensurePermissions();

  /// Muestra la notificación ahora mismo. `payload`: lo que llega por [taps] si se toca.
  Future<void> showNow({required int id, required String title, required String body, NotifyChannel channel = NotifyChannel.server, String? payload});

  /// Los avisos que se tocan (su `payload`): la app abre lo suyo.
  Stream<String> get taps;
}

/// Las notificaciones de Android: los avisos al momento ([LocalNotifier]) y los programados de la agenda ([AlarmScheduler]). Es **una sola**
/// instancia del plugin para todo (si se iniciara dos veces, la segunda pisaría a quién llegan los toques).
class AndroidLocalNotifier implements LocalNotifier, AlarmScheduler {
  AndroidLocalNotifier([FlutterLocalNotificationsPlugin? plugin]) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  Future<void>? _ready;
  final _taps = StreamController<String>.broadcast();
  String? _launchPayload; // el aviso que abrió la app (cuando estaba cerrada del todo)

  /// Los avisos de Claude Code: al desplegarlos se lee el texto entero.
  static AndroidNotificationDetails claudeDetails(String body) => AndroidNotificationDetails(
    'com.kyora.kyora_chat.claude',
    'Claude Code',
    channelDescription: 'Cuando Claude Code termina en tu PC o te pide permiso',
    importance: Importance.high,
    priority: Priority.high,
    styleInformation: BigTextStyleInformation(body),
  );

  static const _serverChannel = AndroidNotificationDetails(
    'com.kyora.kyora_chat.server',
    'Servidor',
    channelDescription: 'Aviso de cuando tu proyecto de Supabase se está llenando',
    importance: Importance.high,
    priority: Priority.high,
  );

  /// Los recordatorios de la agenda.
  static const _reminderChannel = AndroidNotificationDetails(
    'com.kyora.kyora_chat.reminders',
    'Recordatorios',
    channelDescription: 'Avisos de tus recordatorios',
    importance: Importance.high,
    priority: Priority.high,
  );

  /// Los hábitos, los días que tocan.
  static const _habitChannel = AndroidNotificationDetails(
    'com.kyora.kyora_chat.habits',
    'Hábitos',
    channelDescription: 'El aviso de tus hábitos, los días que tocan',
    importance: Importance.high,
    priority: Priority.high,
  );

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  Future<void> _init() => _ready ??= () async {
    tzdata.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier));
    } catch (_) {
      tz.setLocalLocation(tz.UTC); // sin saber la zona: los avisos irían a la hora UTC
    }
    await _android?.initialize(
      settings: const AndroidInitializationSettings('@mipmap/ic_launcher'),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty) _taps.add(payload);
      },
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) _launchPayload = launch?.notificationResponse?.payload;
  }();

  @override
  Stream<String> get taps {
    unawaited(_init().then((_) {
      final first = _launchPayload;
      _launchPayload = null;
      if (first != null && first.isNotEmpty) _taps.add(first);
    }));
    return _taps.stream;
  }

  @override
  Future<bool> ensurePermissions() async {
    await _init();
    final android = _android;
    if (android == null) return false;
    return await android.requestNotificationsPermission() ?? true;
  }

  @override
  Future<void> showNow({required int id, required String title, required String body, NotifyChannel channel = NotifyChannel.server, String? payload}) async {
    await _init();
    final details = channel == NotifyChannel.claude ? claudeDetails(body) : _serverChannel;
    await _android?.show(id: id, title: title, body: body, notificationDetails: details, payload: payload);
  }

  // ---------- los avisos programados de la agenda ----------

  @override
  Future<bool> ensureAlarmPermissions() async {
    final allowed = await ensurePermissions();
    final android = _android;
    if (android != null && await android.canScheduleExactNotifications() != true) await android.requestExactAlarmsPermission();
    return allowed;
  }

  Future<AndroidScheduleMode> _mode() async =>
      await _android?.canScheduleExactNotifications() == true ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle;

  @override
  Future<void> scheduleAt({required int id, required String title, String? body, required DateTime at}) async {
    await _init();
    final android = _android;
    if (android == null) return;
    await android.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: tz.TZDateTime.from(at, tz.local),
      notificationDetails: _reminderChannel,
      scheduleMode: await _mode(),
    );
  }

  @override
  Future<void> scheduleWeekly({required int id, required String title, String? body, required int weekday, required int hour, required int minute}) async {
    await _init();
    final android = _android;
    if (android == null) return;
    final now = tz.TZDateTime.now(tz.local);
    var next = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    // el próximo de ese día de la semana (con el constructor y no sumando horas: así un cambio de horario no lo mueve)
    while (next.weekday != weekday || !next.isAfter(now)) {
      next = tz.TZDateTime(tz.local, next.year, next.month, next.day + 1, hour, minute);
    }
    await android.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: next,
      notificationDetails: _habitChannel,
      scheduleMode: await _mode(),
      matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
    );
  }

  @override
  Future<void> cancel(int id) async {
    await _init();
    await _android?.cancel(id: id);
  }
}
