import 'dart:async';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../config.dart';
import '../models/event.dart';
import '../models/message.dart';
import '../models/presence.dart';
import '../models/profile.dart';
import '../models/track.dart';
import '../models/bridge.dart';
import 'account_backend.dart';
import 'admin_backend.dart';
import 'bridge_backend.dart';
import 'chat_backend.dart';
import 'sync_rows.dart';
import 'cloud_files.dart';
import 'server_stats.dart';
import 'music_backend.dart';
import 'password_vault.dart';

/// El chat sobre Supabase: el mismo contrato que usa la PC (Server/supabase/endpoints.md). Sesión con correo y contraseña,
/// funciones RPC para enviar y leer, Storage para los archivos y Realtime para lo que llega al instante. También sirve la
/// música (las canciones que la PC manda con «Descargar»: `music_tracks` y sus MP3 en el mismo bucket), las cuentas, la nube y la bóveda
/// de contraseñas.
class ChatRepository implements BridgeBackend, ChatBackend, MusicBackend, AccountBackend, AdminBackend, ServerBackend, CloudBackend {
  ChatRepository(this._client);

  final SupabaseClient _client;

  @override
  String? get userId => _client.auth.currentUser?.id;

  @override
  bool get signedIn => _client.auth.currentSession != null;

  @override
  Stream<void> get authChanges => _client.auth.onAuthStateChange.map<void>((_) {});

  // ---------- sesión ----------

  @override
  Future<void> signIn(String identifier, String password) =>
      _guard(() => _client.auth.signInWithPassword(email: loginEmail(identifier), password: password));

  @override
  Future<void> claimAccount(String code) async {
    await _guard(() => _client.rpc('claim_account', params: {'p_code': code.trim()}));
  }

  @override
  Future<void> signOut() => _guard(() => _client.auth.signOut());

  @override
  Future<Profile?> myProfile() async {
    final data = await _guard(() => _client.rpc('my_profile'));
    if (data == null) return null;
    return Profile.fromJson(Map<String, dynamic>.from(data as Map));
  }

  // ---------- presencia y cuentas (administrador) ----------

  @override
  Future<void> touchPresence() async {
    await _guard(() => _client.rpc('touch_presence'));
    await _touchDevice();
  }

  /// ¿Falta `touch_device` (puente.sql sin ejecutar, o la cuenta no es la de administrador)? Entonces no se vuelve a intentar.
  bool _deviceBeatOff = false;

  /// El mismo «sigo aquí», pero **por dispositivo** (`touch_device('movil')` de puente.sql): así la PC sabe si el cel está en línea
  /// (la vista del cel de la habitación del escritorio). Si falla, no pasa nada: la presencia de la cuenta ya se mandó.
  Future<void> _touchDevice() async {
    if (_deviceBeatOff) return;
    try {
      await _client.rpc('touch_device', params: {
        'p_device': 'movil',
        'p_info': {'state': 'on', 'app': 'mobile'},
      });
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202' || e.code == '42883' || e.code == '42501') _deviceBeatOff = true;
    } catch (_) {
      // sin conexión: el siguiente latido lo intenta otra vez
    }
  }

  @override
  Future<List<PresenceEntry>> listPresence() async {
    final data = await _guard(() => _client.rpc('list_presence'));
    return [
      for (final item in (data as List<dynamic>? ?? const [])) PresenceEntry.fromJson(Map<String, dynamic>.from(item as Map)),
    ];
  }

  /// Llama a la función `admin-users` (con la sesión de quien administra) y devuelve su respuesta.
  Future<Map<String, dynamic>> _adminCall(Map<String, Object?> body) async {
    try {
      final response = await _client.functions.invoke('admin-users', body: body);
      final data = response.data;
      return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
    } on FunctionException catch (e) {
      final details = e.details;
      final code = details is Map ? details['error'] as String? : null;
      throw explainAdminError(code, e.status);
    } on ChatException {
      rethrow;
    } catch (_) {
      throw const ChatException('Sin conexión con Supabase', retryable: true, code: 'offline');
    }
  }

  @override
  Future<IssuedCode> createAccount({required String username, required String password, required Role role, String? email}) async {
    final wanted = email?.trim().toLowerCase();
    final data = await _adminCall({'action': 'create', 'username': username.trim(), 'password': password, 'role': role == Role.admin ? 'admin' : 'intern', 'email': ?wanted});
    final name = (data['username'] as String?) ?? username.trim().toLowerCase();
    final id = data['id'] as String?;
    // una función admin-users anterior ignora el correo: se deshace la cuenta en vez de dejarla con otro
    if (wanted != null && data['email'] != wanted) {
      if (id != null) await removeAccount(id);
      throw const ChatException('Para usar correos propios hay que volver a desplegar la función admin-users (ver Server/supabase/README.md).', code: 'function_old');
    }
    return IssuedCode(userId: id, username: name, email: (data['email'] as String?) ?? loginEmail(name), code: data['code'] as String);
  }

  /// Lo de hera.sql: si aún no se ha ejecutado, se dice así.
  Future<T> _hera<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on PostgrestException catch (e) {
      if (const ['PGRST202', 'PGRST205', '42883', '42P01'].contains(e.code)) {
        throw const ChatException('Falta ejecutar Server/supabase/hera.sql en Supabase.', code: 'hera_sql');
      }
      throw explainPostgrest(e);
    } catch (_) {
      throw const ChatException('Sin conexión con Supabase', retryable: true, code: 'offline');
    }
  }

  @override
  Future<Map<String, Credential>> listCredentials() => _hera(() async {
        final data = await _client.rpc('admin_credentials');
        return {
          for (final row in (data as List<dynamic>? ?? const []).cast<Map<String, dynamic>>())
            row['user_id'] as String: Credential(email: (row['email'] as String?) ?? '', password: row['password'] as String?),
        };
      });

  @override
  Future<void> setPassword(String userId, String password) => _hera(() async => await _client.rpc('admin_set_password', params: {'p_user': userId, 'p_password': password}));

  @override
  Future<List<PersonLocation>> listLocations() => _hera(() async {
        final rows = await _client.from('locations').select();
        return [for (final row in rows) PersonLocation.fromJson(Map<String, dynamic>.from(row))];
      });

  @override
  Stream<void> locationChanges() {
    final changes = StreamController<void>();
    final channel = _client.channel('locations-${const Uuid().v4()}')
      ..onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'locations', callback: (_) {
        if (!changes.isClosed) changes.add(null);
      })
      ..subscribe();
    changes.onCancel = () async {
      await _client.removeChannel(channel);
      unawaited(changes.close());
    };
    return changes.stream;
  }

  @override
  Future<void> setRole(String userId, Role role) async {
    await _adminCall({'action': 'set_role', 'user_id': userId, 'role': role == Role.admin ? 'admin' : 'intern'});
  }

  @override
  Future<IssuedCode> regenerateCode(String userId, String username) async {
    final data = await _adminCall({'action': 'regenerate_code', 'user_id': userId});
    return IssuedCode(username: username, code: data['code'] as String);
  }

  @override
  Future<void> removeAccount(String userId) async {
    await _adminCall({'action': 'remove', 'user_id': userId});
  }

  // ---------- mensajes ----------

  @override
  Future<String> ensureConversation({String name = 'General'}) async {
    // «General» sin parámetro: así el Server sigue funcionando aunque aún no se haya ejecutado Server/supabase/claude.sql
    final id = await _guard(() => name == 'General'
        ? _client.rpc('ensure_default_conversation')
        : _client.rpc('ensure_default_conversation', params: {'p_name': name}));
    return id.toString();
  }

  @override
  Future<List<Message>> listMessages(String conversationId, {DateTime? before, DateTime? after, int limit = 50}) async {
    final data = await _guard(() => _client.rpc('list_messages', params: {
          'p_conversation_id': conversationId,
          'p_before': before?.toUtc().toIso8601String(),
          'p_after': after?.toUtc().toIso8601String(),
          'p_limit': limit,
        }));
    return [
      for (final item in (data as List<dynamic>? ?? const [])) Message.fromJson(Map<String, dynamic>.from(item as Map)),
    ];
  }

  @override
  Future<Message> sendMessage({
    required String id,
    required String conversationId,
    required DateTime sentAt,
    required String device,
    String? body,
    List<Attachment> attachments = const [],
  }) async {
    final data = await _guard(() => _client.rpc('send_message', params: {
          'p_id': id,
          'p_conversation_id': conversationId,
          'p_body': body,
          'p_sent_at': sentAt.toUtc().toIso8601String(),
          'p_device': device,
          'p_attachments': [for (final a in attachments) a.toRpc()],
        }));
    return Message.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<void> deleteMessage(String id, {List<String> paths = const []}) async {
    if (paths.isNotEmpty) await _guard(() => _client.storage.from(AppConfig.bucket).remove(paths));
    await _guard(() => _client.from('messages').delete().eq('id', id)); // los adjuntos caen en cascada
  }

  // ---------- archivos ----------

  @override
  Future<void> upload(String storagePath, Uint8List bytes, String mime) async {
    await _guard(() => _client.storage
        .from(AppConfig.bucket)
        .uploadBinary(storagePath, bytes, fileOptions: FileOptions(contentType: mime, upsert: true)));
  }

  @override
  Future<String> signedUrl(String storagePath) =>
      _guard(() => _client.storage.from(AppConfig.bucket).createSignedUrl(storagePath, 3600));

  // ---------- música ----------

  @override
  Future<List<Track>> listTracks({int limit = 200}) async {
    final data = await _guard(() => _client.rpc('list_music_tracks', params: {'p_limit': limit}));
    return [
      for (final item in (data as List<dynamic>? ?? const [])) Track.fromJson(Map<String, dynamic>.from(item as Map)),
    ];
  }

  @override
  Future<bool> deleteTrack(Track track) async {
    // primero la fila (si las reglas no dejan, no se toca el archivo) y luego el MP3
    final rows = await _guard(() => _client.from('music_tracks').delete().eq('id', track.id).select('id'));
    if ((rows as List).isEmpty) {
      await confirmReceived(track.id);
      return false;
    }
    await _guard(() => _client.storage.from(AppConfig.bucket).remove([track.storagePath]));
    return true;
  }

  @override
  Future<void> confirmReceived(String trackId) async {
    await _guard(() => _client.rpc('confirm_track_received', params: {'p_id': trackId}));
  }

  @override
  Future<Uint8List> downloadTrack(String storagePath) =>
      _guard(() => _client.storage.from(AppConfig.bucket).download(storagePath));

  @override
  Future<Map<String, String>> signedUrls(List<String> storagePaths, int expiresIn) async {
    if (storagePaths.isEmpty) return {};
    final results = await _guard(() => _client.storage.from(AppConfig.bucket).createSignedUrlsResult(storagePaths, expiresIn));
    return {
      for (final result in results)
        if (result is SignedUrlSuccess) result.path: _absolute(result.signedUrl),
    };
  }

  /// Supabase puede devolver la dirección firmada sin el servidor delante; con él delante, se deja tal cual.
  String _absolute(String url) => url.startsWith('http') ? url : '${AppConfig.supabaseUrl}/storage/v1$url';

  @override
  Stream<void> trackChanges() {
    late final StreamController<void> controller;
    RealtimeChannel? channel;
    controller = StreamController<void>(
      onListen: () {
        final created = _client.channel('kyora-musica-${DateTime.now().microsecondsSinceEpoch}');
        created.onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'music_tracks',
          callback: (_) => controller.add(null),
        );
        created.subscribe((status, error) {
          // al (re)conectarse también se pide la lista: así no se pierde lo que llegó con la conexión cortada
          if (!controller.isClosed && status == RealtimeSubscribeStatus.subscribed) controller.add(null);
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

  // ---------- subir filas ----------

  static const _pushChunk = 200;

  /// Sube filas por tandas: repetir una subida no duplica nada (`upsert` por su clave).
  Future<void> _upsert(String table, List<Map<String, Object?>> rows, String onConflict) async {
    for (var i = 0; i < rows.length; i += _pushChunk) {
      final chunk = rows.sublist(i, i + _pushChunk > rows.length ? rows.length : i + _pushChunk);
      await _guard(() => _client.from(table).upsert(chunk, onConflict: onConflict));
    }
  }

  /// Las filas de una tabla que cambiaron después de `since` (`synced_at`), por páginas.
  Future<List<Map<String, Object?>>> _readSince(String table, String? since) async {
    final all = <Map<String, Object?>>[];
    var cursor = since;
    while (true) {
      final base = _client.from(table).select();
      final rows = await _guard(() => (cursor == null ? base : base.gt('synced_at', cursor)).order('synced_at', ascending: true).limit(_pullPage));
      all.addAll([for (final r in rows) Map<String, Object?>.from(r)]);
      if (rows.length < _pullPage) return all;
      cursor = DateTime.parse(rows.last['synced_at'] as String).toUtc().toIso8601String();
    }
  }

  static const _pullPage = 500;

  /// Los eventos del calendario (`events`, ver `Server/supabase/calendar.sql`).
  RowBackend<CalendarEvent> get eventBackend => _SupabaseRows<CalendarEvent>(this, 'events', CalendarEvent.fromJson, (e) => e.toJson());

  // ---------- el servidor y la nube ----------

  @override
  Future<ServerStats> serverStats() async => parseStats(await _guard(() => _client.rpc('server_stats')));

  @override
  Future<List<CloudFile>> listCloud() async {
    final results = await Future.wait([
      _guard(() => _client.from('attachments').select('id, message_id, thumb_path, storage_path, file_name, mime_type, size_bytes, created_at, message:messages(sender_device, deleted_at, received_at)').order('created_at', ascending: false).limit(500)),
      _guard(() => _client.from('music_tracks').select('id, title, file_name, storage_path, mime_type, size_bytes, created_at, owner_id, recipient_id').order('created_at', ascending: false).limit(500)),
    ]);
    // los nombres de los pasantes, solo para decir a quién va cada canción (si no se pueden leer, se dice «un pasante»)
    final names = <String, String>{};
    try {
      final data = await _client.rpc('list_recipients');
      for (final r in (data as List<dynamic>? ?? const [])) {
        final m = Map<String, Object?>.from(r as Map);
        names[m['id'] as String] = (m['username'] as String?) ?? '';
      }
    } catch (_) {
      // no es administrador o no hay red: sin nombres
    }
    List<Map<String, Object?>> rows(Object list) => [for (final r in list as List) Map<String, Object?>.from(r as Map)];
    return mergeCloud(rows(results[0]), rows(results[1]), userId, names);
  }

  /// Sube el archivo como un **envío** del Server (un mensaje con ese adjunto, igual que el chat): así la PC lo recibe y lo ve en
  /// su Server, y en la Nube sale como «móvil». Si el mensaje no se pudo crear, el archivo subido se quita para no dejarlo huérfano.
  @override
  Future<String> uploadCloudFile(String name, String mime, Uint8List bytes) async {
    final uid = userId;
    if (uid == null) throw const ChatException('Entra con tu cuenta para subir a la nube.');
    final conversation = await ensureConversation();
    final id = const Uuid().v4();
    final path = sendPath(uid, conversation, id, name);
    await upload(path, bytes, mime);
    try {
      await sendMessage(
        id: id,
        conversationId: conversation,
        sentAt: DateTime.now(),
        device: AppConfig.deviceName,
        attachments: [Attachment(id: id, fileName: name, mimeType: mime, sizeBytes: bytes.length, storagePath: path, uploaded: true)],
      );
    } on ChatException {
      try {
        await _client.storage.from(AppConfig.bucket).remove([path]);
      } catch (_) {}
      rethrow;
    }
    return 'chat:$id';
  }

  @override
  Future<String> cloudUrl(String path, {String? download}) => _guard(() => _client.storage.from(AppConfig.bucket).createSignedUrl(path, 3600, download: download == null ? null : DownloadBehavior.named(download))).then(_absolute);

  @override
  Future<CloudDeleteResult> deleteCloudFile(CloudFile file) async {
    final paths = [file.path, if (file.thumbPath != null) file.thumbPath!];
    await _guard(() => _client.storage.from(AppConfig.bucket).remove(paths));
    if (file.source == CloudSource.music) {
      final rows = await _guard(() => _client.from('music_tracks').delete().eq('storage_path', file.path).select('id'));
      if ((rows as List).isEmpty) throw const ChatException('El servidor no dejó borrar esta canción (no es tuya).');
      return const CloudDeleteResult();
    }
    final attachmentId = file.id.substring('chat:'.length);
    final row = await _guard(() => _client.from('attachments').delete().eq('id', attachmentId).select('id'));
    if ((row as List).isEmpty) throw const ChatException('El servidor no dejó borrar este archivo.');
    final messageId = file.messageId;
    if (messageId == null) return const CloudDeleteResult();
    // ¿el envío se quedó sin archivos? entonces se borra también (vacío no sirve de nada)
    final msg = await _guard(() => _client.from('messages').select('id, attachments(id)').eq('id', messageId).maybeSingle());
    if (msg == null) return const CloudDeleteResult();
    final left = (msg['attachments'] as List?) ?? const [];
    if (left.isEmpty) {
      await deleteMessage(messageId);
      return const CloudDeleteResult(messageDeleted: true);
    }
    return const CloudDeleteResult();
  }

  // ---------- contraseñas ----------

  /// La bóveda de contraseñas (`vault_meta` y `vault_entries`) en Supabase.
  PasswordBackend get passwordBackend => _SupabasePasswords(this);

  // ---------- el puente con la PC ----------

  @override
  Future<List<DeviceStatus>> deviceStatus() async {
    final data = await _guard(() => _client.rpc('device_status'));
    return [for (final d in (data as List? ?? const [])) DeviceStatus.fromJson(Map<String, Object?>.from(d as Map))];
  }

  @override
  Future<List<ClaudeSession>> sessions() async {
    final rows = await _guard(() => _client.from('claude_sessions').select().order('updated_at', ascending: false).limit(20));
    return [for (final r in rows) ClaudeSession.fromJson(Map<String, Object?>.from(r))];
  }

  @override
  Future<List<ClaudeRequest>> requests({int limit = 60}) async {
    final rows = await _guard(() => _client.from('claude_requests').select().order('created_at', ascending: false).limit(limit));
    return [for (final r in rows) ClaudeRequest.fromJson(Map<String, Object?>.from(r))];
  }

  @override
  Future<bool> remoteControl() async => (await _guard(() => _client.rpc('remote_control_get'))) == true;

  @override
  Future<void> setRemoteControl(bool on) => _guard(() => _client.rpc('remote_control_set', params: {'p_on': on}));

  @override
  Future<String> sendPrompt({required String text, String? sessionId, String project = '', String cwd = '', String model = '', bool newChat = false}) async {
    final id = await _guard(
      () => _client.rpc('claude_request_create', params: {
        'p_kind': 'prompt',
        'p_session': sessionId ?? '',
        'p_project': project,
        'p_tool': '',
        'p_summary': text,
        // un prompt viejo no debe «despertar» a Claude horas después (gastaría tokens sin que lo esperes): si nadie lo toma, caduca
        'p_ttl_seconds': BridgeBackend.promptLifetime.inSeconds,
        // solo con algo que decir: así un `puente.sql` viejo (sin estos parámetros) sigue sirviendo para lo de siempre
        if (cwd.isNotEmpty) 'p_cwd': cwd,
        if (model.isNotEmpty) 'p_model': model,
        if (newChat) 'p_new': true,
      }),
    );
    return '$id';
  }

  @override
  Future<void> clearRequests() => _guard(() => _client.rpc('claude_requests_clear'));

  @override
  Future<ClaudeCatalog?> catalog() async {
    final row = await _guard(() => _client.from('claude_catalog').select().maybeSingle());
    return row == null ? null : ClaudeCatalog.fromJson(Map<String, Object?>.from(row));
  }

  @override
  Future<List<String>> openProjects() async {
    final data = await _guard(() => _client.rpc('claude_projects_get'));
    return data is List ? [for (final p in data) if (p is String && p.isNotEmpty) p] : const [];
  }

  @override
  Future<void> setOpenProjects(List<String> paths) => _guard(() => _client.rpc('claude_projects_set', params: {'p_projects': paths}));

  @override
  Future<String> command(String kind, [Map<String, Object?> payload = const {}]) async =>
      '${await _guard(() => _client.rpc('claude_command_create', params: {'p_kind': kind, 'p_payload': payload}))}';

  @override
  Future<ClaudeCommand?> commandState(String id) async {
    final row = await _guard(() => _client.from('claude_commands').select().eq('id', id).maybeSingle());
    return row == null ? null : ClaudeCommand.fromJson(Map<String, Object?>.from(row));
  }

  @override
  Future<bool> answer(String requestId, Map<String, Object?> answer) async =>
      (await _guard(() => _client.rpc('claude_request_answer', params: {'p_id': requestId, 'p_answer': answer}))) == true;

  @override
  Stream<void> changes() {
    late final StreamController<void> controller;
    RealtimeChannel? channel;
    controller = StreamController<void>(
      onListen: () {
        final created = _client.channel('kyora-puente-${DateTime.now().microsecondsSinceEpoch}');
        for (final table in const ['device_presence', 'claude_sessions', 'claude_requests', 'bridge_settings', 'claude_catalog']) {
          created.onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: table, callback: (_) => controller.add(null));
        }
        created.subscribe();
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

  // ---------- tiempo real ----------

  @override
  Stream<BackendSignal> signals(String conversationId) {
    late final StreamController<BackendSignal> controller;
    RealtimeChannel? channel;

    void onChange(PostgresChangePayload payload) {
      final isMessage = payload.table == 'messages';
      if (isMessage && payload.eventType == PostgresChangeEvent.delete) {
        controller.add(BackendSignal(SignalKind.deleted, payload.oldRecord['id'] as String?));
      } else if (isMessage && payload.eventType == PostgresChangeEvent.update && payload.newRecord['deleted_at'] != null) {
        controller.add(BackendSignal(SignalKind.deleted, payload.newRecord['id'] as String?));
      } else {
        controller.add(const BackendSignal(SignalKind.changed));
      }
    }

    controller = StreamController<BackendSignal>(
      onListen: () {
        final created = _client.channel('kyora-movil-${DateTime.now().microsecondsSinceEpoch}');
        for (final table in const ['messages', 'attachments']) {
          created.onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: table, callback: onChange);
        }
        created.subscribe((status, error) {
          if (controller.isClosed) return;
          controller.add(BackendSignal(status == RealtimeSubscribeStatus.subscribed ? SignalKind.connected : SignalKind.disconnected));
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

  // ---------- errores ----------

  /// Ejecuta algo de Supabase y convierte cualquier fallo en un `ChatException` en español.
  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on ChatException {
      rethrow;
    } on AuthException catch (e) {
      throw explainAuth(e);
    } on PostgrestException catch (e) {
      throw explainPostgrest(e);
    } on StorageException catch (e) {
      throw explainStorage(e);
    } catch (_) {
      // Sin red, tiempo agotado o conexión cortada: se reintenta solo.
      throw const ChatException('Sin conexión con Supabase', retryable: true, code: 'offline');
    }
  }
}

class _SupabaseRows<T extends SyncRow> implements RowBackend<T> {
  _SupabaseRows(this._repo, this._table, this._read, this._write);

  final ChatRepository _repo;
  final String _table;
  final T Function(Map<String, Object?> json) _read;
  final Map<String, Object?> Function(T row) _write;

  @override
  Future<void> push(List<T> rows) => _repo._upsert(_table, [for (final r in rows) _write(r)], 'id');

  @override
  Future<List<T>> pull(String? since) async => [for (final r in await _repo._readSince(_table, since)) _read(r)];
}

ChatException explainAuth(AuthException e) {
  final code = e.code ?? '';
  final text = e.message.toLowerCase();
  if (code == 'invalid_credentials' || text.contains('invalid login')) {
    return ChatException('Usuario o contraseña incorrectos.', code: 'invalid_credentials');
  }
  if (code == 'email_not_confirmed' || text.contains('not confirmed')) {
    return ChatException('Ese usuario aún no está confirmado en Supabase.', code: 'email_not_confirmed');
  }
  if (code == 'user_already_exists' || text.contains('already registered')) {
    return ChatException('Ese correo ya tiene una cuenta: entra con él.', code: 'user_already_exists');
  }
  if (code == 'weak_password' || text.contains('password should be')) {
    return ChatException('La contraseña es muy débil: usa al menos 6 caracteres.', code: 'weak_password');
  }
  if (code == 'signup_disabled' || text.contains('signups not allowed')) {
    return ChatException('El registro está desactivado en Supabase.', code: 'signup_disabled');
  }
  if (code == 'email_address_invalid' || text.contains('invalid format') || text.contains('is invalid')) {
    return ChatException('Supabase no aceptó ese correo: prueba con otro.', code: 'email_address_invalid');
  }
  if (code == 'over_request_rate_limit' || code == 'over_email_send_rate_limit' || e.statusCode == '429') {
    return ChatException('Demasiados intentos: espera un momento.', retryable: true, code: code);
  }
  final status = int.tryParse(e.statusCode ?? '');
  return ChatException(e.message, retryable: status == null || status >= 500, code: code);
}

ChatException explainPostgrest(PostgrestException e) {
  final code = e.code ?? '';
  final text = e.message.toLowerCase();
  final bridgeObject = text.contains('device_status') || text.contains('device_presence') || text.contains('claude_session') || text.contains('claude_request') || text.contains('claude_prompt') || text.contains('remote_control') || text.contains('bridge_settings') || text.contains('touch_device') || text.contains('claude_catalog') || text.contains('claude_command') || text.contains('claude_projects');
  if (bridgeObject && (code == 'PGRST202' || code == 'PGRST205' || code == '42883' || code == '42P01')) {
    return ChatException('Falta crear el puente con la PC: ejecuta Server/supabase/puente.sql en Supabase.', code: 'no_bridge');
  }
  final missingFunction = code == 'PGRST202' || code == '42883' || text.contains('could not find the function');
  if (missingFunction && text.contains('server_stats')) {
    return ChatException('Falta la función server_stats en Supabase. Vuelve a ejecutar Server/supabase/schema.sql en el SQL Editor.', code: code);
  }
  if (missingFunction) {
    return ChatException('Falta crear la base de datos: ejecuta Server/supabase/schema.sql en Supabase.', code: code);
  }
  if ((code == 'PGRST205' || code == '42P01' || code == '42703') && text.contains('events')) {
    return ChatException('Falta crear el calendario: ejecuta Server/supabase/calendar.sql en Supabase.', code: 'no_events');
  }
  if ((code == 'PGRST205' || code == '42P01') && text.contains('vault_')) {
    return ChatException('Falta la parte de contraseñas: vuelve a ejecutar Server/supabase/schema.sql en Supabase.', code: code);
  }
  if (code == 'PGRST205' || code == '42P01' || text.contains('music_tracks')) {
    return ChatException('Falta la parte de música: vuelve a ejecutar Server/supabase/schema.sql en Supabase.', code: code);
  }
  if (code == 'PGRST301' || code == 'PGRST303' || code == '401' || text.contains('jwt')) {
    return ChatException('La sesión caducó: vuelve a entrar.', retryable: true, code: code);
  }
  if (text.contains('code_invalid')) return ChatException('Ese código no es correcto.', code: 'code_invalid');
  if (text.contains('code_expired')) return ChatException('El código caducó: pídele otro al administrador.', code: 'code_expired');
  if (text.contains('code_locked')) return ChatException('Demasiados intentos con el código: pídele otro al administrador.', code: 'code_locked');
  if (text.contains('user_not_found')) return ChatException('Esa persona ya no está disponible.', code: 'user_not_found');
  if (text.contains('admin_only')) return ChatException('Solo el administrador puede hacer eso.', code: 'admin_only');
  if (text.contains('attachments_required') || text.contains('text_not_allowed')) {
    return ChatException('El Server solo admite archivos.', code: code);
  }
  if (text.contains('message_id_taken')) return ChatException('Ese mensaje ya existe en otra cuenta.', code: code);
  if (text.contains('unknown_track')) return ChatException('Esa canción ya no está en Supabase.', code: code);
  final status = int.tryParse(code);
  return ChatException(e.message, retryable: status != null && (status >= 500 || status == 408 || status == 429), code: code);
}

ChatException explainStorage(StorageException e) {
  final status = int.tryParse(e.statusCode ?? '');
  if (status == 413) return ChatException('El archivo es demasiado grande para Supabase.', code: '413');
  if (status == 400 || status == 403 || status == 404) {
    return ChatException('Supabase rechazó el archivo: ${e.message}', code: e.statusCode);
  }
  return ChatException(e.message, retryable: status == null || status >= 500 || status == 408 || status == 429, code: e.statusCode);
}

/// La bóveda de contraseñas sobre el mismo repositorio: `vault_meta` (la prueba de la contraseña maestra) y `vault_entries` (cada entrada, cifrada).
class _SupabasePasswords implements PasswordBackend {
  _SupabasePasswords(this._repo);

  final ChatRepository _repo;

  @override
  Future<VaultMeta?> loadMeta() async {
    final row = await _repo._guard(() => _repo._client.from('vault_meta').select('salt,kdf_iter,verifier,version').maybeSingle());
    return row == null ? null : VaultMeta.fromJson(Map<String, Object?>.from(row));
  }

  @override
  Future<void> createMeta(VaultMeta meta) async {
    await _repo._guard(() => _repo._client.from('vault_meta').insert(meta.toJson()));
  }

  @override
  Future<List<VaultEntryRow>> loadRows() async {
    final rows = await _repo._guard(
      () => _repo._client.from('vault_entries').select('id,payload,version,created_at,updated_at').isFilter('deleted_at', null).limit(2000),
    );
    return [for (final r in rows) VaultEntryRow.fromJson(Map<String, Object?>.from(r))];
  }

  @override
  Future<void> saveRow(VaultEntryRow row) => _repo._upsert('vault_entries', [row.toJson()], 'id');

  @override
  Future<void> deleteRow(String id, DateTime at) async {
    final iso = at.toUtc().toIso8601String();
    await _repo._guard(() => _repo._client.from('vault_entries').update({'deleted_at': iso, 'updated_at': iso}).eq('id', id));
  }
}

/// Lo que respondió la función `admin-users` (su código de error), en español.
ChatException explainAdminError(String? code, int status) {
  switch (code) {
    case 'invalid_username':
      return const ChatException('El nombre debe tener de 3 a 24 caracteres: minúsculas, números, punto, guion o guion bajo.', code: 'invalid_username');
    case 'invalid_password':
      return const ChatException('La contraseña debe tener al menos 6 caracteres.', code: 'invalid_password');
    case 'username_taken':
      return const ChatException('Ese nombre de usuario ya existe.', code: 'username_taken');
    case 'email_taken':
      return const ChatException('Ya hay una cuenta con ese correo.', code: 'email_taken');
    case 'invalid_email':
      return const ChatException('Ese correo no parece válido.', code: 'invalid_email');
    case 'not_admin':
      return const ChatException('Solo el administrador puede hacer eso.', code: 'not_admin');
    case 'unauthorized':
      return const ChatException('La sesión caducó: vuelve a entrar.', retryable: true, code: 'unauthorized');
    case 'cannot_change_self':
      return const ChatException('No puedes hacer eso con tu propia cuenta.', code: 'cannot_change_self');
    case 'user_not_found':
      return const ChatException('Esa cuenta ya no existe.', code: 'user_not_found');
  }
  if (status == 404) {
    return const ChatException('Falta desplegar la función admin-users en Supabase (ver Server/supabase/README.md).', code: 'function_missing');
  }
  return ChatException('No se pudo completar (${code ?? status}).', retryable: status >= 500, code: code);
}
