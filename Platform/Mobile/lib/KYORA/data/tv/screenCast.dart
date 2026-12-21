/// Mostrar la pantalla del móvil en la tele (el «modo presentación»), de dos maneras:
///
/// 1. **Transmitir** (Miracast / Smart View): el panel del sistema de Android. Imagen fluida y con sonido; lo hace Android, no Kyora.
/// 2. **Espejo de Kyora** (de respaldo): Kyora captura la pantalla, la sirve por la Wi-Fi como vídeo MJPEG y la tele la abre en su
///    navegador. Sin sonido y con algo de retraso, pero no depende de que el sistema ofrezca Transmitir.
///
/// Todo lo nativo vive en el canal `kyora/tv` (`mainActivity.kt` y `mirrorService.kt`).
library;

import 'package:flutter/services.dart';

abstract class ScreenCast {
  /// Abre el panel de «Transmitir» del sistema. `false` si el teléfono no lo tiene.
  Future<bool> openCastPanel();

  /// Empieza el espejo de Kyora (pide el permiso de captura de pantalla). Devuelve la dirección que la tele debe abrir, o `null` si no
  /// se pudo (el usuario dijo que no, o no hay Wi-Fi).
  Future<String?> mirrorStart();

  Future<void> mirrorStop();

  /// ¿Está el espejo funcionando?
  Future<bool> mirroring();
}

/// Sin canal nativo (pruebas, otras plataformas).
class NoScreenCast implements ScreenCast {
  const NoScreenCast();

  @override
  Future<bool> openCastPanel() async => false;

  @override
  Future<String?> mirrorStart() async => null;

  @override
  Future<void> mirrorStop() async {}

  @override
  Future<bool> mirroring() async => false;
}

class ChannelScreenCast implements ScreenCast {
  const ChannelScreenCast();

  static const _channel = MethodChannel('kyora/tv');

  @override
  Future<bool> openCastPanel() async {
    try {
      return await _channel.invokeMethod<bool>('castSettings') ?? false;
    } on Object {
      return false;
    }
  }

  @override
  Future<String?> mirrorStart() async {
    try {
      return await _channel.invokeMethod<String>('mirrorStart');
    } on Object {
      return null;
    }
  }

  @override
  Future<void> mirrorStop() async {
    try {
      await _channel.invokeMethod<void>('mirrorStop');
    } on Object {
      // ya estaba parado
    }
  }

  @override
  Future<bool> mirroring() async {
    try {
      return await _channel.invokeMethod<bool>('mirrorState') ?? false;
    } on Object {
      return false;
    }
  }
}
