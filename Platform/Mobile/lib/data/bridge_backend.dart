import '../models/bridge.dart';

/// El puente con la PC en Supabase (ver `Server/supabase/puente.sql`). La implementación real es `ChatRepository`; los tests usan una
/// falsa. Todo lanza `ChatException` (con el código `no_bridge` si falta ejecutar `puente.sql`).
abstract class BridgeBackend {
  /// Cuánto vale un prompt sin entregar: pasado este tiempo caduca.
  static const promptLifetime = Duration(minutes: 30);

  /// Cómo está cada dispositivo (la PC) ahora mismo.
  Future<List<DeviceStatus>> deviceStatus();

  /// Las sesiones de Claude Code, la más reciente primero.
  Future<List<ClaudeSession>> sessions();

  /// Las peticiones recientes (prompts, permisos y preguntas), la más reciente primero.
  Future<List<ClaudeRequest>> requests({int limit = 60});

  /// El interruptor «Control desde el móvil».
  Future<bool> remoteControl();
  Future<void> setRemoteControl(bool on);

  /// Manda un prompt a una sesión (o a la primera que espere, con `sessionId` nulo). Devuelve el id de la petición.
  Future<String> sendPrompt({required String text, String? sessionId, String project = ''});

  /// Contesta un permiso o una pregunta: `{decision: …}` o `{option: …}`. `false` si ya no se podía (caducó o ya estaba contestado).
  Future<bool> answer(String requestId, Map<String, Object?> answer);

  /// Avisa cada vez que cambia algo del puente (Realtime), para volver a leer.
  Stream<void> changes();
}
