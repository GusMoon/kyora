/// Las páginas del mando de la televisión: **MANDO** (encender, flechas, volumen, canales, reproductor), **APPS**, **CANALES** (y entradas) y
/// **PRESENTAR** (la pantalla del móvil en la tele).
library;

import 'package:flutter/material.dart';

import '../../../data/tv/tv_device.dart';
import '../../../state/tv_controller.dart';
import '../../../theme.dart';
import '../../holo/holo.dart';
import '../../holo/holo_icons.dart';
import '../control_buttons.dart';
import '../tile_grid.dart';

/// El mando: a la izquierda lo de siempre (encender, silencio, inicio, atrás, menú, salir), en el centro la cruz de flechas con OK, a la
/// derecha los balancines de volumen y canal y, abajo, el reproductor.
class TvRemotePage extends StatelessWidget {
  const TvRemotePage({super.key, required this.control});

  final TvController control;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final snap = control.snapshot;
    final on = control.online;

    ControlTile tile(String id, String label, HoloGlyph glyph, VoidCallback onTap, {bool active = false, TileKind kind = TileKind.action, String sub = ''}) =>
        ControlTile(key: Key('tv-$id'), label: label, glyph: glyph, kind: kind, active: active, sub: sub, enabled: on, onTap: onTap);

    Widget pad(String id, IconData icon, TvButton button) => Expanded(
      child: ControlButton(key: Key('tv-$id'), label: '', icon: icon, repeat: true, enabled: on, onTap: () => control.button(button)),
    );

    Widget rocker(String id, String title, String value, VoidCallback up, VoidCallback down, {bool repeat = true}) => Expanded(
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: c.accent.withValues(alpha: 0.4)), color: c.accent.withValues(alpha: 0.04)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: ControlButton(key: Key('tv-$id-up'), label: '', icon: Icons.keyboard_arrow_up, repeat: repeat, enabled: on, onTap: up)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Column(
                children: [
                  Text(title, style: Holo.label(size: 8, color: c.dim, glow: false, spacing: 1.4)),
                  Text(value, key: Key('tv-$id-value'), style: Holo.label(size: 11, color: c.ink, glow: false, spacing: 1)),
                ],
              ),
            ),
            Expanded(child: ControlButton(key: Key('tv-$id-down'), label: '', icon: Icons.keyboard_arrow_down, repeat: repeat, enabled: on, onTap: down)),
          ],
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 5,
                child: TileGrid(
                  columns: 2,
                  rows: 3,
                  tiles: [
                    ControlTile(
                      key: const Key('tv-power'),
                      label: on ? 'Apagar' : 'Encender',
                      glyph: HoloGlyph.battery,
                      kind: TileKind.level,
                      active: control.waking,
                      sub: control.waking ? 'encendiendo' : '',
                      // encender sirve con la tele apagada: el único botón que no pide conexión
                      onTap: control.togglePower,
                    ),
                    tile('mute', 'Silencio', HoloGlyph.audio, control.toggleMute, active: snap.muted, sub: snap.muted ? 'activo' : ''),
                    tile('home', 'Inicio', HoloGlyph.home, () => control.button(TvButton.home)),
                    tile('back', 'Atrás', HoloGlyph.back, () => control.button(TvButton.back)),
                    tile('menu', 'Menú', HoloGlyph.list, () => control.button(TvButton.menu)),
                    // sin pestaña de canales, las entradas (HDMI) se abren desde aquí
                    if (control.features.channelList)
                      tile('quit', 'Salir', HoloGlyph.close, () => control.button(TvButton.exit))
                    else
                      tile('input', 'Entrada', HoloGlyph.video, () => control.switchInput('tv-input')),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 5,
                child: Column(
                  children: [
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [const Spacer(), pad('up', Icons.keyboard_arrow_up, TvButton.up), const Spacer()],
                      ),
                    ),
                    const SizedBox(height: 5),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          pad('left', Icons.keyboard_arrow_left, TvButton.left),
                          const SizedBox(width: 5),
                          Expanded(
                            child: ControlTile(key: const Key('tv-ok'), label: 'OK', kind: TileKind.level, enabled: on, onTap: () => control.button(TvButton.enter)),
                          ),
                          const SizedBox(width: 5),
                          pad('right', Icons.keyboard_arrow_right, TvButton.right),
                        ],
                      ),
                    ),
                    const SizedBox(height: 5),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [const Spacer(), pad('down', Icons.keyboard_arrow_down, TvButton.down), const Spacer()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 4,
                child: Row(
                  children: [
                    rocker('vol', 'VOL', snap.volume == null ? '–' : '${snap.volume}', control.volumeUp, control.volumeDown),
                    const SizedBox(width: 6),
                    rocker('ch', 'CANAL', '', control.channelUp, control.channelDown, repeat: false),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 36,
          child: Row(
            children: [
              for (final (id, icon, media) in [
                ('rew', Icons.fast_rewind, TvMedia.rewind),
                ('play', Icons.play_arrow, TvMedia.play),
                ('pause', Icons.pause, TvMedia.pause),
                ('stop', Icons.stop, TvMedia.stop),
                ('fwd', Icons.fast_forward, TvMedia.forward),
              ]) ...[
                Expanded(
                  child: ControlButton(key: Key('tv-$id'), label: '', icon: icon, enabled: on, onTap: () => control.media(media)),
                ),
                if (id != 'fwd') const SizedBox(width: 6),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Las apps de la tele (Netflix, YouTube, Spotify…). Tocar abre; mantener marca o quita la favorita (las favoritas salen primero).
class TvAppsPage extends StatelessWidget {
  const TvAppsPage({super.key, required this.control});

  final TvController control;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (!control.appsLoaded) {
      return Center(child: Text('Cargando las apps de la tele…', key: const Key('tv-apps-loading'), style: Holo.text(size: 12, color: c.dim)));
    }
    final apps = control.orderedApps;
    if (apps.isEmpty) {
      return Center(child: Text('La tele no dijo qué apps tiene.', key: const Key('tv-apps-empty'), style: Holo.text(size: 12, color: c.dim)));
    }
    return Column(
      children: [
        Expanded(
          child: TileGrid(
            columns: 5,
            rows: 3,
            tiles: [
              for (final app in apps)
                ControlTile(
                  key: Key('tv-app-${app.id}'),
                  label: app.name,
                  glyph: control.isFavorite(app.id) ? HoloGlyph.heartFull : HoloGlyph.apps,
                  kind: TileKind.app,
                  active: control.snapshot.appId == app.id,
                  sub: control.snapshot.appId == app.id ? 'ahora' : '',
                  onTap: () => control.launch(app.id),
                  onLongPress: () => control.toggleFavorite(app.id),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text('Toca para abrir · mantén para marcar favorita', style: Holo.text(size: 10, color: c.dim)),
      ],
    );
  }
}

/// Las entradas (HDMI…) y la lista de canales de la tele.
class TvChannelsPage extends StatelessWidget {
  const TvChannelsPage({super.key, required this.control});

  final TvController control;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final inputs = control.inputs;
    final channels = control.channels;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (inputs.isNotEmpty) ...[
          SizedBox(
            height: 58,
            child: TileGrid(
              columns: inputs.length.clamp(1, 5),
              rows: 1,
              tiles: [
                for (final input in inputs)
                  ControlTile(key: Key('tv-input-${input.id}'), label: input.label, glyph: HoloGlyph.video, kind: TileKind.level, onTap: () => control.switchInput(input.id)),
              ],
            ),
          ),
          const SizedBox(height: 6),
        ],
        Expanded(
          child: !control.channelsLoaded
              ? Center(child: Text('Leyendo los canales…', key: const Key('tv-channels-loading'), style: Holo.text(size: 12, color: c.dim)))
              : channels.isEmpty
              ? Center(
                  child: Text(
                    'Esta tele no tiene lista de canales (usa las apps o las entradas).',
                    key: const Key('tv-channels-empty'),
                    textAlign: TextAlign.center,
                    style: Holo.text(size: 12, color: c.dim),
                  ),
                )
              : TileGrid(
                  columns: 5,
                  rows: inputs.isEmpty ? 3 : 2,
                  tiles: [
                    for (final ch in channels)
                      ControlTile(key: Key('tv-channel-${ch.id}'), label: ch.name, sub: ch.number, glyph: HoloGlyph.video, kind: TileKind.window, onTap: () => control.openChannel(ch.id)),
                  ],
                ),
        ),
      ],
    );
  }
}

/// El modo presentación: la pantalla del móvil en la tele. Dos maneras (ver `screen_cast.dart`); el mando sigue a la mano.
class TvPresentPage extends StatelessWidget {
  const TvPresentPage({super.key, required this.control, required this.mirroring, required this.status, required this.onCast, required this.onMirror});

  final TvController control;
  final bool mirroring;

  /// Lo último que hay que decir (cómo seguir, qué falló).
  final String status;
  final VoidCallback onCast, onMirror;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: _Choice(
                  key: const Key('tv-cast'),
                  title: 'TRANSMITIR',
                  tag: 'RECOMENDADO',
                  text: 'Usa el «Transmitir» de Android (Smart View / Miracast): imagen fluida y con sonido. La tele abre su pantalla compartida y tú eliges la tele en la lista del móvil.',
                  glyph: HoloGlyph.share,
                  enabled: control.online,
                  onTap: onCast,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Choice(
                  key: const Key('tv-mirror'),
                  title: mirroring ? 'DETENER ESPEJO' : 'ESPEJO KYORA',
                  tag: mirroring ? 'PRESENTANDO' : 'RESPALDO',
                  text: 'Kyora captura la pantalla y la tele la abre en su navegador. Sin sonido y con un poco de retraso; sirve cuando Transmitir no aparece.',
                  glyph: mirroring ? HoloGlyph.pause : HoloGlyph.play,
                  active: mirroring,
                  enabled: control.online,
                  onTap: onMirror,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 28,
          child: Center(
            child: Text(
              status.isNotEmpty ? status : (mirroring ? 'La tele muestra lo que ves en el móvil. Sigue manejándola desde MANDO.' : 'Elige cómo mostrar el móvil en la tele.'),
              key: const Key('tv-present-status'),
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: Holo.text(size: 11, color: mirroring ? c.accent : c.dim),
            ),
          ),
        ),
      ],
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({super.key, required this.title, required this.tag, required this.text, required this.glyph, required this.onTap, this.active = false, this.enabled = true});

  final String title, tag, text;
  final HoloGlyph glyph;
  final bool active, enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: c.accent.withValues(alpha: active ? 0.2 : 0.06),
          border: Border.all(color: c.accent.withValues(alpha: enabled ? (active ? 0.95 : 0.55) : 0.2)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            HoloIcon(glyph, size: 30, color: enabled ? c.ink : c.dim, glow: false),
            const SizedBox(height: 6),
            Text(title, style: Holo.label(size: 12, color: enabled ? c.ink : c.dim, glow: false, spacing: 1.8)),
            const SizedBox(height: 2),
            Text(tag, style: Holo.label(size: 8, color: active ? c.accent : c.dim, glow: false, spacing: 1.4)),
            const SizedBox(height: 6),
            Flexible(child: Text(text, textAlign: TextAlign.center, maxLines: 5, overflow: TextOverflow.ellipsis, style: Holo.text(size: 10.5, color: c.dim, height: 1.25))),
          ],
        ),
      ),
    );
  }
}

/// La app de delante, corta, para el centro del dial.
String appCaption(String appId) {
  if (appId.isEmpty) return '';
  final parts = appId.split('.');
  final last = parts.length > 1 ? parts[parts.length - 1] : appId;
  return (last.length > 12 ? last.substring(0, 12) : last);
}
