/// El chat familiar de HERA: cada familiar tiene **un hilo** con el administrador. Lo comparten HERA (el familiar) y Kyora (la sección
/// «Familia», donde se contesta). Tabla `hera_messages` y bucket `hera-files` (Server/supabase/hera.sql).
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'chat_backend.dart';
import 'chat_repository.dart' show explainPostgrest, explainStorage;

/// Lo más que puede pesar un archivo del chat familiar (el mismo límite que pone el bucket).
const maxHeraFileBytes = 25 * 1024 * 1024;

/// Un mensaje del hilo.
class HeraMessage {
  const HeraMessage({
    required this.id,
    required this.memberId,
    required this.senderId,
    required this.createdAt,
    this.body = '',
    this.filePath,
    this.fileName,
    this.mime,
    this.sizeBytes = 0,
    this.readAt,
  });

  final String id;

  /// De quién es el hilo (el familiar).
  final String memberId;

  /// Quién lo escribió: el familiar o el administrador.
  final String senderId;
  final String body;

  /// Dónde está el archivo en el bucket (`<familiar>/<mensaje>/<nombre>`).
  final String? filePath;
  final String? fileName;
  final String? mime;
  final int sizeBytes;
  final DateTime createdAt;
  final DateTime? readAt;

  bool get hasFile => fileName != null && fileName!.isNotEmpty;
  bool get isImage => hasFile && (mime ?? '').startsWith('image/');

  /// Lo que se enseña en una línea (la lista de hilos, el inicio, la notificación).
  String get preview => body.isNotEmpty ? body : (isImage ? 'Foto' : (fileName ?? 'Archivo'));

  HeraMessage copyWith({DateTime? readAt}) => HeraMessage(
    id: id,
    memberId: memberId,
    senderId: senderId,
    createdAt: createdAt,
    body: body,
    filePath: filePath,
    fileName: fileName,
    mime: mime,
    sizeBytes: sizeBytes,
    readAt: readAt ?? this.readAt,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'member_id': memberId,
    'sender_id': senderId,
    'body': body,
    'file_path': filePath,
    'file_name': fileName,
    'mime_type': mime,
    'size_bytes': sizeBytes,
    'created_at': createdAt.toUtc().toIso8601String(),
    'read_at': readAt?.toUtc().toIso8601String(),
  };

  factory HeraMessage.fromJson(Map<String, Object?> json) => HeraMessage(
    id: json['id'] as String,
    memberId: json['member_id'] as String,
    senderId: json['sender_id'] as String,
    body: (json['body'] as String?) ?? '',
    filePath: json['file_path'] as String?,
    fileName: json['file_name'] as String?,
    mime: json['mime_type'] as String?,
    sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
    createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
    readAt: json['read_at'] == null ? null : DateTime.parse(json['read_at'] as String).toLocal(),
  );
}

/// Un archivo que se va a mandar.
class HeraUpload {
  const HeraUpload({required this.name, required this.mime, required this.bytes});

  final String name;
  final String mime;
  final Uint8List bytes;
}

/// El hilo de un familiar, como lo ve el administrador en su lista.
class HeraThread {
  const HeraThread({required this.memberId, required this.username, this.last, this.unread = 0});

  final String memberId;
  final String username;
  final HeraMessage? last;
  final int unread;
}

abstract class HeraChatBackend {
  /// La cuenta con sesión, o `null`.
  String? get userId;

  /// Los últimos mensajes del hilo de [memberId], del más antiguo al más nuevo.
  Future<List<HeraMessage>> list(String memberId, {int limit = 200});

  /// Manda un mensaje. El [id] lo pone el teléfono: reintentar no lo duplica.
  Future<HeraMessage> send({required String id, required String memberId, String body = '', HeraUpload? file});

  /// Marca como leído lo que mandó la otra persona.
  Future<void> markRead(String memberId);

  Future<Uint8List> download(String path);

  Future<void> delete(HeraMessage message);

  /// Todos los hilos (solo el administrador).
  Future<List<HeraThread>> threads();

  /// Avisa cuando llega, cambia o se borra un mensaje.
  Stream<void> changes();
}

/// El nombre de archivo que admite Storage: sin barras ni caracteres raros.
String heraFileName(String name) {
  final clean = name.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_').trim();
  return clean.isEmpty || clean.startsWith('.') ? 'archivo$clean' : clean;
}

class SupabaseHeraChat implements HeraChatBackend {
  SupabaseHeraChat(this._client);

  final SupabaseClient _client;

  static const table = 'hera_messages';
  static const bucket = 'hera-files';

  @override
  String? get userId => _client.auth.currentUser?.id;

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on ChatException {
      rethrow;
    } on PostgrestException catch (e) {
      final text = e.message.toLowerCase();
      if ((e.code == 'PGRST205' || e.code == 'PGRST202' || e.code == '42P01' || e.code == '42883') && text.contains('hera_')) {
        throw const ChatException('Falta crear el chat familiar: ejecuta Server/supabase/hera.sql en Supabase.', code: 'no_hera');
      }
      throw explainPostgrest(e);
    } on StorageException catch (e) {
      if (e.message.toLowerCase().contains('bucket not found')) {
        throw const ChatException('Falta crear el chat familiar: ejecuta Server/supabase/hera.sql en Supabase.', code: 'no_hera');
      }
      throw explainStorage(e);
    } catch (_) {
      throw const ChatException('Sin conexión', retryable: true, code: 'offline');
    }
  }

  @override
  Future<List<HeraMessage>> list(String memberId, {int limit = 200}) async {
    final rows = await _guard(() => _client.from(table).select().eq('member_id', memberId).order('created_at', ascending: false).limit(limit));
    return [for (final row in rows.reversed) HeraMessage.fromJson(Map<String, Object?>.from(row))];
  }

  @override
  Future<HeraMessage> send({required String id, required String memberId, String body = '', HeraUpload? file}) async {
    String? path;
    if (file != null) {
      if (file.bytes.length > maxHeraFileBytes) throw const ChatException('El archivo pesa más de 25 MB.', code: '413');
      path = '$memberId/$id/${heraFileName(file.name)}';
      await _guard(() => _client.storage.from(bucket).uploadBinary(path!, file.bytes, fileOptions: FileOptions(contentType: file.mime, upsert: true)));
    }
    final row = <String, Object?>{
      'id': id,
      'member_id': memberId,
      'body': body,
      'file_path': path,
      'file_name': file?.name,
      'mime_type': file?.mime,
      'size_bytes': file?.bytes.length,
    };
    return _guard(() async {
      try {
        final created = await _client.from(table).insert(row).select().single();
        return HeraMessage.fromJson(Map<String, Object?>.from(created));
      } on PostgrestException catch (e) {
        if (e.code != '23505') rethrow; // ya había llegado en un intento anterior
        final existing = await _client.from(table).select().eq('id', id).single();
        return HeraMessage.fromJson(Map<String, Object?>.from(existing));
      }
    });
  }

  @override
  Future<void> markRead(String memberId) => _guard(() async {
    await _client.rpc('hera_mark_read', params: {'p_member': memberId});
  });

  @override
  Future<Uint8List> download(String path) => _guard(() => _client.storage.from(bucket).download(path));

  @override
  Future<void> delete(HeraMessage message) async {
    await _guard(() => _client.from(table).delete().eq('id', message.id));
    final path = message.filePath;
    if (path != null) await _guard(() => _client.storage.from(bucket).remove([path]));
  }

  @override
  Future<List<HeraThread>> threads() async {
    final data = await _guard(() => _client.rpc('hera_threads'));
    return [
      for (final item in (data as List<dynamic>? ?? const []))
        HeraThread(
          memberId: (item as Map)['member_id'] as String,
          username: (item['username'] as String?) ?? 'familiar',
          unread: (item['unread'] as num?)?.toInt() ?? 0,
          last: item['last'] == null ? null : HeraMessage.fromJson(Map<String, Object?>.from(item['last'] as Map)),
        ),
    ];
  }

  @override
  Stream<void> changes() {
    late final StreamController<void> controller;
    RealtimeChannel? channel;
    controller = StreamController<void>(
      onListen: () {
        final created = _client.channel('hera-chat-${DateTime.now().microsecondsSinceEpoch}');
        created.onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: table, callback: (_) => controller.add(null));
        // al (re)conectar se pide todo otra vez: lo que llegó mientras tanto no manda aviso
        created.subscribe((status, error) {
          if (status == RealtimeSubscribeStatus.subscribed && !controller.isClosed) controller.add(null);
        });
        channel = created;
      },
      onCancel: () async {
        final current = channel;
        channel = null;
        if (current != null) await _client.removeChannel(current);
      },
    );
    return controller.stream;
  }
}
