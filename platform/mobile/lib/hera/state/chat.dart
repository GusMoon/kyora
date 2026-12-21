/// El chat de HERA: un solo hilo, con el administrador. Lo recibido se guarda en el teléfono (se lee sin conexión) y lo que se escribe
/// sin red espera en una cola que sale sola cuando vuelve.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../kyora/data/chatBackend.dart';
import '../../kyora/data/fsVault.dart';
import '../../kyora/data/heraChat.dart';
import '../../kyora/data/localNotifier.dart';
import '../data/store.dart';
import 'settings.dart';

/// Un mensaje que aún no salió del teléfono.
class PendingMessage {
  const PendingMessage({required this.id, required this.body, required this.createdAt, this.filePath, this.failure});

  final String id;
  final String body;
  final DateTime createdAt;

  /// El archivo que se manda (ruta en el teléfono).
  final String? filePath;

  /// Por qué no se pudo mandar (un fallo que no se arregla reintentando).
  final String? failure;

  String? get fileName => filePath == null ? null : baseName(filePath!.replaceAll('\\', '/'));

  PendingMessage failed(String why) => PendingMessage(id: id, body: body, createdAt: createdAt, filePath: filePath, failure: why);

  PendingMessage retried() => PendingMessage(id: id, body: body, createdAt: createdAt, filePath: filePath);

  Map<String, Object?> toJson() => {'id': id, 'body': body, 'at': createdAt.toIso8601String(), 'file': filePath, 'failure': failure};

  factory PendingMessage.fromJson(Map<String, Object?> json) => PendingMessage(
    id: json['id'] as String,
    body: (json['body'] as String?) ?? '',
    createdAt: DateTime.parse(json['at'] as String),
    filePath: json['file'] as String?,
    failure: json['failure'] as String?,
  );
}

class HeraChat extends ChangeNotifier {
  HeraChat({
    required this.backend,
    required this.store,
    required this.settings,
    required this.network,
    this.notifier,
    this.downloadDir,
    this.retryEvery = const Duration(seconds: 15),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    network.addListener(_networkChanged);
  }

  final HeraChatBackend backend;
  final HeraStore store;
  final HeraSettings settings;
  final HeraNetwork network;
  final LocalNotifier? notifier;

  /// Dónde se guardan los archivos que se abren (sin esto no se pueden abrir).
  final Future<String> Function()? downloadDir;
  final Duration retryEvery;
  final DateTime Function() _now;

  static const notificationId = 7100;
  static const tapPayload = 'hera-chat';

  List<HeraMessage> messages = const [];
  List<PendingMessage> pending = const [];
  String? error;
  bool loading = false;

  /// ¿Se está viendo la conversación? (Entonces no se avisa y se marca leído.)
  bool _visible = false;
  StreamSubscription<void>? _changes;
  Timer? _retry;
  bool _refreshing = false;
  bool _refreshAgain = false;
  bool _flushing = false;
  bool _disposed = false;
  bool _started = false;

  /// Mi hilo: el de la cuenta de este teléfono.
  String? get memberId => backend.userId ?? settings.userId;

  bool isMine(HeraMessage m) => m.senderId == memberId;

  int get unread => messages.where((m) => !isMine(m) && m.readAt == null).length;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    messages = _decode('chat.messages', HeraMessage.fromJson);
    pending = _decode('chat.outbox', PendingMessage.fromJson);
    _tell();
    await _connect();
  }

  /// Entró una cuenta (puede que después de usar HERA sin ella): carga su hilo y se conecta.
  Future<void> enter() async {
    _started = false;
    await _changes?.cancel();
    _changes = null;
    await start();
  }

  /// Salió la cuenta: su hilo ya no queda en memoria.
  Future<void> leave() async {
    _started = false;
    _retry?.cancel();
    await _changes?.cancel();
    _changes = null;
    messages = const [];
    pending = const [];
    error = null;
    _tell();
  }

  List<T> _decode<T>(String key, T Function(Map<String, Object?>) read) {
    final raw = store.get(key);
    if (raw == null) return [];
    try {
      return [for (final item in jsonDecode(raw) as List) read(Map<String, Object?>.from(item as Map))];
    } on Object {
      return [];
    }
  }

  Future<void> _saveMessages() => store.set('chat.messages', jsonEncode([for (final m in messages) m.toJson()]));
  Future<void> _saveOutbox() => store.set('chat.outbox', jsonEncode([for (final p in pending) p.toJson()]));

  void _networkChanged() {
    if (!_started) return;
    if (network.serverAllowed) {
      unawaited(_connect());
    } else {
      unawaited(_changes?.cancel());
      _changes = null;
    }
    _tell();
  }

  Future<void> _connect() async {
    if (_disposed || !network.serverAllowed || backend.userId == null) return;
    _changes ??= backend.changes().listen((_) => unawaited(refresh()), onError: (Object _) {});
    await refresh();
    await flush();
  }

  /// Pide el hilo al servidor. Lo nuevo de la otra persona se avisa.
  Future<void> refresh() async {
    final member = memberId;
    if (member == null || !network.serverAllowed) return;
    if (_refreshing) {
      _refreshAgain = true;
      return;
    }
    _refreshing = true;
    loading = messages.isEmpty;
    _tell();
    try {
      final next = await backend.list(member);
      if (_disposed) return;
      final known = {for (final m in messages) m.id};
      final fresh = [for (final m in next) if (!known.contains(m.id) && m.senderId != member && m.readAt == null) m];
      messages = next;
      error = null;
      await _saveMessages();
      if (_visible) {
        await markRead();
      } else if (fresh.isNotEmpty && settings.chatAlerts) {
        await notifier?.showNow(id: notificationId, title: settings.adminName, body: fresh.length == 1 ? fresh.first.preview : '${fresh.length} mensajes nuevos', payload: tapPayload);
      }
    } on ChatException catch (e) {
      error = e.message;
    } finally {
      _refreshing = false;
      loading = false;
      _tell();
    }
    if (_refreshAgain) {
      _refreshAgain = false;
      await refresh();
    }
  }

  /// Se ve (o se deja de ver) la conversación.
  Future<void> setVisible(bool value) async {
    _visible = value;
    if (value) await markRead();
  }

  Future<void> markRead() async {
    final member = memberId;
    if (member == null || unread == 0 || !network.serverAllowed) return;
    try {
      await backend.markRead(member);
    } on ChatException {
      return; // se intentará la próxima vez
    }
    final at = _now();
    messages = [for (final m in messages) !isMine(m) && m.readAt == null ? m.copyWith(readAt: at) : m];
    await _saveMessages();
    _tell();
  }

  /// Escribe un mensaje (con o sin archivo). Sale en seguida o queda en espera.
  Future<void> send(String body, {String? filePath}) async {
    final text = body.trim();
    if (text.isEmpty && filePath == null) return;
    final clipped = text.length > 4000 ? text.substring(0, 4000) : text;
    pending = [...pending, PendingMessage(id: const Uuid().v4(), body: clipped, createdAt: _now(), filePath: filePath)];
    await _saveOutbox();
    _tell();
    await flush();
  }

  Future<void> retry(String id) async {
    pending = [for (final p in pending) p.id == id ? p.retried() : p];
    await _saveOutbox();
    _tell();
    await flush();
  }

  Future<void> discard(String id) async {
    pending = [for (final p in pending) if (p.id != id) p];
    await _saveOutbox();
    _tell();
  }

  /// Manda lo que está en espera, en orden.
  Future<void> flush() async {
    if (_flushing || _disposed) return;
    _flushing = true;
    try {
      while (network.serverAllowed && backend.userId != null) {
        final next = pending.where((p) => p.failure == null).firstOrNull;
        if (next == null) break;
        try {
          HeraUpload? upload;
          final path = next.filePath;
          if (path != null) {
            final Uint8List bytes;
            try {
              bytes = await File(path).readAsBytes();
            } on FileSystemException {
              throw const ChatException('El archivo ya no está en el teléfono.');
            }
            final name = next.fileName!;
            upload = HeraUpload(name: name, mime: mimeOfName(name).isEmpty ? 'application/octet-stream' : mimeOfName(name), bytes: bytes);
          }
          final sent = await backend.send(id: next.id, memberId: memberId!, body: next.body, file: upload);
          pending = [for (final p in pending) if (p.id != next.id) p];
          messages = [for (final m in messages) if (m.id != sent.id) m, sent];
          await _saveOutbox();
          await _saveMessages();
          _tell();
        } on ChatException catch (e) {
          if (e.retryable) break;
          pending = [for (final p in pending) p.id == next.id ? p.failed(e.message) : p];
          await _saveOutbox();
          _tell();
        }
      }
    } finally {
      _flushing = false;
      _schedule();
    }
  }

  void _schedule() {
    _retry?.cancel();
    if (_disposed || !pending.any((p) => p.failure == null) || !network.serverAllowed) return;
    _retry = Timer(retryEvery, () => unawaited(flush()));
  }

  Future<void> delete(HeraMessage message) async {
    try {
      await backend.delete(message);
    } on ChatException catch (e) {
      error = e.message;
      _tell();
      return;
    }
    messages = [for (final m in messages) if (m.id != message.id) m];
    await _saveMessages();
    _tell();
  }

  /// El archivo de un mensaje, ya en el teléfono (se baja la primera vez).
  Future<String> localFile(HeraMessage message) async {
    final folder = await downloadDir?.call();
    final path = message.filePath;
    if (folder == null || path == null) throw const ChatException('Ese mensaje no tiene archivo.');
    final dir = Directory('$folder/${message.id}');
    final file = File('${dir.path}/${heraFileName(message.fileName ?? 'archivo')}');
    if (await file.exists()) return file.path.replaceAll('\\', '/');
    if (!network.serverAllowed) throw const ChatException('Sin conexión: este archivo aún no está en el teléfono.');
    final bytes = await backend.download(path);
    await dir.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    return file.path.replaceAll('\\', '/');
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    unawaited(_changes?.cancel());
    network.removeListener(_networkChanged);
    super.dispose();
  }
}
