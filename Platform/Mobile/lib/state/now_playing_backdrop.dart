import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../util/cover_color.dart';
import '../util/cover_tint.dart';

import 'player_controller.dart';

/// Cómo se saca el color de una portada (en las pruebas, uno falso: leer una imagen de verdad lleva tiempo).
typedef CoverColorLookup = Future<Color?> Function(({String? file, String? url}) cover);

/// El color de una portada de verdad: se lee reducida y se toma su tono principal. `null` si no se puede leer o es casi gris.
Future<Color?> readCoverColor(({String? file, String? url}) cover) async {
  final image = coverImage(file: cover.file, url: cover.url);
  if (image == null) return null;
  return (await paletteOfImage(image))?.main;
}

/// La portada de lo que **está sonando**, para vestir con ella toda la app: mientras suena una canción **el acento del holograma** es el color de
/// su portada (lo calcula él mismo la primera vez); al pausar o parar vuelve el color original. El cambio es al instante (el tema no se anima),
/// para que no trabe. `source` y `accent` son `null` cuando no hay que cambiar nada.
class NowPlayingBackdrop extends ChangeNotifier {
  NowPlayingBackdrop({CoverColorLookup? lookup}) : _lookup = lookup ?? readCoverColor;

  final CoverColorLookup _lookup;

  /// Las portadas cuyo color ya se pidió (para no leerlas dos veces).
  final Set<String> _asked = {};

  PlayerController? _player;
  ({String? file, String? url})? _source;
  bool _disposed = false;

  /// La portada de lo que está puesto, o `null` si no hay nada (o lo que suena no tiene portada).
  ({String? file, String? url})? get source => _source;

  ValueListenable<Color?>? _tint;

  /// El color de la portada que suena (el acento de la app mientras suena), o `null` si no suena nada o la portada es casi gris.
  Color? get accent => _tint?.value;

  /// Se queda mirando a `player` (o a ninguno). No avisa a quien escucha en el acto: puede llamarse mientras se construye la pantalla.
  void attach(PlayerController? player) {
    if (identical(player, _player)) return;
    _player?.removeListener(_sync);
    _player = player;
    player?.addListener(_sync);
    scheduleMicrotask(_sync);
  }

  void _sync() {
    if (_disposed) return;
    final player = _player;
    final track = player?.current;
    ({String? file, String? url})? next;
    if (player != null && track != null && player.playing) {
      final file = player.coverFileOf(track);
      final url = track.coverUrl;
      if (file != null || url != null) next = (file: file, url: url);
    }
    final old = _source;
    if (old?.file == next?.file && old?.url == next?.url) return;
    _source = next;
    final key = next == null ? null : (next.file ?? next.url);
    _watchTint(key);
    if (next != null && key != null && CoverTints.of(key) == null && _asked.add(key)) unawaited(_learn(key, next));
    notifyListeners();
  }

  /// Lee el color de la portada y lo apunta (lo oye quien escuche esa portada, aquí también).
  Future<void> _learn(String key, ({String? file, String? url}) cover) async {
    Color? color;
    try {
      color = await _lookup(cover);
    } catch (_) {
      color = null;
    }
    if (_disposed || color == null) return;
    CoverTints.remember(key, color);
  }

  /// Escucha el color de la portada (se sabe cuando la portada termina de leerse).
  void _watchTint(String? key) {
    _tint?.removeListener(_tintChanged);
    _tint = key == null ? null : CoverTints.watch(key);
    _tint?.addListener(_tintChanged);
  }

  void _tintChanged() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _tint?.removeListener(_tintChanged);
    _tint = null;
    _player?.removeListener(_sync);
    _player = null;
    super.dispose();
  }
}
