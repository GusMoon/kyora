import 'dart:async';

import 'package:flutter/services.dart';

/// Lo que va pasando mientras Kyra escucha un comando.
sealed class SpeechEvent {
  const SpeechEvent();
}

/// Lo fuerte que se oye la voz ahora (0 silencio → 1 fuerte).
class SpeechLevel extends SpeechEvent {
  const SpeechLevel(this.level);
  final double level;
}

/// Lo que va entendiendo, mientras se habla.
class SpeechPartial extends SpeechEvent {
  const SpeechPartial(this.text);
  final String text;
}

/// Lo que entendió al terminar: las alternativas, de la más probable a la menos.
class SpeechFinal extends SpeechEvent {
  const SpeechFinal(this.alternatives);
  final List<String> alternatives;
}

/// No se pudo escuchar: sin permiso del micrófono ([code] `permission`), nada entendido (`no_match`), sin reconocedor (`unavailable`)…
class SpeechError extends SpeechEvent {
  const SpeechError(this.code, {this.detail});
  final String code;

  /// Lo que dijo Android (el nombre del error del reconocedor, p. ej. `AUDIO`, `CLIENT`, `LANGUAGE_UNAVAILABLE`), para saber qué falló.
  final String? detail;
}

/// El reconocimiento de voz del teléfono (la parte de Android está en `KyraSpeech.kt`, canal `kyora/speech`) para los **comandos de voz**,
/// y el aviso de que se oyó «Kyra» (el servicio `KyraWakeService`). Los tests usan uno falso.
abstract class SpeechInput {
  /// Empieza a escuchar un comando: lo que va pasando, hasta que llega [SpeechFinal] o [SpeechError] (y la lista se cierra).
  Stream<SpeechEvent> listen();

  /// Deja de escuchar (si estaba escuchando).
  Future<void> stop();

  /// Kyra dice [text] con la voz elegida en Configuración → Voz.
  Future<void> say(String text);

  /// Cada vez que se oye «Kyra» (con la escucha siempre activa).
  Stream<void> get wakes;
}

class AndroidSpeechInput implements SpeechInput {
  static const _channel = MethodChannel('kyora/speech');
  static const _events = EventChannel('kyora/speech/events');

  late final Stream<Map<Object?, Object?>> _all = _events.receiveBroadcastStream().where((e) => e is Map).cast<Map<Object?, Object?>>().asBroadcastStream();

  @override
  Stream<SpeechEvent> listen() {
    late StreamController<SpeechEvent> out;
    StreamSubscription<Map<Object?, Object?>>? sub;
    out = StreamController<SpeechEvent>(
      onListen: () {
        sub = _all.listen((raw) {
          final event = _parse(raw);
          if (event == null) return;
          out.add(event);
          if (event is SpeechFinal || event is SpeechError) unawaited(out.close());
        });
        _channel.invokeMethod<bool>('start').then((ok) {
          if (ok != true && !out.isClosed) {
            out.add(const SpeechError('unavailable'));
            unawaited(out.close());
          }
        }, onError: (Object _) {
          if (!out.isClosed) {
            out.add(const SpeechError('unavailable'));
            unawaited(out.close());
          }
        });
      },
      onCancel: () async {
        await sub?.cancel();
      },
    );
    return out.stream;
  }

  static SpeechEvent? _parse(Map<Object?, Object?> raw) => switch (raw['type']) {
    'level' => SpeechLevel(((raw['value'] as num?) ?? 0).toDouble().clamp(0.0, 1.0)),
    'partial' => SpeechPartial(raw['text'] as String? ?? ''),
    'final' => SpeechFinal([for (final t in raw['alternatives'] as List<Object?>? ?? const []) if (t is String) t]),
    'error' => SpeechError(raw['code'] as String? ?? 'error', detail: raw['detail'] as String?),
    _ => null,
  };

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod<bool>('stop');
    } on PlatformException {
      // nada que parar
    } on MissingPluginException {
      // sin Android
    }
  }

  @override
  Future<void> say(String text) async {
    try {
      await const MethodChannel('kyora/voice').invokeMethod<bool>('say', {'text': text});
    } on PlatformException {
      // sin voz
    } on MissingPluginException {
      // sin Android
    }
  }

  @override
  Stream<void> get wakes => _all.where((e) => e['type'] == 'wake');
}

/// Un reconocimiento falso para las pruebas: [script] es lo que «pasa» al escuchar; [said] lo que Kyra dijo.
class FakeSpeechInput implements SpeechInput {
  FakeSpeechInput({this.script = const []});

  List<SpeechEvent> script;
  final List<String> said = [];
  int listens = 0;
  int stops = 0;
  final _wakes = StreamController<void>.broadcast();

  /// Simula que se oyó «Kyra».
  void wake() => _wakes.add(null);

  @override
  Stream<SpeechEvent> listen() {
    listens++;
    return Stream.fromIterable(script);
  }

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> say(String text) async => said.add(text);

  @override
  Stream<void> get wakes => _wakes.stream;
}
