import 'dart:async';

import 'package:kyora_mobile/KYORA/data/local_notifier.dart';

/// Los avisos del teléfono de mentira: apunta los que se mostraron.
class FakeNotifier implements LocalNotifier {
  bool granted = true;
  int permissionAsks = 0;
  bool failShow = false;

  /// Los avisos mostrados: número → (título, texto).
  final Map<int, (String, String)> shown = {};

  /// El canal y el `payload` de cada aviso mostrado.
  final Map<int, (NotifyChannel, String?)> details = {};

  final tapped = StreamController<String>.broadcast();

  @override
  Stream<String> get taps => tapped.stream;

  @override
  Future<bool> ensurePermissions() async {
    permissionAsks++;
    return granted;
  }

  @override
  Future<void> showNow({required int id, required String title, required String body, NotifyChannel channel = NotifyChannel.server, String? payload}) async {
    if (failShow) throw StateError('no se pudo');
    shown[id] = (title, body);
    details[id] = (channel, payload);
  }
}
