import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/gesture_settings.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import 'kyora_keyboard.dart';

/// Pone encima de toda la app el **teclado dividido** cuando un campo lo pide: media teclado pegado a la izquierda, la otra media a la
/// derecha (para escribir con los dos pulgares con el teléfono en horizontal) y, en el centro, **solo lo que se está escribiendo**, sobre un
/// fondo opaco (lo de detrás no se ve). Sin el teclado de Kyora puesto ([KyoraKeyboard.install]) no hace nada.
class SplitKeyboardHost extends StatelessWidget {
  const SplitKeyboardHost({super.key, required this.child, this.keyboard});

  final Widget child;

  /// El teclado (en las pruebas, uno propio). Sin esto, el de la app.
  final KyoraKeyboard? keyboard;

  @override
  Widget build(BuildContext context) {
    final kb = keyboard ?? KyoraKeyboard.instance;
    return ListenableBuilder(
      listenable: kb,
      child: child,
      builder: (context, child) => Stack(
        fit: StackFit.expand,
        children: [
          child!,
          if (kb.visible) Positioned.fill(child: SplitKeyboard(keyboard: kb)),
        ],
      ),
    );
  }
}

/// El teclado dividido entero (las dos mitades y el texto del centro). Ocupa toda la pantalla y no deja pasar ningún toque.
class SplitKeyboard extends StatelessWidget {
  const SplitKeyboard({super.key, required this.keyboard});

  final KyoraKeyboard keyboard;

  /// El rótulo del campo que se escribe (su `labelText` o su `hintText`), si se puede saber.
  static String? captionOfFocus() {
    final field = FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TextField>();
    final d = field?.decoration;
    return d?.labelText ?? d?.hintText;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = media.size;
    final half = (size.width * 0.31).clamp(220.0, 330.0);
    final pad = EdgeInsets.fromLTRB(math.max(6, media.padding.left), math.max(6, media.padding.top), math.max(6, media.padding.right), math.max(6, media.padding.bottom));
    return Material(
      key: const Key('split-keyboard'),
      type: MaterialType.transparency,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {}, // nada de lo de atrás recibe toques
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Holo.navy, Holo.deep]),
          ),
          child: Padding(
            padding: pad,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: half, child: _Half(keyboard: keyboard, left: true)),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: _Center(keyboard: keyboard, caption: captionOfFocus()),
                  ),
                ),
                SizedBox(width: half, child: _Half(keyboard: keyboard, left: false)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Qué hace una tecla.
enum _Kind { char, shift, backspace, page, space, enter }

class _KeySpec {
  const _KeySpec(this.kind, {this.flex = 2}) : char = '';
  const _KeySpec.c(this.char) : kind = _Kind.char, flex = 2;

  final _Kind kind;
  final String char;

  /// El ancho, en medias teclas (una letra = 2).
  final int flex;
}

/// Lo que da mantener una tecla: los acentos y los signos de abrir.
const _alternates = {'a': 'á', 'e': 'é', 'i': 'í', 'o': 'ó', 'u': 'ú', 'n': 'ñ', '?': '¿', '!': '¡', 'y': 'ü', 'c': 'ç', '-': '_', '.': '…', ',': ';'};

List<List<_KeySpec>> _rows({required bool left, required KeyboardPage page}) {
  List<_KeySpec> chars(String s) => [for (final ch in s.characters) _KeySpec.c(ch)];
  final digits = left ? chars('12345') : chars('67890');
  if (page == KeyboardPage.letters) {
    return left
        ? [
            digits,
            chars('qwert'),
            chars('asdfg'),
            [const _KeySpec(_Kind.shift), ...chars('zxcv')],
            [const _KeySpec(_Kind.page, flex: 3), const _KeySpec.c(','), const _KeySpec(_Kind.space, flex: 5)],
          ]
        : [
            digits,
            chars('yuiop'),
            chars('hjklñ'),
            [...chars('bnm'), const _KeySpec(_Kind.backspace, flex: 4)],
            [const _KeySpec(_Kind.space, flex: 5), const _KeySpec.c('.'), const _KeySpec(_Kind.enter, flex: 3)],
          ];
  }
  return left
      ? [
          digits,
          chars('@#\$%&'),
          chars('*"\':;'),
          chars('[]{}<'),
          [const _KeySpec(_Kind.page, flex: 3), const _KeySpec.c(','), const _KeySpec(_Kind.space, flex: 5)],
        ]
      : [
          digits,
          chars('-+()/'),
          chars('!?¿¡='),
          [...chars('>|€'), const _KeySpec(_Kind.backspace, flex: 4)],
          [const _KeySpec(_Kind.space, flex: 5), const _KeySpec.c('.'), const _KeySpec(_Kind.enter, flex: 3)],
        ];
}

/// Una mitad del teclado: cinco filas que llenan todo el alto (los números, tres de letras y la de abajo).
class _Half extends StatelessWidget {
  const _Half({required this.keyboard, required this.left});

  final KyoraKeyboard keyboard;
  final bool left;

  @override
  Widget build(BuildContext context) {
    final rows = _rows(left: left, page: keyboard.page);
    return Column(
      key: Key(left ? 'keyboard-left' : 'keyboard-right'),
      children: [
        for (final (i, row) in rows.indexed)
          Expanded(
            // la fila de los números, algo más baja
            flex: i == 0 ? 4 : 5,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final spec in row) Expanded(flex: spec.flex, child: _Key(spec: spec, keyboard: keyboard, small: i == 0))],
            ),
          ),
      ],
    );
  }
}

/// Una tecla. Responde **al apoyar el dedo** (se enciende y vibra) y escribe al levantarlo; mantenerla da su acento (á, é, ñ…) y el
/// borrado se repite mientras se mantenga. Cada tecla atiende a su dedo: se puede escribir con los dos pulgares a la vez. Toda su caja
/// (también el hueco de alrededor del dibujo) cuenta como la tecla.
class _Key extends StatefulWidget {
  const _Key({required this.spec, required this.keyboard, this.small = false});

  final _KeySpec spec;
  final KyoraKeyboard keyboard;
  final bool small;

  @override
  State<_Key> createState() => _KeyState();
}

class _KeyState extends State<_Key> {
  int? _pointer;
  bool _alternated = false;
  Timer? _hold;
  Timer? _repeat;

  static const holdDelay = Duration(milliseconds: 380);
  static const repeatEvery = Duration(milliseconds: 55);

  String get _char {
    final ch = widget.spec.char;
    final kb = widget.keyboard;
    return kb.shift != KeyboardShift.off && kb.page == KeyboardPage.letters ? ch.toUpperCase() : ch;
  }

  String? get _alternate {
    final alt = _alternates[widget.spec.char];
    if (alt == null) return null;
    final kb = widget.keyboard;
    return kb.shift != KeyboardShift.off && kb.page == KeyboardPage.letters ? alt.toUpperCase() : alt;
  }

  void _down(PointerDownEvent e) {
    if (_pointer != null) return;
    _pointer = e.pointer;
    _alternated = false;
    unawaited(HapticFeedback.selectionClick());
    final kb = widget.keyboard;
    switch (widget.spec.kind) {
      case _Kind.backspace:
        kb.backspace();
        _hold = Timer(holdDelay, () => _repeat = Timer.periodic(repeatEvery, (_) => kb.backspace()));
      case _Kind.char:
        if (_alternates.containsKey(widget.spec.char) && GestureScope.read(context).isOn(Gesture.keyAccentHold)) {
          _hold = Timer(holdDelay, () {
            if (!mounted || _pointer == null) return;
            unawaited(HapticFeedback.mediumImpact());
            setState(() => _alternated = true);
          });
        }
      default:
        break;
    }
    setState(() {});
  }

  void _up(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    final kb = widget.keyboard;
    switch (widget.spec.kind) {
      case _Kind.char:
        // las letras ya salen en mayúscula desde el teclado (insert); los acentos se mandan tal cual
        kb.insert(_alternated ? (_alternate ?? widget.spec.char) : widget.spec.char);
      case _Kind.shift:
        kb.toggleShift(lockOnDouble: GestureScope.read(context).isOn(Gesture.keyDoubleShift));
      case _Kind.page:
        kb.togglePage();
      case _Kind.space:
        kb.space();
      case _Kind.enter:
        kb.enter();
      case _Kind.backspace:
        break;
    }
    _release();
  }

  void _cancel(PointerCancelEvent e) {
    if (e.pointer == _pointer) _release();
  }

  void _release() {
    _hold?.cancel();
    _repeat?.cancel();
    _hold = _repeat = null;
    _pointer = null;
    _alternated = false;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _hold?.cancel();
    _repeat?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final kb = widget.keyboard;
    final spec = widget.spec;
    final pressed = _pointer != null;
    final special = spec.kind != _Kind.char && spec.kind != _Kind.space;
    final primary = spec.kind == _Kind.enter || (spec.kind == _Kind.shift && kb.shift != KeyboardShift.off);
    final Widget face = switch (spec.kind) {
      _Kind.char => Stack(
        alignment: Alignment.center,
        children: [
          Text(
            _alternated ? (_alternate ?? _char) : _char,
            style: Holo.text(size: widget.small ? 17 : 22, color: widget.small ? c.dim : c.ink, weight: FontWeight.w500),
          ),
          if (_alternate != null && !_alternated)
            Positioned(top: 3, right: 6, child: Text(_alternate!, style: Holo.text(size: 10, color: c.dim))),
        ],
      ),
      _Kind.shift => Icon(kb.shift == KeyboardShift.lock ? Icons.keyboard_capslock_rounded : Icons.arrow_upward_rounded, size: 22, color: primary ? c.accent : c.ink),
      _Kind.backspace => Icon(Icons.backspace_outlined, size: 21, color: c.ink),
      _Kind.page => Text(kb.page == KeyboardPage.letters ? '?123' : 'ABC', style: Holo.label(size: 11.5, color: c.ink, glow: false)),
      _Kind.space => Text('ESPACIO', style: Holo.label(size: 9.5, color: c.dim, glow: false)),
      _Kind.enter => Icon(kb.newline ? Icons.keyboard_return_rounded : Icons.send_rounded, size: 21, color: c.accent),
    };
    return Listener(
      key: Key('key-${spec.kind.name}${spec.kind == _Kind.char ? '-${spec.char}' : ''}'),
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerUp: _up,
      onPointerCancel: _cancel,
      child: Padding(
        padding: const EdgeInsets.all(2.5),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 60),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            color: c.accent.withValues(alpha: pressed ? 0.34 : (special || primary ? 0.15 : 0.07)),
            border: Border.all(color: c.accent.withValues(alpha: pressed || primary ? 0.95 : 0.32), width: pressed ? 1.4 : 1),
            boxShadow: pressed ? [BoxShadow(color: c.accent.withValues(alpha: 0.45), blurRadius: 14, spreadRadius: -2)] : null,
          ),
          child: FittedBox(fit: BoxFit.scaleDown, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: face)),
        ),
      ),
    );
  }
}

/// El centro: el rótulo del campo, **el texto que se escribe** (con el cursor; tocar el texto mueve el cursor y dos toques lo seleccionan
/// todo) y una fila de herramientas (mover el cursor, copiar, pegar, cerrar el teclado).
class _Center extends StatelessWidget {
  const _Center({required this.keyboard, this.caption});

  final KyoraKeyboard keyboard;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      key: const Key('keyboard-center'),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      decoration: BoxDecoration(
        color: Holo.deep,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.accent.withValues(alpha: 0.55)),
        boxShadow: [BoxShadow(color: c.accent.withValues(alpha: 0.18), blurRadius: 18, spreadRadius: -4)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  keyboard.notice ?? (keyboard.listening ? 'Escuchando… habla' : (caption ?? 'Escribiendo')).toUpperCase(),
                  key: const Key('keyboard-caption'),
                  maxLines: keyboard.notice == null ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: keyboard.notice == null
                      ? Holo.label(size: 10.5, color: c.accent, glow: false)
                      : Holo.text(size: 12, color: c.warn, weight: FontWeight.w600),
                ),
              ),
              if (keyboard.shift == KeyboardShift.lock) Text('MAYÚS', style: Holo.label(size: 9, color: c.accent, glow: false)),
              // dictar: siempre a mano, en cualquier campo; cada vez escribe donde está el cursor
              if (keyboard.canDictate)
                _Tool(
                  key: const Key('kb-mic'),
                  icon: keyboard.listening ? Icons.mic_rounded : Icons.mic_none_rounded,
                  active: keyboard.listening,
                  onTap: () => unawaited(keyboard.toggleDictation()),
                ),
            ],
          ),
          SizedBox(height: keyboard.canDictate ? 4 : 8),
          Expanded(child: _Mirror(keyboard: keyboard, hint: caption)),
          const SizedBox(height: 6),
          Row(
            children: [
              _Tool(key: const Key('kb-left'), icon: Icons.chevron_left_rounded, onTap: () => keyboard.moveCursor(-1), repeat: true),
              _Tool(key: const Key('kb-right'), icon: Icons.chevron_right_rounded, onTap: () => keyboard.moveCursor(1), repeat: true),
              const Spacer(),
              if (!keyboard.obscure) _Tool(key: const Key('kb-copy'), icon: Icons.copy_rounded, onTap: () => unawaited(keyboard.copy())),
              _Tool(key: const Key('kb-paste'), icon: Icons.content_paste_rounded, onTap: () => unawaited(keyboard.paste())),
              _Tool(key: const Key('kb-close'), icon: Icons.keyboard_hide_rounded, onTap: keyboard.close),
            ],
          ),
        ],
      ),
    );
  }
}

/// Un botón pequeño de la fila de herramientas del centro (con `repeat`, se repite mientras se mantenga).
class _Tool extends StatefulWidget {
  const _Tool({super.key, required this.icon, required this.onTap, this.repeat = false, this.active = false});

  final IconData icon;
  final VoidCallback onTap;
  final bool repeat;

  /// Encendido (el micrófono mientras escucha).
  final bool active;

  @override
  State<_Tool> createState() => _ToolState();
}

class _ToolState extends State<_Tool> {
  Timer? _hold;
  Timer? _repeat;
  bool _down = false;

  void _stop() {
    _hold?.cancel();
    _repeat?.cancel();
    _hold = _repeat = null;
    if (mounted) setState(() => _down = false);
  }

  @override
  void dispose() {
    _hold?.cancel();
    _repeat?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) {
        setState(() => _down = true);
        unawaited(HapticFeedback.selectionClick());
        widget.onTap();
        if (widget.repeat) _hold = Timer(const Duration(milliseconds: 380), () => _repeat = Timer.periodic(const Duration(milliseconds: 70), (_) => widget.onTap()));
      },
      onPointerUp: (_) => _stop(),
      onPointerCancel: (_) => _stop(),
      child: Container(
        width: 44,
        height: 36,
        margin: const EdgeInsets.only(left: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color: c.accent.withValues(alpha: _down || widget.active ? 0.3 : 0.08),
          border: Border.all(color: c.accent.withValues(alpha: _down || widget.active ? 0.9 : 0.3)),
          boxShadow: widget.active ? [BoxShadow(color: c.accent.withValues(alpha: 0.5), blurRadius: 12, spreadRadius: -2)] : null,
        ),
        child: Icon(widget.icon, size: 20, color: widget.active ? c.accent : c.ink),
      ),
    );
  }
}

/// El texto del campo, pintado con su selección y el cursor parpadeando. Las contraseñas van en puntos.
class _Mirror extends StatefulWidget {
  const _Mirror({required this.keyboard, this.hint});

  final KyoraKeyboard keyboard;
  final String? hint;

  @override
  State<_Mirror> createState() => _MirrorState();
}

class _MirrorState extends State<_Mirror> with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000))..repeat();
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _blink.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final kb = widget.keyboard;
    final value = kb.value;
    final text = kb.obscure ? '•' * value.text.length : value.text;
    final style = Holo.text(size: 19, color: c.ink, height: 1.35);
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.ltr)..layout(maxWidth: box.maxWidth);
        final selection = value.selection.isValid ? value.selection : TextSelection.collapsed(offset: value.text.length);
        final caret = painter.getOffsetForCaret(TextPosition(offset: selection.extentOffset.clamp(0, text.length)), Rect.zero);
        final height = math.max(painter.height + 8, box.maxHeight);
        // que el cursor quede a la vista
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!_scroll.hasClients) return;
          final top = _scroll.offset, bottom = top + box.maxHeight;
          final lineHeight = style.fontSize! * style.height!;
          if (caret.dy < top) {
            _scroll.jumpTo(caret.dy);
          } else if (caret.dy + lineHeight > bottom) {
            _scroll.jumpTo(math.min(_scroll.position.maxScrollExtent, caret.dy + lineHeight - box.maxHeight));
          }
        });
        return SingleChildScrollView(
          controller: _scroll,
          child: GestureDetector(
            key: const Key('keyboard-mirror'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => kb.setCursor(painter.getPositionForOffset(d.localPosition).offset),
            onDoubleTap: GestureScope.of(context).isOn(Gesture.keyDoubleTapSelectAll) ? kb.selectAll : null,
            child: SizedBox(
              width: box.maxWidth,
              height: height,
              child: Stack(
                children: [
                  if (text.isEmpty && widget.hint != null) Text(widget.hint!, style: style.copyWith(color: c.dim.withValues(alpha: 0.6))),
                  AnimatedBuilder(
                    animation: _blink,
                    builder: (context, _) => CustomPaint(
                      size: Size(box.maxWidth, height),
                      painter: _MirrorPainter(
                        painter: painter,
                        selection: selection,
                        caret: caret,
                        caretOn: _blink.value < 0.55,
                        lineHeight: style.fontSize! * style.height!,
                        accent: c.accent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MirrorPainter extends CustomPainter {
  _MirrorPainter({required this.painter, required this.selection, required this.caret, required this.caretOn, required this.lineHeight, required this.accent});

  final TextPainter painter;
  final TextSelection selection;
  final Offset caret;
  final bool caretOn;
  final double lineHeight;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (!selection.isCollapsed) {
      final paint = Paint()..color = accent.withValues(alpha: 0.32);
      for (final box in painter.getBoxesForSelection(selection)) {
        canvas.drawRect(box.toRect(), paint);
      }
    }
    painter.paint(canvas, Offset.zero);
    if (selection.isCollapsed && caretOn) {
      canvas.drawRect(Rect.fromLTWH(caret.dx, caret.dy + 2, 2, lineHeight - 4), Paint()..color = accent);
    }
  }

  @override
  bool shouldRepaint(_MirrorPainter old) => true;
}
