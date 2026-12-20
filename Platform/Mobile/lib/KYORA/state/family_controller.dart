/// **Familia** (el lado del administrador del chat de HERA): quién ha escrito, la conversación abierta y contestar. Avisa en el
/// teléfono cuando alguien escribe y no lo estás viendo.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../data/chat_backend.dart';
import '../data/fs_vault.dart';
import '../data/hera_chat.dart';
import '../data/local_notifier.dart';

class FamilyController extends ChangeNotifier {
  FamilyController(this.backend, {this.notifier, this.downloadDir});

  final HeraChatBackend backend;
  final LocalNotifier? notifier;

  /// Dónde se guardan los archivos que se abren.
  final Future<String> Function()? downloadDir;

  static const notificationId = 7200;

  List<HeraThread> threads = const [];
  List<HeraMessage> messages = const [];
  String? openId;
  String? error;
  bool loading = false;
  bool sending = false;

  /// ¿Se está viendo la sección? (Entonces no se avisa de la conversación abierta.)
  bool visible = false;

  StreamSubscription<void>? _changes;
  Map<String, String> _lastSeen = const {};
  bool _loadedOnce = false;
  bool _refreshing = false;
  bool _again = false;
  bool _disposed = false;

  int get unread => threads.fold(0, (sum, t) => sum + t.unread);

  HeraThread? get open {
    for (final t in threads) {
      if (t.memberId == openId) return t;
    }
    return null;
  }

  bool isMine(HeraMessage m) => m.senderId == backend.userId;

  void start() {
    if (_changes != null || _disposed) return;
    _changes = backend.changes().listen((_) => unawaited(refresh()), onError: (Object _) {});
    unawaited(refresh());
  }

  Future<void> refresh() async {
    if (_refreshing) {
      _again = true;
      return;
    }
    _refreshing = true;
    loading = !_loadedOnce;
    _tell();
    try {
      final next = await backend.threads();
      if (_disposed) return;
      await _announce(next);
      threads = next;
      error = null;
      _loadedOnce = true;
      if (openId != null) await _loadOpen();
    } on ChatException catch (e) {
      error = e.message;
    } finally {
      _refreshing = false;
      loading = false;
      _tell();
    }
    if (_again && !_disposed) {
      _again = false;
      await refresh();
    }
  }

  /// Avisa de lo que llegó desde la última vez.
  Future<void> _announce(List<HeraThread> next) async {
    for (final thread in next) {
      final last = thread.last;
      if (last == null || last.senderId != thread.memberId || thread.unread == 0) continue;
      if (!_loadedOnce || _lastSeen[thread.memberId] == last.id) continue;
      if (visible && openId == thread.memberId) continue;
      await notifier?.showNow(id: notificationId, title: thread.username, body: last.preview);
    }
    _lastSeen = {for (final t in next) if (t.last != null) t.memberId: t.last!.id};
  }

  Future<void> _loadOpen() async {
    final member = openId!;
    final next = await backend.list(member);
    if (_disposed || openId != member) return;
    messages = next;
    if (visible && next.any((m) => m.senderId == member && m.readAt == null)) {
      await backend.markRead(member);
      threads = [for (final t in threads) t.memberId == member ? HeraThread(memberId: t.memberId, username: t.username, last: t.last, unread: 0) : t];
    }
  }

  /// Abre la conversación con esa persona.
  Future<void> select(String memberId) async {
    openId = memberId;
    messages = const [];
    _tell();
    try {
      await _loadOpen();
      error = null;
    } on ChatException catch (e) {
      error = e.message;
    }
    _tell();
  }

  void setVisible(bool value) {
    visible = value;
    if (value) unawaited(refresh());
  }

  /// Manda texto o un archivo a la conversación abierta. `false` si no salió (queda el motivo en [error]).
  Future<bool> send({String body = '', String? filePath}) async {
    final member = openId;
    final text = body.trim();
    if (member == null || sending || (text.isEmpty && filePath == null)) return false;
    sending = true;
    error = null;
    _tell();
    try {
      HeraUpload? upload;
      if (filePath != null) {
        final name = baseName(filePath.replaceAll('\\', '/'));
        final mime = mimeOfName(name);
        upload = HeraUpload(name: name, mime: mime.isEmpty ? 'application/octet-stream' : mime, bytes: await File(filePath).readAsBytes());
      }
      final sent = await backend.send(id: const Uuid().v4(), memberId: member, body: text, file: upload);
      if (openId == member) messages = [for (final m in messages) if (m.id != sent.id) m, sent];
      return true;
    } on ChatException catch (e) {
      error = e.message;
      return false;
    } on FileSystemException {
      error = 'No se pudo leer el archivo.';
      return false;
    } finally {
      sending = false;
      _tell();
      unawaited(refresh());
    }
  }

  Future<void> delete(HeraMessage message) async {
    try {
      await backend.delete(message);
      messages = [for (final m in messages) if (m.id != message.id) m];
    } on ChatException catch (e) {
      error = e.message;
    }
    _tell();
  }

  /// El archivo de un mensaje, ya en el teléfono (se baja la primera vez).
  Future<String> localFile(HeraMessage message) async {
    final folder = await downloadDir?.call();
    final path = message.filePath;
    if (folder == null || path == null) throw const ChatException('Ese mensaje no tiene archivo.');
    final file = File('$folder/${message.id}/${heraFileName(message.fileName ?? 'archivo')}');
    if (!await file.exists()) {
      final bytes = await backend.download(path);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
    }
    return file.path.replaceAll('\\', '/');
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_changes?.cancel());
    super.dispose();
  }
}
