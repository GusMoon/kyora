import 'package:flutter/services.dart';

/// La voz con la que Kyora contesta los comandos de voz: el TextToSpeech de Android en español (`KyoraTts.kt`, canal `kyora/tts`). Las
/// pruebas usan una de mentira.
abstract class Speaker {
  /// Dice [text] (corta lo que estuviera diciendo). `false` si el teléfono no puede hablar.
  Future<bool> speak(String text);

  Future<void> stop();
}

class AndroidSpeaker implements Speaker {
  static const _channel = MethodChannel('kyora/tts');

  @override
  Future<bool> speak(String text) async {
    try {
      return (await _channel.invokeMethod<bool>('speak', {'text': text})) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod<bool>('stop');
    } on PlatformException {
      // nada que callar
    } on MissingPluginException {
      // sin Android
    }
  }
}

class FakeSpeaker implements Speaker {
  final List<String> said = [];
  int stops = 0;

  @override
  Future<bool> speak(String text) async {
    said.add(text);
    return true;
  }

  @override
  Future<void> stop() async => stops++;
}
