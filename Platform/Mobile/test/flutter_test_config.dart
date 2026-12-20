import 'dart:async';

import 'package:kyora_mobile/KYORA/ui/widgets/hack_text.dart';

/// Para toda la suite: los textos salen enteros (sin el efecto de escritura), así las pruebas leen el texto final. Las pruebas del efecto lo
/// encienden en su propio grupo.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  HackText.enabled = false;
  await testMain();
}
