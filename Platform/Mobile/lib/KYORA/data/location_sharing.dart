import 'package:supabase_flutter/supabase_flutter.dart';

import 'chat_backend.dart';

/// Lo que necesita HERA del servidor para compartir la ubicación (Server/supabase/hera.sql, parte 3).
abstract class LocationSharingBackend {
  /// La persona aceptó: devuelve la clave con la que su teléfono manda la posición.
  Future<String> startSharing();

  /// Dejó de compartir: el servidor borra la posición y anula la clave.
  Future<void> stopSharing();
}

class SupabaseLocationSharing implements LocationSharingBackend {
  SupabaseLocationSharing(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PostgrestException catch (e) {
      throw ChatException('El servidor no aceptó la ubicación (${e.code ?? e.message}).', code: e.code);
    } catch (_) {
      throw const ChatException('Sin conexión con el servidor', retryable: true, code: 'offline');
    }
  }

  @override
  Future<String> startSharing() => _guard(() async => await _client.rpc('location_start') as String);

  @override
  Future<void> stopSharing() => _guard(() async => await _client.rpc('location_stop'));
}
