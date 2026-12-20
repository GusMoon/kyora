import 'dart:async';

import 'package:flutter/widgets.dart';

import '../data/speech_input.dart';

/// El dictado de un campo de texto (el Chat y Notes lo comparten): lo que se oye se **añade al final** de lo que ya hay, primero en parcial y
/// luego fijo. No envía ni guarda nada: avisa con [onChange] (`text`: cambió el texto del campo) y quien lo usa decide.
class Dictation {
  Dictation(this.speech, {required this.onChange, required this.onMessage});

  final SpeechInput speech;

  /// Cambió si se está escuchando o el texto del campo (`text`).
  final void Function({required bool text}) onChange;

  /// Algo que decirle a la persona (sin reconocedor de voz, sin permiso, nada entendido…).
  final void Function(String message) onMessage;

  bool listening = false;
  StreamSubscription<SpeechEvent>? _sub;
  bool _disposed = false;

  /// Empieza a dictar en [target] o, si ya escuchaba, para. Al parar, lo que ya se oyó se queda en el campo y el botón se apaga en el acto
  /// (Android, al cancelar, ya no avisa de nada: no se espera a que lo haga).
  Future<void> toggle(TextEditingController target) async {
    if (listening) {
      listening = false;
      final sub = _sub;
      _sub = null;
      onChange(text: false);
      await sub?.cancel();
      await speech.stop();
      return;
    }
    if (!await speech.isAvailable()) {
      if (!_disposed) onMessage('Este teléfono no tiene reconocimiento de voz.');
      return;
    }
    if (_disposed) return;
    final base = target.text.trimRight();
    String joined(String heard) => [if (base.isNotEmpty) base, if (heard.isNotEmpty) heard].join(' ');
    void put(String text) {
      target.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
      onChange(text: true);
    }

    listening = true;
    onChange(text: false);
    await _sub?.cancel();
    _sub = speech.listen().listen(
      (event) {
        if (_disposed) return;
        switch (event) {
          case SpeechPartial(:final text):
            put(joined(text));
          case SpeechFinal(:final text):
            listening = false;
            put(joined(text));
          case SpeechError(:final message):
            listening = false;
            onChange(text: false);
            onMessage(message);
          case SpeechLevel():
            break;
        }
      },
      onDone: () {
        if (_disposed || !listening) return;
        listening = false;
        onChange(text: false);
      },
    );
  }

  void dispose() {
    _disposed = true;
    unawaited(_sub?.cancel());
    unawaited(speech.stop());
  }
}
