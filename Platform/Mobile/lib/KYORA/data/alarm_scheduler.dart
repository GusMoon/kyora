/// Lo que la agenda necesita del teléfono para **avisar a una hora aunque la app esté cerrada** (y tras reiniciar): programar y cancelar
/// avisos. Lo real son las notificaciones de Android (`AndroidLocalNotifier`); las pruebas usan uno falso.
abstract class AlarmScheduler {
  /// Pide los permisos (notificaciones y, si hace falta, alarmas exactas). `true` si los avisos van a poder salir.
  Future<bool> ensureAlarmPermissions();

  /// Un aviso una vez, a esa hora (si ya había uno con ese número, lo reemplaza).
  Future<void> scheduleAt({required int id, required String title, String? body, required DateTime at});

  /// Un aviso que se repite cada semana ese día (1 = lunes) a esa hora (si ya había uno con ese número, lo reemplaza).
  Future<void> scheduleWeekly({required int id, required String title, String? body, required int weekday, required int hour, required int minute});

  Future<void> cancel(int id);
}
