/// Ver dentro de HERA: imágenes (deslizando entre ellas), PDF (página a página) y textos.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../KYORA/data/vault_source.dart';
import '../../KYORA/util/format.dart';
import '../data/phone_library.dart';
import '../state/hera_state.dart';
import '../theme/widgets.dart';
import 'actions.dart';
import 'shell.dart';

class ImageViewerScreen extends StatefulWidget {
  const ImageViewerScreen({super.key, required this.images, this.start = 0});

  final List<PhoneFile> images;
  final int start;

  @override
  State<ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends State<ImageViewerScreen> {
  late final _pages = PageController(initialPage: widget.start);
  late int _at = widget.start;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _actions() async {
    final file = widget.images[_at];
    await showFileActions(context, file);
    // si se movió, renombró o borró, ya no está donde estaba
    if (mounted && !File(file.path).existsSync()) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final file = widget.images[_at];
    return HeraScaffold(
      bottom: false,
      header: HeraBackHeader(
        file.name,
        trailing: HeraRoundButton(key: const Key('viewer-actions'), icon: Icons.more_horiz_rounded, size: 38, tooltip: 'Acciones', onTap: _actions),
      ),
      body: PageView.builder(
        controller: _pages,
        itemCount: widget.images.length,
        onPageChanged: (i) => setState(() => _at = i),
        itemBuilder: (context, i) => InteractiveViewer(
          maxScale: 5,
          child: Image.file(File(widget.images[i].path), fit: BoxFit.contain, errorBuilder: (_, _, _) => const Center(child: Icon(Icons.broken_image_rounded, color: Hc.muted, size: 48))),
        ),
      ),
    );
  }
}

class PdfScreen extends StatefulWidget {
  const PdfScreen({super.key, required this.file});

  final PhoneFile file;

  @override
  State<PdfScreen> createState() => _PdfScreenState();
}

class _PdfScreenState extends State<PdfScreen> {
  int _page = 0;
  int _count = 1;
  Uint8List? _image;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_image == null && _error == null) _load(0);
  }

  Future<void> _load(int page) async {
    final source = HeraScope.of(context).library.source;
    try {
      final result = await source.pdfPage(widget.file.path, page: page, width: 1200);
      if (!mounted) return;
      setState(() {
        _page = page;
        _count = result.count;
        _image = result.image;
      });
    } on VaultException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => HeraScaffold(
    bottom: false,
    header: HeraBackHeader(
      widget.file.name,
      trailing: HeraRoundButton(icon: Icons.more_horiz_rounded, size: 38, tooltip: 'Acciones', onTap: () => showFileActions(context, widget.file)),
    ),
    body: _error != null
        ? Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: HeraEmpty(icon: Icons.picture_as_pdf_rounded, text: _error!, action: 'Abrir con otra app', onAction: () => HeraScope.of(context).library.source.open(widget.file.path, widget.file.mime)),
            ),
          )
        : _image == null
        ? const Center(child: CircularProgressIndicator())
        : Column(
            children: [
              Expanded(child: InteractiveViewer(maxScale: 5, child: Center(child: Image.memory(_image!, gaplessPlayback: true)))),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    HeraRoundButton(icon: Icons.chevron_left_rounded, onTap: _page > 0 ? () => _load(_page - 1) : null, tooltip: 'Página anterior'),
                    const SizedBox(width: 16),
                    Text('${_page + 1} de $_count', style: hMono(13, color: Hc.ink)),
                    const SizedBox(width: 16),
                    HeraRoundButton(icon: Icons.chevron_right_rounded, onTap: _page + 1 < _count ? () => _load(_page + 1) : null, tooltip: 'Página siguiente'),
                  ],
                ),
              ),
            ],
          ),
  );
}

class TextScreen extends StatelessWidget {
  const TextScreen({super.key, required this.file});

  final PhoneFile file;

  @override
  Widget build(BuildContext context) {
    final source = HeraScope.of(context).library.source;
    return HeraScaffold(
      bottom: false,
      header: HeraBackHeader(file.name, trailing: HeraTag(humanSize(file.size))),
      body: FutureBuilder<Uint8List>(
        future: source.read(file.path),
        builder: (context, snapshot) {
          if (snapshot.hasError) return Padding(padding: const EdgeInsets.all(16), child: Center(child: Text('${snapshot.error}', style: hBody(14, color: Hc.danger))));
          final bytes = snapshot.data;
          if (bytes == null) return const Center(child: CircularProgressIndicator());
          return SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: HeraCard(child: SizedBox(width: double.infinity, child: SelectableText(utf8.decode(bytes, allowMalformed: true), style: hBody(14, height: 1.45)))),
          );
        },
      ),
    );
  }
}
