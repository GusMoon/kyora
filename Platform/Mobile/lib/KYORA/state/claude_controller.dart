import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/chat_backend.dart';
import '../data/data_usage.dart';
import '../data/local_notifier.dart';
import '../models/message.dart';

/// Un aviso de Claude Code: «‹proyecto› · terminó» (o «· pide permiso») y el último texto de Claude. Llegan por el mismo Server que los
/// archivos, en la conversación «Claude» (ver Platform/Desktop/kyora/chat/claude_notify.py, que los manda desde la PC).
class ClaudeNote {
  const ClaudeNote({required this.id, required this.project, required this.kind, required this.text, required this.at, this.createdAt});

  final String id;
  final String project;

  /// `done` (terminó), `permission` (pide permiso) u `other`.
  final String kind;
  final String text;
  final DateTime at;
  final DateTime? createdAt;

  String get title => switch (kind) {
    'done' => '$project · terminó',
    'permission' => '$project · pide permiso',
    _ => project,
  };

  /// Lee un mensaje de la conversación «Claude»: la primera línea es «proyecto · qué pasó»; lo demás, el texto.
  factory ClaudeNote.fromMessage(Message message) {
    final body = (message.body ?? '').trim();
    final split = body.indexOf('\n');
    final head = (split < 0 ? body : body.substring(0, split)).trim();
    final text = split < 0 ? '' : body.substring(split + 1).trim();
    final dot = head.lastIndexOf(' · ');
    final project = dot < 0 ? head : head.substring(0, dot);
    final what = dot < 0 ? '' : head.substring(dot + 3).toLowerCase();
    final kind = what.startsWith('termin') ? 'done' : what.contains('permiso') ? 'permission' : 'other';
    return ClaudeNote(id: message.id, project: project.isEmpty ? 'Claude Code' : project, kind: kind, text: text, at: message.sentAt, createdAt: message.createdAt);
  }
}

/// Lo que se recuerda entre aperturas: hasta qué aviso ya se vio (para no notificar dos veces) y si Mobile se queda escuchando.
abstract class ClaudeStore {
  Future<DateTime?> lastSeen();
  Future<void> setLastSeen(DateTime at);
  Future<bool> listening();
  Future<void> setListening(bool on);
}

class PrefsClaudeStore implements ClaudeStore {
  static const _seenKey = 'claude_last_seen';
  static const _listenKey = 'claude_listen';

  @override
  Future<DateTime?> lastSeen() async {
    final raw = (await SharedPreferences.getInstance()).getString(_seenKey);
    return raw == null ? null : DateTime.tryParse(raw)?.toUtc();
  }

  @override
  Future<void> setLastSeen(DateTime at) async => (await SharedPreferences.getInstance()).setString(_seenKey, at.toUtc().toIso8601String());

  @override
  Future<bool> listening() async => (await SharedPreferences.getInstance()).getBool(_listenKey) ?? true;

  @override
  Future<void> setListening(bool on) async => (await SharedPreferences.getInstance()).setBool(_listenKey, on);
}

class MemoryClaudeStore implements ClaudeStore {
  DateTime? seen;
  bool listen = true;

  @override
  Future<DateTime?> lastSeen() async => seen;

  @override
  Future<void> setLastSeen(DateTime at) async => seen = at;

  @override
  Future<bool> listening() async => listen;

  @override
  Future<void> setListening(bool on) async => listen = on;
}

/// Mantiene vivo el proceso de Mobile con un servicio en primer plano de Android (una notificación fija y discreta), para que los avisos
/// lleguen aunque Mobile esté en segundo plano. Lo real habla con `ListenService.kt`; las pruebas usan uno falso.
abstract class ListenService {
  Future<void> start();
  Future<void> stop();
}

class AndroidListenService implements ListenService {
  static const _channel = MethodChannel('kyora/listen');

  @override
  Future<void> start() async {
    try {
      await _channel.invokeMethod<void>('start');
    } on PlatformException catch (e) {
      debugPrint('No se pudo dejar a Mobile escuchando: ${e.message}');
    } on MissingPluginException {
      // fuera de Android
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on PlatformException catch (_) {
    } on MissingPluginException {
      // fuera de Android
    }
  }
}

/// Los avisos de Claude Code: los carga, escucha Realtime mientras haya sesión (vive toda la sesión, no solo con la pantalla abierta) y
/// lanza una notificación por cada aviso nuevo. Lo que ya estaba al entrar por primera vez no se notifica.
class ClaudeController extends ChangeNotifier {
  ClaudeController(this._backend, this._store, {LocalNotifier? notifier, ListenService? keepAlive, Duration settle = const Duration(milliseconds: 300), DataGate gate = DataGate.open})
      : _gate = gate, // ignore: prefer_initializing_formals
        _notifier = notifier, // ignore: prefer_initializing_formals
        _keepAlive = keepAlive, // ignore: prefer_initializing_formals
        _settle = settle; // ignore: prefer_initializing_formals

  static const conversationName = 'Claude';
  static const device = 'claude';
  static const notifIdBase = 0x3E000000;
  static const pageSize = 50;
  static const tapPayload = 'claude';

  /// Como mucho tantas notificaciones de golpe (tras mucho rato sin conexión no se llena la pantalla).
  static const maxBurst = 3;

  final DataGate _gate;
  final ChatBackend _backend;
  final ClaudeStore _store;
  final LocalNotifier? _notifier;
  final ListenService? _keepAlive;
  final Duration _settle;

  /// Del más nuevo al más antiguo.
  List<ClaudeNote> notes = const [];
  bool loading = false;
  bool connected = false;
  bool listening = true;
  String? error;

  String? _conversation;
  DateTime? _last; // el `created_at` más nuevo que se ha visto
  DateTime? _seen; // hasta dónde ya se notificó
  StreamSubscription<BackendSignal>? _sub;
  Timer? _catchUpTimer;
  bool _permissionAsked = false;
  bool _disposed = false;
  bool _started = false;

  /// Se conecta (una vez por sesión; otra llamada reintenta si falló).
  Future<void> start() async {
    if (_disposed) return;
    if (!_started) {
      _started = true;
      listening = await _store.listening();
      if (listening) unawaited(_keepAlive?.start());
    }
    if (!_gate.allows(DataUse.claude)) {
      error = DataGate.pausedText;
      loading = false;
      _tell();
      return;
    }
    loading = true;
    error = null;
    _tell();
    try {
      _conversation ??= await _backend.ensureConversation(name: conversationName);
      _seen = await _store.lastSeen();
      final first = await _backend.listMessages(_conversation!, limit: pageSize);
      final fresh = _merge(first);
      if (_seen == null) {
        // la primera vez: lo que ya había no se notifica
        await _markSeen(_last);
      } else {
        await _announce(fresh);
      }
      _listen();
    } on ChatException catch (e) {
      error = e.code == 'PGRST202' || e.message.contains('base de datos')
          ? 'Falta preparar Supabase para los avisos: ejecuta Server/supabase/claude.sql en el SQL Editor.'
          : e.message;
    } finally {
      loading = false;
      _tell();
    }
  }

  void _listen() {
    if (_sub != null || _conversation == null) return;
    _sub = _backend.signals(_conversation!).listen((signal) {
      switch (signal.kind) {
        case SignalKind.connected:
          connected = true;
          _later();
        case SignalKind.changed:
          _later();
        case SignalKind.deleted:
          final before = notes.length;
          notes = [for (final n in notes) if (n.id != signal.messageId) n];
          if (notes.length != before) _tell();
        case SignalKind.disconnected:
          connected = false;
          _tell();
      }
    });
  }

  /// Llegó algo (puede ser del Server de archivos: Realtime avisa de todo): se mira, juntando ráfagas.
  void _later() {
    _catchUpTimer?.cancel();
    _catchUpTimer = Timer(_settle, () => unawaited(catchUp()));
  }

  /// Trae lo que llegó después del último aviso visto y notifica lo nuevo.
  Future<void> catchUp() async {
    final conversation = _conversation;
    if (conversation == null || _disposed) return;
    if (!_gate.allows(DataUse.claude)) return;
    try {
      final rows = await _backend.listMessages(conversation, after: _last, limit: pageSize);
      await _announce(_merge(rows));
      error = null;
    } on ChatException catch (e) {
      error = e.message;
    }
    _tell();
  }

  /// Junta los mensajes con los que ya había; devuelve los avisos que no se conocían.
  List<ClaudeNote> _merge(List<Message> rows) {
    final known = {for (final n in notes) n.id};
    final fresh = <ClaudeNote>[];
    for (final message in rows) {
      final created = message.createdAt;
      if (created != null && (_last == null || created.isAfter(_last!))) _last = created;
      if (message.device != device || !message.hasText || known.contains(message.id)) continue;
      fresh.add(ClaudeNote.fromMessage(message));
    }
    if (fresh.isNotEmpty) {
      notes = [...fresh, ...notes]..sort((a, b) => b.at.compareTo(a.at));
      _tell();
    }
    return fresh;
  }

  Future<void> _announce(List<ClaudeNote> fresh) async {
    final seen = _seen;
    final unseen = [
      for (final n in fresh)
        if (seen == null || (n.createdAt ?? n.at).isAfter(seen)) n,
    ]..sort((a, b) => a.at.compareTo(b.at));
    if (unseen.isEmpty) return;
    final notifier = _notifier;
    if (notifier != null) {
      if (!_permissionAsked) {
        _permissionAsked = true;
        await notifier.ensurePermissions();
      }
      final shown = unseen.length > maxBurst ? unseen.sublist(unseen.length - maxBurst) : unseen;
      for (final note in shown) {
        try {
          await notifier.showNow(
            id: notifIdBase + (note.id.hashCode & 0xFFFF),
            title: note.title,
            body: note.text.isEmpty ? 'Toca para verlo' : _short(note.text),
            channel: NotifyChannel.claude,
            payload: tapPayload,
          );
        } catch (_) {
          // sin permiso o Android no quiso: se ve igual al abrir Mobile
        }
      }
    }
    await _markSeen(unseen.last.createdAt ?? unseen.last.at);
  }

  Future<void> _markSeen(DateTime? at) async {
    if (at == null) return;
    _seen = at;
    await _store.setLastSeen(at);
  }

  static String _short(String text) => text.length <= 600 ? text : '${text.substring(0, 600).trimRight()}…';

  /// Borra un aviso de la nube.
  Future<void> delete(String id) async {
    await _backend.deleteMessage(id);
    notes = [for (final n in notes) if (n.id != id) n];
    _tell();
  }

  /// Borra todos los avisos cargados.
  Future<void> deleteAll() async {
    for (final note in List.of(notes)) {
      await _backend.deleteMessage(note.id);
      notes = [for (final n in notes) if (n.id != note.id) n];
      _tell();
    }
  }

  /// Mobile se queda escuchando (servicio en primer plano) o no.
  Future<void> setListening(bool on) async {
    listening = on;
    await _store.setListening(on);
    await (on ? _keepAlive?.start() : _keepAlive?.stop());
    _tell();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _catchUpTimer?.cancel();
    unawaited(_sub?.cancel());
    unawaited(_keepAlive?.stop());
    super.dispose();
  }
}
