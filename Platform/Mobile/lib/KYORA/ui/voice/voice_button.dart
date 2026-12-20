import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/speaker.dart';
import '../../data/speech_input.dart';
import '../../theme.dart';
import '../../voice/voice_assistant.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';

/// El micrófono de la barra de arriba: abre el panel de voz, escucha un comando, lo hace en el teléfono y contesta en pantalla y en voz alta.
class VoiceButton extends StatelessWidget {
  const VoiceButton({super.key, required this.assistant, required this.speech, this.speaker, this.sections = const {}, this.onSection});

  final VoiceAssistant assistant;
  final SpeechInput speech;
  final Speaker? speaker;

  /// Las secciones de Kyora (id → nombre) y cómo abrirlas (`null` = el inicio).
  final Map<String, String> sections;
  final void Function(String? id)? onSection;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HoloIconButton(
      key: const Key('voice-mic'),
      size: 32,
      tooltip: 'Comando de voz',
      icon: Icon(Icons.mic_none, size: 19, color: c.accent),
      onTap: () => unawaited(showVoicePanel(context, assistant: assistant, speech: speech, speaker: speaker, sections: sections, onSection: onSection)),
    );
  }
}

/// Abre el panel de voz (empieza a escuchar en cuanto se abre).
Future<void> showVoicePanel(
  BuildContext context, {
  required VoiceAssistant assistant,
  required SpeechInput speech,
  Speaker? speaker,
  Map<String, String> sections = const {},
  void Function(String? id)? onSection,
}) {
  unawaited(HapticFeedback.selectionClick());
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Cerrar',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: Holo.fast,
    transitionBuilder: (context, animation, _, child) => FadeTransition(opacity: animation, child: child),
    pageBuilder: (context, _, _) => VoicePanel(assistant: assistant, speech: speech, speaker: speaker, sections: sections, onSection: onSection),
  );
}

enum _Phase { listening, thinking, answered, failed }

class VoicePanel extends StatefulWidget {
  const VoicePanel({super.key, required this.assistant, required this.speech, this.speaker, this.sections = const {}, this.onSection});

  final VoiceAssistant assistant;
  final SpeechInput speech;
  final Speaker? speaker;
  final Map<String, String> sections;
  final void Function(String? id)? onSection;

  @override
  State<VoicePanel> createState() => _VoicePanelState();
}

class _VoicePanelState extends State<VoicePanel> {
  _Phase _phase = _Phase.listening;
  String _heard = '';
  String _reply = '';
  double _level = 0;
  StreamSubscription<SpeechEvent>? _sub;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void dispose() {
    _closed = true;
    unawaited(_sub?.cancel());
    unawaited(widget.speech.stop());
    super.dispose();
  }

  void _listen() {
    unawaited(_sub?.cancel());
    unawaited(widget.speaker?.stop());
    setState(() {
      _phase = _Phase.listening;
      _heard = '';
      _reply = '';
      _level = 0;
    });
    _sub = widget.speech.listen(offline: true).listen((event) {
      if (!mounted) return;
      switch (event) {
        case SpeechLevel(:final level):
          setState(() => _level = level);
        case SpeechPartial(:final text):
          setState(() => _heard = text);
        case SpeechFinal(:final alternatives):
          unawaited(_answer(alternatives));
        case SpeechError():
          setState(() {
            _phase = _Phase.failed;
            _reply = event.message;
          });
      }
    });
  }

  Future<void> _answer(List<String> alternatives) async {
    setState(() {
      _phase = _Phase.thinking;
      _heard = alternatives.firstOrNull ?? _heard;
    });
    var moved = false;
    final reply = await widget.assistant.handle(
      alternatives,
      sections: widget.sections,
      openSection: widget.onSection == null
          ? null
          : (id) {
              moved = true;
              if (!_closed && mounted) Navigator.of(context).pop();
              widget.onSection!(id);
            },
    );
    unawaited(widget.speaker?.speak(reply.text));
    if (moved) {
      if (mounted && !_closed) holoToast(context, reply.text);
      return;
    }
    if (!mounted) return;
    setState(() {
      _phase = reply.ok ? _Phase.answered : _Phase.failed;
      _reply = reply.text;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final listening = _phase == _Phase.listening;
    final status = switch (_phase) {
      _Phase.listening => 'ESCUCHANDO…',
      _Phase.thinking => 'ENTENDIENDO…',
      _Phase.answered => 'LISTO',
      _Phase.failed => 'NO SE PUDO',
    };
    return Center(
      child: Material(
        type: MaterialType.transparency,
        child: SizedBox(
          key: const Key('voice-panel'),
          width: 440,
          child: HoloPanel(
            active: true,
            glow: true,
            radius: 14,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    HoloRing(
                      value: listening ? (0.15 + _level * 0.85) : (_phase == _Phase.failed ? 0 : 1),
                      size: 40,
                      stroke: 3,
                      color: _phase == _Phase.failed ? c.warn : c.accent,
                      child: Icon(listening ? Icons.mic : Icons.graphic_eq, size: 18, color: _phase == _Phase.failed ? c.warn : c.accent),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(status, key: const Key('voice-status'), style: Holo.label(size: 12, color: _phase == _Phase.failed ? c.warn : c.accent))),
                    HoloIconButton(key: const Key('voice-close'), size: 30, icon: HoloIcon(HoloGlyph.close, size: 15, color: c.dim), onTap: () => Navigator.of(context).pop()),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  _heard.isEmpty ? (listening ? 'Di un comando: «prende la linterna», «¿qué clima hace?», «abre el calendario»…' : '') : '«$_heard»',
                  key: const Key('voice-heard'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Holo.mono(size: 12.5, color: _heard.isEmpty ? c.dim : c.ink),
                ),
                if (_reply.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    _reply,
                    key: const Key('voice-reply'),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, height: 1.25, color: _phase == _Phase.failed ? c.warn : c.ink),
                  ),
                ],
                if (_phase == _Phase.answered || _phase == _Phase.failed) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: HoloTextButton(key: const Key('voice-again'), label: 'Otra vez', glyph: HoloGlyph.refresh, onTap: _listen),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
