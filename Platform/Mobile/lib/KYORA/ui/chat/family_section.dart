/// La sección **Familia**: a la izquierda quién usa HERA (con lo que falta por leer) y a la derecha su conversación contigo.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../data/chat_backend.dart';
import '../../data/fs_vault.dart';
import '../../data/hera_chat.dart';
import '../../data/vault_source.dart';
import '../../state/family_controller.dart';
import '../../theme.dart';
import '../../util/format.dart';
import '../../util/picker.dart';
import '../control/control_buttons.dart';
import '../holo/holo.dart';

class FamilySection extends StatefulWidget {
  const FamilySection({super.key, required this.controller, this.viewer});

  final FamilyController controller;

  /// Con qué se abren los archivos.
  final VaultSource? viewer;

  @override
  State<FamilySection> createState() => _FamilySectionState();
}

class _FamilySectionState extends State<FamilySection> {
  final _text = TextEditingController();
  String _note = '';

  FamilyController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.start();
    WidgetsBinding.instance.addPostFrameCallback((_) => _c.setVisible(true));
  }

  @override
  void dispose() {
    _c.visible = false;
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _text.text;
    if (await _c.send(body: text) && mounted && _text.text == text) _text.clear();
  }

  Future<void> _attach(PickSource source) async {
    for (final file in await pickOutgoing(source)) {
      if (file.size > maxHeraFileBytes) {
        if (mounted) setState(() => _note = '«${file.name}» pesa más de 25 MB.');
        continue;
      }
      await _c.send(filePath: file.path);
    }
  }

  Future<void> _open(HeraMessage message) async {
    try {
      final path = await _c.localFile(message);
      if (!mounted) return;
      if (message.isImage) {
        await showDialog<void>(
          context: context,
          builder: (context) => GestureDetector(onTap: () => Navigator.pop(context), child: InteractiveViewer(child: Image.file(File(path)))),
        );
      } else if (!await (widget.viewer ?? AndroidVaultSource()).open(path, mimeOfName(baseName(path))) && mounted) {
        setState(() => _note = 'No hay ninguna app que abra ese archivo.');
      }
    } on ChatException catch (e) {
      if (mounted) setState(() => _note = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) {
      final c = context.colors;
      final width = (MediaQuery.sizeOf(context).width * 0.25).clamp(170.0, 240.0);
      return Padding(
        key: const Key('family-section'),
        padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: width, child: _people(c)),
            const SizedBox(width: 10),
            Expanded(child: _conversation(c)),
          ],
        ),
      );
    },
  );

  Widget _people(KyoraColors c) {
    if (_c.threads.isEmpty) {
      return Center(
        child: Text(
          _c.loading ? 'Cargando…' : (_c.error ?? 'Todavía no hay cuentas de familia. Créalas en Config › Usuarios.'),
          textAlign: TextAlign.center,
          style: Holo.text(size: 12, color: c.dim),
        ),
      );
    }
    return ListView(
      children: [
        for (final thread in _c.threads)
          GestureDetector(
            key: Key('family-${thread.memberId}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => unawaited(_c.select(thread.memberId)),
            child: Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: c.accent.withValues(alpha: thread.memberId == _c.openId ? 0.2 : 0.05),
                border: Border.all(color: c.accent.withValues(alpha: thread.memberId == _c.openId ? 0.9 : 0.3)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(thread.username, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 13, color: c.ink, weight: FontWeight.w700)),
                        Text(thread.last?.preview ?? 'Sin mensajes', maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 11, color: c.dim)),
                      ],
                    ),
                  ),
                  if (thread.unread > 0) Text('${thread.unread}', key: Key('family-unread-${thread.memberId}'), style: Holo.label(size: 12, color: c.warn, glow: false)),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _conversation(KyoraColors c) {
    final thread = _c.open;
    if (thread == null) {
      return Center(child: Text('Elige a alguien de la izquierda.', style: Holo.text(size: 12, color: c.dim)));
    }
    final items = _c.messages.reversed.toList();
    final problem = _c.error ?? _note;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(thread.username.toUpperCase(), style: Holo.label(size: 10, color: c.ink, glow: false, spacing: 1.6)),
        Expanded(
          child: ListView.builder(
            reverse: true,
            itemCount: items.length,
            itemBuilder: (context, i) => _bubble(c, items[i]),
          ),
        ),
        if (problem.isNotEmpty) Text(problem, style: Holo.text(size: 11, color: c.warn)),
        Row(
          children: [
            ControlButton(key: const Key('family-photo'), label: '', icon: Icons.photo_outlined, onTap: () => unawaited(_attach(PickSource.gallery))),
            const SizedBox(width: 6),
            ControlButton(key: const Key('family-file'), label: '', icon: Icons.attach_file, onTap: () => unawaited(_attach(PickSource.file))),
            const SizedBox(width: 6),
            Expanded(
              child: TextField(
                key: const Key('family-input'),
                controller: _text,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => unawaited(_send()),
                style: Holo.text(size: 13, color: c.ink),
                decoration: InputDecoration(isDense: true, hintText: 'Escribe a ${thread.username}…', hintStyle: Holo.text(size: 12, color: c.dim)),
              ),
            ),
            const SizedBox(width: 6),
            ControlButton(key: const Key('family-send'), label: 'ENVIAR', enabled: !_c.sending, onTap: () => unawaited(_send())),
          ],
        ),
      ],
    );
  }

  Widget _bubble(KyoraColors c, HeraMessage message) {
    final mine = _c.isMine(message);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onTap: message.hasFile ? () => unawaited(_open(message)) : null,
        onLongPress: mine ? () => unawaited(_c.delete(message)) : null,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: c.accent.withValues(alpha: mine ? 0.18 : 0.05),
            border: Border.all(color: c.accent.withValues(alpha: mine ? 0.7 : 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (message.hasFile) Text('📎 ${message.fileName} · ${humanSize(message.sizeBytes)}', style: Holo.text(size: 12, color: c.accent)),
              if (message.body.isNotEmpty) Text(message.body, style: Holo.text(size: 13, color: c.ink)),
              Text(clockText(message.createdAt), style: Holo.text(size: 9.5, color: c.dim)),
            ],
          ),
        ),
      ),
    );
  }
}
