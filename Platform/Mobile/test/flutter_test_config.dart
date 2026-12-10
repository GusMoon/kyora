import 'dart:async';

import 'package:kyora_mobile/ui/home/holo_tree.dart';
import 'package:kyora_mobile/ui/widgets/hack_text.dart';

/// Para toda la suite: los textos salen enteros (sin el efecto de escritura), así las pruebas leen el texto final. Las pruebas del efecto lo
/// encienden en su propio grupo. El árbol del inicio no gira solo (algo que no para nunca no deja «asentarse» a la pantalla); sus pruebas lo
/// encienden a mano.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  HackText.enabled = false;
  HomeTree.autoSpin = false;
  await testMain();
}
