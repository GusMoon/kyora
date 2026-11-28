import 'package:kyora_chat/data/local_notifier.dart';

/// Los avisos del teléfono de mentira: apunta los que se mostraron.
class FakeNotifier implements LocalNotifier {
  bool granted = true;
  int permissionAsks = 0;
  bool failShow = false;

  /// Los avisos mostrados: número → (título, texto).
  final Map<int, (String, String)> shown = {};

  @override
  Future<bool> ensurePermissions() async {
    permissionAsks++;
    return granted;
  }

  @override
  Future<void> showNow({required int id, required String title, required String body}) async {
    if (failShow) throw StateError('no se pudo');
    shown[id] = (title, body);
  }
}
