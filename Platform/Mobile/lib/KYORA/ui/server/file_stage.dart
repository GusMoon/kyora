import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../data/fs_vault.dart';
import '../../data/vault_source.dart';
import '../../theme.dart';
import '../../util/format.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';
import 'file_navigator.dart';

/// Cómo se crea el reproductor de un vídeo o un audio del centro, desde su dirección (una ruta, un `content://` o un enlace del servidor).
/// En las pruebas, uno falso: el real necesita el plugin de Android.
typedef MediaFactory = VideoPlayerController Function(String where);

VideoPlayerController realMedia(String where) {
  if (where.startsWith('http://') || where.startsWith('https://')) return VideoPlayerController.networkUrl(Uri.parse(where));
  if (isFsPath(where)) return VideoPlayerController.file(File(where));
  return VideoPlayerController.contentUri(Uri.parse(where));
}

/// Lo que se puede ver en el centro de un archivo.
enum StageKind { image, pdf, text, video, audio, none }

/// Qué vista le toca a un archivo por su nombre, su tipo y lo que pesa (los textos muy grandes y lo demás se abren con otra app).
StageKind stageKindOf({required String name, required String mime, required int size}) {
  final e = VaultEntry(uri: '', name: name, isDir: false, mime: mime, size: size);
  if (e.canShow) return StageKind.image;
  if (e.extension == 'pdf' || mime == 'application/pdf') return StageKind.pdf;
  if (e.isVideo) return StageKind.video;
  if (e.isAudio) return StageKind.audio;
  if (e.isText) return StageKind.text;
  return StageKind.none;
}

/// El marco de lo que se ve en el centro: arriba el icono, el nombre, sus botones y cerrar; debajo, la vista.
class FileStage extends StatelessWidget {
  const FileStage({super.key, required this.title, required this.glyph, required this.child, required this.onClose, this.label, this.actions = const []});

  final String title;
  final HoloGlyph glyph;

  /// «INFO», «PDF»… (lo que se está viendo), en la etiqueta de arriba.
  final String? label;
  final Widget child;
  final VoidCallback onClose;

  /// Botones de arriba (pantalla completa, abrir con otra app…).
  final List<NavAction> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // un fondo oscuro debajo: el modelo del centro no se transparenta a través de lo que se ve
    return DecoratedBox(
      decoration: BoxDecoration(color: Holo.deep.withValues(alpha: 0.86), borderRadius: BorderRadius.circular(14)),
      child: HoloPanel(
      key: const Key('file-stage'),
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 8),
      fill: 0.6,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 30,
            child: Row(
              children: [
                HoloIcon(glyph, size: 15, glow: false),
                const SizedBox(width: 8),
                if (label != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(border: Border.all(color: c.accent), borderRadius: BorderRadius.circular(4)),
                    child: Text(label!, style: Holo.label(size: 8.5, color: c.accent, glow: false)),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(child: Text(title, key: const Key('stage-title'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 13.5, weight: FontWeight.w700, color: c.ink))),
                for (final a in actions)
                  HoloIconButton(key: Key('stage-${a.label}'), size: 28, icon: HoloIcon(a.glyph, size: 13, color: a.danger ? c.warn : c.ink, glow: false), onTap: a.onTap, tooltip: a.label),
                HoloIconButton(key: const Key('stage-close'), size: 28, icon: HoloIcon(HoloGlyph.close, size: 13, color: c.ink, glow: false), onTap: onClose, tooltip: 'Cerrar'),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(8), child: child)),
        ],
      ),
      ),
    );
  }
}

/// Mientras se lee, «LEYENDO…»; si falla, el motivo.
Widget _waiting(BuildContext context, AsyncSnapshot<Object?> snap, String failed) {
  final c = context.colors;
  if (snap.hasError) {
    final error = snap.error;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(error is VaultException ? error.message : failed, key: const Key('stage-error'), textAlign: TextAlign.center, style: Holo.text(size: 13.5, color: c.warn)),
      ),
    );
  }
  return Center(child: Text('LEYENDO…', style: Holo.label(size: 11, color: c.dim)));
}

/// Una imagen, entera, con zoom.
class StageImage extends StatelessWidget {
  const StageImage({super.key, this.bytes, this.provider});

  /// Los bytes (del teléfono) o, si no, la imagen ya lista (la del servidor).
  final Future<Uint8List>? bytes;
  final ImageProvider? provider;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget broken(BuildContext context, Object _, StackTrace? _) => Center(child: Text('No se pudo abrir esta imagen.', style: Holo.text(size: 13.5, color: c.warn)));
    if (provider != null) {
      return InteractiveViewer(maxScale: 6, child: Center(child: Image(key: const Key('stage-image'), image: provider!, fit: BoxFit.contain, errorBuilder: broken)));
    }
    return FutureBuilder<Uint8List>(
      future: bytes,
      builder: (context, snap) => !snap.hasData
          ? _waiting(context, snap, 'No se pudo abrir esta imagen.')
          : InteractiveViewer(maxScale: 6, child: Center(child: Image.memory(snap.data!, key: const Key('stage-image'), fit: BoxFit.contain, gaplessPlayback: true, errorBuilder: broken))),
    );
  }
}

/// Un texto (un .txt, un .md, un registro…). Los .md se leen con sus títulos y listas.
class StageText extends StatelessWidget {
  const StageText({super.key, required this.text, this.markdown = false});

  final Future<String> text;
  final bool markdown;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return FutureBuilder<String>(
      future: text,
      builder: (context, snap) {
        if (!snap.hasData) return _waiting(context, snap, 'No se pudo leer este archivo.');
        final body = snap.data!;
        return Container(
          color: Colors.black.withValues(alpha: 0.35),
          child: SingleChildScrollView(
            key: const Key('stage-text'),
            padding: const EdgeInsets.all(12),
            child: markdown
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: markdownLines(context, body))
                : SelectableText(body, style: Holo.mono(size: 12.5, color: c.ink, spacing: 0.2)),
          ),
        );
      },
    );
  }
}

/// Un .md sencillo: títulos (`#`), listas (`-`, `*`, `1.`), citas (`>`) y bloques de código (```), lo demás como párrafo.
List<Widget> markdownLines(BuildContext context, String source) {
  final c = context.colors;
  final out = <Widget>[];
  var code = false;
  for (final raw in source.split('\n')) {
    final line = raw.trimRight();
    if (line.trimLeft().startsWith('```')) {
      code = !code;
      continue;
    }
    if (code) {
      out.add(Text(line, style: Holo.mono(size: 12, color: c.accent, spacing: 0.2)));
      continue;
    }
    final heading = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(line);
    if (heading != null) {
      final level = heading.group(1)!.length;
      out.add(Padding(
        padding: EdgeInsets.only(top: out.isEmpty ? 0 : 8, bottom: 4),
        child: Text(heading.group(2)!, style: Holo.text(size: level == 1 ? 19 : (level == 2 ? 16.5 : 14.5), weight: FontWeight.w700, color: level <= 2 ? c.accent : c.ink)),
      ));
      continue;
    }
    final item = RegExp(r'^(\s*)([-*+]|\d+\.)\s+(.*)$').firstMatch(line);
    if (item != null) {
      final bullet = item.group(2)!;
      out.add(Padding(
        padding: EdgeInsets.only(left: 6 + item.group(1)!.length * 6.0, bottom: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 18, child: Text(bullet.endsWith('.') ? bullet : '•', style: Holo.text(size: 13.5, color: c.accent))),
            Expanded(child: Text(item.group(3)!, style: Holo.text(size: 13.5, color: c.ink))),
          ],
        ),
      ));
      continue;
    }
    if (line.startsWith('>')) {
      out.add(Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.only(left: 8),
        decoration: BoxDecoration(border: Border(left: BorderSide(color: c.accent, width: 2))),
        child: Text(line.substring(1).trim(), style: Holo.text(size: 13.5, color: c.dim)),
      ));
      continue;
    }
    out.add(line.isEmpty ? const SizedBox(height: 8) : Text(line, style: Holo.text(size: 13.5, color: c.ink)));
  }
  return out;
}

/// Un PDF, página a página (con zoom), y el paso entre páginas abajo.
class StagePdf extends StatefulWidget {
  const StagePdf({super.key, required this.load});

  /// Pinta la página pedida (desde 0) y dice cuántas hay.
  final Future<PdfPage> Function(int page) load;

  @override
  State<StagePdf> createState() => _StagePdfState();
}

class _StagePdfState extends State<StagePdf> {
  int _page = 0;
  int? _count;
  late Future<PdfPage> _shown = _read(0);

  Future<PdfPage> _read(int page) {
    final future = widget.load(page);
    unawaited(future.then((p) {
      if (mounted && _count != p.count) setState(() => _count = p.count);
    }, onError: (_) {}));
    return future;
  }

  void _go(int page) {
    final count = _count;
    if (count == null || page < 0 || page >= count || page == _page) return;
    setState(() {
      _page = page;
      _shown = _read(page);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      children: [
        Expanded(
          child: FutureBuilder<PdfPage>(
            future: _shown,
            builder: (context, snap) => !snap.hasData
                ? _waiting(context, snap, 'No se pudo abrir el PDF.')
                : InteractiveViewer(maxScale: 5, child: Center(child: Image.memory(snap.data!.image, key: const Key('stage-pdf'), fit: BoxFit.contain, gaplessPlayback: true))),
          ),
        ),
        if ((_count ?? 1) > 1)
          SizedBox(
            height: 30,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                HoloIconButton(key: const Key('stage-pdf-prev'), size: 28, icon: HoloIcon(HoloGlyph.prev, size: 12, color: c.ink, glow: false), onTap: _page > 0 ? () => _go(_page - 1) : null),
                const SizedBox(width: 10),
                Text('${_page + 1} / $_count', key: const Key('stage-pdf-page'), style: Holo.mono(size: 12, color: c.ink)),
                const SizedBox(width: 10),
                HoloIconButton(key: const Key('stage-pdf-next'), size: 28, icon: HoloIcon(HoloGlyph.next, size: 12, color: c.ink, glow: false), onTap: _page < _count! - 1 ? () => _go(_page + 1) : null),
              ],
            ),
          ),
      ],
    );
  }
}

/// Un vídeo o un audio: empieza solo; tocar pausa; la barra deja saltar a otro punto. El audio se ve como su onda.
class StageMedia extends StatefulWidget {
  const StageMedia({super.key, required this.create, this.audio = false});

  final VideoPlayerController Function() create;
  final bool audio;

  @override
  State<StageMedia> createState() => _StageMediaState();
}

class _StageMediaState extends State<StageMedia> {
  VideoPlayerController? _media;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      final media = widget.create();
      _media = media;
      await media.initialize();
      if (!mounted) return;
      setState(() {});
      await media.play();
    } catch (_) {
      if (mounted) setState(() => _error = widget.audio ? 'No se pudo reproducir este audio.' : 'No se pudo reproducir este vídeo.');
    }
  }

  @override
  void dispose() {
    unawaited(_media?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final media = _media;
    if (_error != null) return Center(child: Text(_error!, key: const Key('stage-error'), style: Holo.text(size: 13.5, color: c.warn)));
    if (media == null || !media.value.isInitialized) return Center(child: Text('CARGANDO…', style: Holo.label(size: 11, color: c.dim)));
    return Column(
      children: [
        Expanded(
          child: GestureDetector(
            key: const Key('stage-media'),
            behavior: HitTestBehavior.opaque,
            onTap: () => media.value.isPlaying ? media.pause() : media.play(),
            child: widget.audio
                ? Center(child: HoloIcon(HoloGlyph.audio, size: 72, stroke: 1.2))
                : Center(child: AspectRatio(aspectRatio: media.value.aspectRatio, child: VideoPlayer(media))),
          ),
        ),
        SizedBox(
          height: 32,
          child: ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: media,
            builder: (context, value, _) => Row(
              children: [
                HoloIconButton(
                  key: const Key('stage-media-toggle'),
                  size: 30,
                  icon: HoloIcon(value.isPlaying ? HoloGlyph.pause : HoloGlyph.play, size: 13, color: c.accent),
                  onTap: () => value.isPlaying ? media.pause() : media.play(),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: VideoProgressIndicator(
                    media,
                    allowScrubbing: true,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    colors: VideoProgressColors(playedColor: c.accent, bufferedColor: c.accent.withValues(alpha: 0.3), backgroundColor: c.accent.withValues(alpha: 0.12)),
                  ),
                ),
                const SizedBox(width: 8),
                Text('${clock(value.position)} / ${clock(value.duration)}', style: Holo.mono(size: 11, color: c.dim)),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Lo que no se puede ver aquí (un Word, un comprimido…): lo dice y deja abrirlo con otra app.
class StageNone extends StatelessWidget {
  const StageNone({super.key, required this.glyph, this.onOpen});

  final HoloGlyph glyph;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          HoloIcon(glyph, size: 48, stroke: 1.2),
          const SizedBox(height: 10),
          Text('Este archivo no se puede ver aquí.', textAlign: TextAlign.center, style: Holo.text(size: 13.5, color: c.dim)),
          if (onOpen != null) ...[const SizedBox(height: 12), HoloTextButton(key: const Key('stage-open-out'), label: 'Abrir con otra app', glyph: HoloGlyph.forward, onTap: onOpen)],
        ],
      ),
    );
  }
}

/// La información de una carpeta o un archivo (al mantenerlo): su tipo, una vista pequeña, sus datos y sus acciones.
class StageInfo extends StatelessWidget {
  const StageInfo({super.key, required this.entry, this.preview, this.actions = const []});

  final NavEntry entry;
  final Widget? preview;
  final List<NavAction> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget field(String label, String? value) => value == null || value.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 74, child: Text(label, style: Holo.label(size: 9, color: c.dim, glow: false))),
                Expanded(child: Text(value, style: Holo.mono(size: 12, color: c.ink))),
              ],
            ),
          );
    return Column(
      key: const Key('stage-info'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 92,
                height: 92,
                decoration: BoxDecoration(border: Border.all(color: c.accent.withValues(alpha: 0.3)), borderRadius: BorderRadius.circular(10)),
                child: ClipRRect(borderRadius: BorderRadius.circular(10), child: preview ?? Center(child: HoloIcon(entry.icon, size: 36, stroke: 1.2))),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(border: Border.all(color: c.accent), borderRadius: BorderRadius.circular(4)),
                        child: Text(entry.type.toUpperCase(), style: Holo.label(size: 9, color: c.accent, glow: false)),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(entry.name, key: const Key('nav-detail-name'), maxLines: 3, overflow: TextOverflow.ellipsis, style: Holo.text(size: 15, weight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    field('TAMAÑO', entry.size),
                    field('FECHA', entry.date),
                    field('ORIGEN', entry.origin),
                    field('ESTÁ EN', entry.place),
                    if (entry.count != null) field('CONTIENE', '${entry.count}'),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (actions.isNotEmpty)
          SizedBox(
            height: 36,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final a in actions)
                  HoloIconButton(
                    key: Key('nav-action-${a.label}'),
                    size: 34,
                    ring: a.primary,
                    active: a.primary,
                    icon: HoloIcon(a.glyph, size: 15, color: a.danger ? c.warn : (a.primary ? c.accent : c.ink), glow: false),
                    onTap: a.onTap,
                    tooltip: a.label,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
