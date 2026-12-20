import 'dart:async';

import 'package:flutter/material.dart';

import '../../state/player_controller.dart';
import '../../theme.dart';
import '../../util/format.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';

/// Lo que suena, **en la barra de arriba** (junto a los iconos del teléfono): el título y el artista, el botón de reproducir/pausar y el de
/// **detener** (para la música, vacía la cola y la ficha desaparece). Tocar el título abre Music. No ocupa nada sin canción cargada.
class TopBarPlayer extends StatelessWidget {
  const TopBarPlayer({super.key, required this.player, required this.onOpen});

  final PlayerController player;
  final VoidCallback onOpen;

  static const width = 236.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final track = player.current;
        if (track == null) return const SizedBox.shrink();
        final named = splitArtistTitle(track.title);
        return SizedBox(
          key: const Key('top-player'),
          width: width,
          height: 30,
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  key: const Key('top-player-open'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onOpen,
                  child: Row(
                    children: [
                      HoloIcon(HoloGlyph.music, size: 14, color: c.accent, glow: false),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(named.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 11.5, weight: FontWeight.w600)),
                            Text(
                              (named.artist ?? track.playlist ?? 'Kyora').toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Holo.label(size: 8, color: c.dim, spacing: 1.2, glow: false),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              GestureDetector(
                key: const Key('top-player-toggle'),
                behavior: HitTestBehavior.opaque,
                onTap: () => unawaited(player.toggle()),
                child: SizedBox(
                  width: 34,
                  height: 30,
                  child: Center(child: HoloIcon(player.playing ? HoloGlyph.pause : HoloGlyph.play, size: 16, color: Holo.ink, glow: false)),
                ),
              ),
              GestureDetector(
                key: const Key('top-player-stop'),
                behavior: HitTestBehavior.opaque,
                onTap: () => unawaited(player.stop()),
                child: SizedBox(
                  width: 30,
                  height: 30,
                  child: Center(
                    child: Container(
                      width: 11,
                      height: 11,
                      decoration: BoxDecoration(color: Holo.ink, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
