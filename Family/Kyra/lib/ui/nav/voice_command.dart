import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/speech_input.dart';
import '../../theme.dart';
import '../../voice/voice_assistant.dart';
import '../hud/hud_button.dart';
import '../hud/hud_frame.dart';
import '../hud/hud_meters.dart';
import '../hud/hud_tokens.dart';
import '../widgets/radial_menu.dart' show ReactorSpin;

/// En qué va el comando de voz.
enum VoiceCommandStage {
  /// Escuchando lo que se pide.
  listening,

  /// Entendido: haciéndolo.
  working,

  /// Esperando un «sí» (Kyra preguntó antes de hacerlo).
  confirming,

  /// Hecho (o abriendo algo).
  done,

  /// No se pudo (no se entendió, no se encontró, falló).
  failed,
}

/// El **comando de voz** (ronda 18: el asistente de Kyra). Se abre manteniendo dos dedos quietos o al oír «Kyra»: un marco HUD en el centro
/// que **escucha**, enseña lo que va entendiendo y el nivel de la voz y, al terminar, se lo da a [assistant], que lo hace (abrir una app, una
/// página, buscar, crear o cambiar algo de la agenda, la música, el teléfono…) y contesta; la respuesta se ve y, si [speak], se dice en voz
/// alta. Si Kyra pregunta antes de hacer algo, vuelve a escuchar y lo hace con un «sí». Tocar en cualquier parte (o «atrás») lo cierra.
class VoiceCommandPanel extends StatefulWidget {
  const VoiceCommandPanel({super.key, required this.speech, required this.assistant, required this.onClose, this.speak = true});

  final SpeechInput speech;
  final KyraAssistant assistant;
  final VoidCallback onClose;

  /// Contestar en voz alta.
  final bool speak;

  /// Lo que se deja ver «Abriendo …» antes de abrirlo, y lo que se queda la respuesta antes de cerrarse sola.
  static const confirm = Duration(milliseconds: 650);
  static const linger = Duration(milliseconds: 2600);

  @override
  State<VoiceCommandPanel> createState() => _VoiceCommandPanelState();
}

class _VoiceCommandPanelState extends State<VoiceCommandPanel> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  StreamSubscription<SpeechEvent>? _sub;
  Timer? _later;

  VoiceCommandStage _stage = VoiceCommandStage.listening;
  String _heard = '';
  String _reply = '';
  String? _headline;
  bool _listening = false;

  /// Lo que se hará con un «sí».
  Future<VoiceReply> Function()? _pending;

  /// Los últimos niveles de la voz (para las barras).
  final List<double> _levels = List.filled(24, 0, growable: true);

  @override
  void initState() {
    super.initState();
    if (ReactorSpin.enabled) unawaited(_pulse.repeat()); // (las pruebas lo apagan: una animación sin fin no deja «asentarse»)
    unawaited(HapticFeedback.mediumImpact().catchError((Object _) {}));
    _listen();
  }

  @override
  void dispose() {
    _later?.cancel();
    unawaited(_sub?.cancel());
    if (_listening) unawaited(widget.speech.stop());
    _pulse.dispose();
    super.dispose();
  }

  void _listen() {
    unawaited(_sub?.cancel());
    _listening = true;
    _sub = widget.speech.listen().listen(_onEvent, onDone: () => _listening = false);
  }

  void _onEvent(SpeechEvent event) {
    if (!mounted || !_listening) return;
    switch (event) {
      case SpeechLevel(:final level):
        setState(() {
          _levels.removeAt(0);
          _levels.add(level);
        });
      case SpeechPartial(:final text):
        setState(() => _heard = text);
      case SpeechFinal(:final alternatives):
        _listening = false;
        unawaited(_finish(alternatives));
      case SpeechError(:final code, :final detail):
        _listening = false;
        // esperando un «sí» y no se oyó nada: es un «no»
        if (_pending != null && code == 'no_match') {
          _pending = null;
          _show(const VoiceReply('Está bien, no lo hago.'));
          return;
        }
        _show(
          VoiceReply.fail(switch (code) {
            'permission' => 'Kyra necesita permiso para usar el micrófono.',
            'unavailable' => 'Este teléfono no tiene reconocimiento de voz: activa «Google» o «Servicios de voz de Google» en los ajustes.',
            'network' => 'Sin conexión: el reconocimiento de voz del teléfono necesita internet (o el español descargado en los ajustes de voz de Google).',
            'no_match' => 'No te escuché bien. Inténtalo otra vez.',
            _ => 'El reconocimiento de voz del teléfono falló${detail == null ? '' : ' ($detail)'}. Inténtalo otra vez.',
          }),
          say: code != 'permission' && code != 'unavailable',
        );
    }
  }

  Future<void> _finish(List<String> alternatives) async {
    final heard = alternatives.isEmpty ? '' : alternatives.first;
    setState(() {
      _heard = heard;
      _stage = VoiceCommandStage.working;
    });
    final pending = _pending;
    if (pending != null) {
      _pending = null;
      if (!alternatives.any(isYes)) {
        _show(const VoiceReply('Está bien, no lo hago.'));
        return;
      }
      final reply = await pending();
      if (mounted) _show(reply);
      return;
    }
    final intent = widget.assistant.understand(alternatives);
    final reply = await widget.assistant.run(intent);
    if (!mounted) return;
    final confirm = reply.confirm;
    if (confirm != null) {
      _pending = confirm;
      setState(() {
        _stage = VoiceCommandStage.confirming;
        _reply = reply.text;
        _headline = null;
      });
      if (widget.speak) unawaited(widget.speech.say(reply.text));
      // se vuelve a escuchar cuando termine de preguntar (más o menos lo que tarda en decirlo)
      _later?.cancel();
      _later = Timer(Duration(milliseconds: widget.speak ? (500 + reply.text.length * 55).clamp(1200, 6000) : 200), () {
        if (mounted) _listen();
      });
      return;
    }
    _show(reply);
  }

  void _show(VoiceReply reply, {bool say = true}) {
    if (!mounted) return;
    setState(() {
      _stage = reply.ok ? VoiceCommandStage.done : VoiceCommandStage.failed;
      _reply = reply.text;
      _headline = reply.headline;
    });
    if (reply.ok) unawaited(HapticFeedback.selectionClick().catchError((Object _) {}));
    if (say && widget.speak) unawaited(widget.speech.say(reply.text));
    _later?.cancel();
    final after = reply.after;
    if (after != null) {
      _later = Timer(VoiceCommandPanel.confirm, () async {
        if (!mounted) return;
        await after();
        if (mounted) widget.onClose();
      });
      return;
    }
    _later = Timer(VoiceCommandPanel.linger, () {
      if (mounted) widget.onClose();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (title, tone) = switch (_stage) {
      VoiceCommandStage.listening => ('ESCUCHANDO', c.accent),
      VoiceCommandStage.working => ('PROCESANDO', c.accent),
      VoiceCommandStage.confirming => ('¿LO HAGO? DI «SÍ»', c.accent),
      VoiceCommandStage.done => (_headline != null ? 'ABRIENDO' : 'LISTO', c.accent),
      VoiceCommandStage.failed => ('NO SE PUDO', c.warn),
    };
    final big = _headline ?? (_heard.isEmpty ? '…' : _heard);
    final listening = _stage == VoiceCommandStage.listening || (_stage == VoiceCommandStage.confirming && _listening);
    return GestureDetector(
      key: const Key('voice-command'),
      behavior: HitTestBehavior.opaque,
      onTap: widget.onClose,
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.45),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: HudFrame(
                  active: true,
                  veil: Hud.solidVeil,
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const HudTag('VOZ'),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(title, key: const Key('voice-stage'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Hud.mono(color: tone, spacing: 2)),
                          ),
                          AnimatedBuilder(
                            animation: _pulse,
                            builder: (context, _) {
                              final glow = listening ? 0.5 + 0.5 * math.sin(_pulse.value * 2 * math.pi) : 0.0;
                              return Icon(Icons.mic_rounded, size: 24, color: Color.lerp(c.dim, c.accent, listening ? 0.6 + 0.4 * glow : 0.3));
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        _headline ?? big,
                        key: const Key('voice-heard'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: display(size: _headline != null ? 36 : 26, color: c.ink),
                      ),
                      if (_reply.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(_reply, key: const Key('voice-reply'), style: TextStyle(fontFamily: bodyFont, fontSize: 16, height: 1.35, color: _stage == VoiceCommandStage.failed ? c.warn : c.ink.withValues(alpha: 0.85))),
                      ],
                      const SizedBox(height: 14),
                      HudWave(values: List.of(_levels), height: 26, color: tone),
                      const SizedBox(height: 10),
                      if (_stage == VoiceCommandStage.listening)
                        Text(
                          'DI «ABRE WHATSAPP», «RECUÉRDAME MAÑANA A LAS 9…», «PON MÚSICA»…',
                          maxLines: 2,
                          style: Hud.mono(color: c.dim, spacing: 1),
                        ),
                      if (_stage == VoiceCommandStage.confirming)
                        Row(
                          children: [
                            Expanded(
                              child: HudButton(
                                key: const Key('voice-no'),
                                label: 'No',
                                onTap: () {
                                  _pending = null;
                                  unawaited(widget.speech.stop());
                                  _listening = false;
                                  _show(const VoiceReply('Está bien, no lo hago.'), say: false);
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: HudButton(
                                key: const Key('voice-yes'),
                                label: 'Sí',
                                state: HudButtonState.active,
                                onTap: () {
                                  unawaited(widget.speech.stop());
                                  _listening = false;
                                  unawaited(_finish(const ['sí']));
                                },
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
