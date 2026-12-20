import 'dart:async';

import 'package:flutter/services.dart';

/// Lo que va pasando mientras se dicta un prompt.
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

  /// La más probable.
  String get text => alternatives.firstOrNull ?? '';
}

/// No se pudo escuchar: sin permiso del micrófono (`permission`), nada entendido (`no_match`), sin red (`network`), sin reconocedor
/// (`unavailable`)…
class SpeechError extends SpeechEvent {
  const SpeechError(this.code, {this.detail});
  final String code;

  /// Lo que dijo Android (el nombre del error del reconocedor), para saber qué falló.
  final String? detail;

  /// Para decírselo a la persona.
  String get message => switch (code) {
    'permission' => 'Falta el permiso del micrófono: actívalo en los ajustes de la app.',
    'no_match' => 'No te entendí: prueba otra vez.',
    'network' => 'No hay conexión para reconocer la voz.',
    'unavailable' => 'Este teléfono no tiene reconocimiento de voz.',
    'offline_missing' => 'Sin internet y sin el español sin conexión: se está descargando (o descárgalo en Ajustes › Idioma › Reconocimiento de voz) e inténtalo de nuevo.',
    _ => 'No se pudo escuchar${detail == null ? '' : ' ($detail)'}.',
  };
}

/// El reconocimiento de voz del teléfono (la parte de Android está en `SpeechChannel.kt`, canal `kyora/speech`) para dictar prompts. No guarda
/// el audio: solo se queda con el texto. Los tests usan uno falso.
abstract class SpeechInput {
  /// ¿Tiene el teléfono un reconocedor de voz?
  Future<bool> isAvailable();

  /// Empieza a escuchar: lo que va pasando, hasta que llega [SpeechFinal] o [SpeechError] (y la lista se cierra). Con `offline`, prefiere
  /// el reconocimiento sin internet (los comandos de voz); si el teléfono no lo tiene, escucha normal.
  Stream<SpeechEvent> listen({bool offline = false});

  /// Deja de escuchar (si estaba escuchando).
  Future<void> stop();
}

class AndroidSpeechInput implements SpeechInput {
  static const _channel = MethodChannel('kyora/speech');
  static const _events = EventChannel('kyora/speech/events');

  late final Stream<Map<Object?, Object?>> _all = _events.receiveBroadcastStream().where((e) => e is Map).cast<Map<Object?, Object?>>().asBroadcastStream();

  @override
  Future<bool> isAvailable() async {
    try {
      return (await _channel.invokeMethod<bool>('isAvailable')) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Stream<SpeechEvent> listen({bool offline = false}) {
    late StreamController<SpeechEvent> out;
    StreamSubscription<Map<Object?, Object?>>? sub;
    void fail() {
      if (out.isClosed) return;
      out.add(const SpeechError('unavailable'));
      unawaited(out.close());
    }

    out = StreamController<SpeechEvent>(
      onListen: () {
        sub = _all.listen((raw) {
          final event = _parse(raw);
          if (event == null) return;
          out.add(event);
          if (event is SpeechFinal || event is SpeechError) unawaited(out.close());
        });
        _channel.invokeMethod<bool>('start', {'offline': offline}).then((ok) {
          if (ok != true) fail();
        }, onError: (Object _) => fail());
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
}

/// Un reconocimiento falso para las pruebas: [script] es lo que «pasa» al escuchar.
class FakeSpeechInput implements SpeechInput {
  FakeSpeechInput({this.script = const [], this.available = true});

  List<SpeechEvent> script;
  bool available;
  int listens = 0;
  int stops = 0;

  @override
  Future<bool> isAvailable() async => available;

  /// Si la última escucha pidió el reconocimiento sin internet.
  bool lastOffline = false;

  @override
  Stream<SpeechEvent> listen({bool offline = false}) {
    listens++;
    lastOffline = offline;
    return Stream.fromIterable(script);
  }

  @override
  Future<void> stop() async => stops++;
}
