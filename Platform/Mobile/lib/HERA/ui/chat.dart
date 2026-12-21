/// **Chat**: la conversación con el administrador (es la única). Texto, fotos y archivos; sin red, se manda después.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../kyora/data/chatBackend.dart';
import '../../kyora/data/fsVault.dart';
import '../../kyora/data/heraChat.dart';
import '../../kyora/util/format.dart';
import '../../kyora/util/picker.dart';
import '../data/phoneLibrary.dart';
import '../state/chat.dart';
import '../app.dart' show HeraSession;
import '../state/heraState.dart';
import '../theme/widgets.dart';
import 'actions.dart';
import 'common.dart';

class ChatTab extends StatefulWidget {
  const ChatTab({super.key});

  @override
  State<ChatTab> createState() => _ChatTabState();
}

class _ChatTabState extends State<ChatTab> {
  final _text = TextEditingController();
  HeraState? _state;
  HeraChat? _chat;
  bool _visible = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_chat != null) return;
    final state = _state = HeraScope.of(context);
    _chat = state.chat;
    state.addListener(_seen);
    WidgetsBinding.instance.addPostFrameCallback((_) => _seen());
  }

  /// Solo cuenta como vista con la sección puesta: al deslizar, la página se asoma antes de llegar.
  void _seen() {
    final visible = mounted && _state!.tab == HeraTab.chat;
    if (visible == _visible) return;
    _visible = visible;
    unawaited(_chat!.setVisible(visible));
  }

  Future<void> _rename() async {
    final settings = _state!.settings;
    final name = await heraAskText(context, title: '¿Cómo quieres llamarlo?', initial: settings.adminName);
    if (name != null) await settings.setAdminName(name);
  }

  @override
  void dispose() {
    _state?.removeListener(_seen);
    unawaited(_chat?.setVisible(false));
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _text.text;
    if (text.trim().isEmpty) return;
    _text.clear();
    setState(() {});
    await _chat!.send(text);
  }

  Future<void> _attach() async {
    final source = await showModalBottomSheet<PickSource>(
      context: context,
      backgroundColor: Hc.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            for (final (source, icon, label) in const [
              (PickSource.gallery, Icons.photo_rounded, 'Foto o vídeo de la galería'),
              (PickSource.camera, Icons.photo_camera_rounded, 'Tomar una foto'),
              (PickSource.file, Icons.attach_file_rounded, 'Archivo o canción'),
            ])
              HeraRow(leading: HeraIconBox(icon), title: label, onTap: () => Navigator.pop(context, source)),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    try {
      final picked = await pickOutgoing(source);
      for (final file in picked) {
        if (file.size > maxHeraFileBytes) {
          if (mounted) heraToast(context, '«${file.name}» pesa más de 25 MB: no se puede mandar.');
          continue;
        }
        await _chat!.send('', filePath: file.path);
      }
    } on Exception catch (e) {
      if (mounted) heraToast(context, 'No se pudo adjuntar: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    final chat = state.chat;
    return ListenableBuilder(
      listenable: Listenable.merge([chat, state.network, state.settings]),
      builder: (context, _) {
        if (state.guest) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Center(
              child: HeraEmpty(
                key: const Key('chat-locked'),
                icon: Icons.lock_rounded,
                text: 'Para escribirle al administrador entra con tu correo y tu contraseña. Mientras tanto puedes usar todo lo que no necesita internet.',
                action: 'Entrar con mi correo',
                onAction: HeraSession.of(context).signIn,
              ),
            ),
          );
        }
        // lo de abajo primero: la lista va al revés para quedar siempre en lo último
        final items = <Object>[...chat.messages, ...chat.pending].reversed.toList();
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Row(
                children: [
                  HeraAvatar(name: state.settings.adminName, size: 38),
                  const SizedBox(width: 10),
                  Expanded(child: Text(state.settings.adminName, key: const Key('chat-name'), maxLines: 1, overflow: TextOverflow.ellipsis, style: hTitle(16))),
                  IconButton(key: const Key('chat-rename'), tooltip: 'Cambiar nombre', onPressed: () => unawaited(_rename()), icon: Icon(Icons.edit_rounded, size: 18, color: Hc.muted)),
                ],
              ),
            ),
            if (chat.error != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(chat.error!, textAlign: TextAlign.center, style: hBody(12, color: Hc.danger))),
            Expanded(
              child: items.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Center(child: chat.loading ? const CircularProgressIndicator() : const HeraEmpty(icon: Icons.chat_bubble_outline_rounded, text: 'Todavía no hay mensajes. Escribe el primero.')),
                    )
                  : ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                      itemCount: items.length,
                      itemBuilder: (context, i) {
                        final item = items[i];
                        final at = _timeOf(item);
                        final older = i + 1 < items.length ? _timeOf(items[i + 1]) : null;
                        return Column(
                          children: [
                            if (older == null || !sameDay(older, at))
                              Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(shortDay(at), style: hBody(11, color: Hc.muted, weight: 700))),
                            item is HeraMessage ? _MessageBubble(message: item) : _PendingBubble(message: item as PendingMessage),
                          ],
                        );
                      },
                    ),
            ),
            if (!state.network.online)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                child: HeraCard(
                  sand: true,
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      Icon(Icons.schedule_send_rounded, size: 18, color: Hc.wine),
                      const SizedBox(width: 8),
                      Expanded(child: Text('Mensajes guardados en el teléfono. Se enviarán en cuanto haya Wi-Fi.', style: hBody(12, color: Hc.ink))),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 2),
              child: Row(
                children: [
                  HeraRoundButton(key: const Key('chat-attach'), icon: Icons.add_rounded, tooltip: 'Adjuntar', onTap: () => unawaited(_attach())),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const Key('chat-input'),
                      controller: _text,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(hintText: 'Escribe un mensaje…'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  HeraRoundButton(key: const Key('chat-send'), icon: Icons.send_rounded, filled: true, size: 44, tooltip: 'Enviar', onTap: _text.text.trim().isEmpty ? null : () => unawaited(_send())),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  static DateTime _timeOf(Object item) => item is HeraMessage ? item.createdAt : (item as PendingMessage).createdAt;
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.mine, required this.child, this.onTap, this.onLongPress});

  final bool mine;
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(18),
      topRight: const Radius.circular(18),
      bottomLeft: Radius.circular(mine ? 18 : 4),
      bottomRight: Radius.circular(mine ? 4 : 18),
    );
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Material(
            color: mine ? Hc.wine : Hc.surface,
            shape: RoundedRectangleBorder(borderRadius: radius, side: BorderSide(color: mine ? Hc.wine : Hc.line)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: onTap, onLongPress: onLongPress, child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 8), child: child)),
          ),
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final HeraMessage message;

  Future<void> _open(BuildContext context) async {
    final state = HeraScope.of(context);
    try {
      final path = await state.chat.localFile(message);
      final name = baseName(path);
      final file = PhoneFile(path: path, name: name, size: message.sizeBytes, modified: message.createdAt, kind: kindOfFile(name) ?? FileKind.document);
      if (!context.mounted) return;
      // lo del chat no es del almacenamiento de la persona: se abre sin PIN
      await openFile(context, file, protected: false);
    } on ChatException catch (e) {
      if (context.mounted) heraToast(context, e.message);
    }
  }

  Future<void> _menu(BuildContext context, bool mine) async {
    final chat = HeraScope.of(context).chat;
    await showActionSheet(
      context,
      leading: const HeraIconBox(Icons.chat_bubble_rounded),
      title: message.preview,
      subtitle: '${shortDay(message.createdAt)} ${hourText(message.createdAt)}',
      actions: [
        if (message.body.isNotEmpty)
          HeraAction(
            id: 'copy-text',
            icon: Icons.content_copy_rounded,
            label: 'Copiar texto',
            detail: 'Al portapapeles',
            run: (context) async {
              await Clipboard.setData(ClipboardData(text: message.body));
              if (context.mounted) heraToast(context, 'Copiado.');
            },
          ),
        if (mine)
          HeraAction(
            id: 'delete-message',
            icon: Icons.delete_rounded,
            label: 'Eliminar',
            detail: 'Quitarlo para los dos',
            danger: true,
            run: (context) async => chat.delete(message),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final mine = HeraScope.of(context).chat.isMine(message);
    final ink = mine ? Hc.onWine : Hc.ink;
    return _Bubble(
      mine: mine,
      onTap: message.hasFile ? () => unawaited(_open(context)) : null,
      onLongPress: () => unawaited(_menu(context, mine)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (message.hasFile)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(message.isImage ? Icons.image_rounded : Icons.insert_drive_file_rounded, color: ink, size: 20),
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(message.fileName!, maxLines: 2, overflow: TextOverflow.ellipsis, style: hBody(13, color: ink, weight: 700)),
                      Text(humanSize(message.sizeBytes), style: hMono(10, color: mine ? Hc.sand : Hc.muted)),
                    ],
                  ),
                ),
              ],
            ),
          if (message.body.isNotEmpty) Text(message.body, style: hBody(14, color: ink)),
          const SizedBox(height: 2),
          Text(hourText(message.createdAt), style: hMono(10, color: mine ? Hc.sand : Hc.muted)),
        ],
      ),
    );
  }
}

class _PendingBubble extends StatelessWidget {
  const _PendingBubble({required this.message});

  final PendingMessage message;

  @override
  Widget build(BuildContext context) {
    final chat = HeraScope.of(context).chat;
    final failure = message.failure;
    final path = message.filePath;
    return _Bubble(
      mine: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (path != null && kindOfFile(message.fileName!) == FileKind.image)
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.file(File(path), width: 160, fit: BoxFit.cover, cacheWidth: 320, errorBuilder: (_, _, _) => Icon(Icons.image_rounded, color: Hc.onWine)),
            ),
          if (path != null) Text(message.fileName!, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(13, color: Hc.onWine, weight: 700)),
          if (message.body.isNotEmpty) Text(message.body, style: hBody(14, color: Hc.onWine)),
          const SizedBox(height: 4),
          if (failure == null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.schedule_rounded, size: 12, color: Hc.sand),
                const SizedBox(width: 4),
                Text('En espera', style: hMono(10, color: Hc.sand)),
              ],
            )
          else ...[
            Text(failure, style: hBody(12, color: Hc.sand)),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              children: [
                HeraButton(label: 'Reintentar', small: true, soft: true, onTap: () => unawaited(chat.retry(message.id))),
                HeraButton(label: 'Quitar', small: true, soft: true, onTap: () => unawaited(chat.discard(message.id))),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
