import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme.dart';
import 'hud_frame.dart';
import 'hud_tokens.dart';

/// Cómo está un [HudButton] (los tres de la referencia).
enum HudButtonState {
  /// Con su filo: se puede tocar.
  normal,

  /// Encendido o elegido: **rayado en diagonal** del acento.
  active,

  /// Apagado: cruzado por una X tenue y sin responder.
  disabled,
}

/// Un botón HUD: filo de 1 px con corchetes, la etiqueta en mono mayúscula y, según [state], rayado (activo) o cruzado (apagado). Mide al
/// menos 48 px de alto (un dedo).
class HudButton extends StatelessWidget {
  const HudButton({super.key, required this.label, this.onTap, this.state = HudButtonState.normal, this.icon, this.expand = false, this.semantics});

  final String label;
  final VoidCallback? onTap;
  final HudButtonState state;
  final IconData? icon;

  /// Ocupa todo el ancho que le den.
  final bool expand;

  /// Lo que dice el lector de pantalla (si no, la etiqueta).
  final String? semantics;

  bool get _enabled => state != HudButtonState.disabled && onTap != null;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final active = state == HudButtonState.active;
    final ink = !_enabled && state == HudButtonState.disabled ? c.dim.withValues(alpha: 0.6) : (active ? c.ink : c.ink.withValues(alpha: 0.92));
    final text = Text(label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Hud.mono(color: ink, weight: FontWeight.w500, spacing: 1.8));
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[Icon(icon, size: 18, color: active ? c.accent : ink), const SizedBox(width: 8)],
        Flexible(child: text),
      ],
    );
    return Semantics(
      button: true,
      enabled: _enabled,
      selected: active,
      label: semantics ?? label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _enabled
            ? () {
                HapticFeedback.selectionClick().catchError((Object _) {});
                onTap!();
              }
            : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: CustomPaint(
            painter: _HudButtonPainter(state: state, accent: c.accent, dim: c.dim),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), child: Center(widthFactor: expand ? null : 1, child: content)),
          ),
        ),
      ),
    );
  }
}

class _HudButtonPainter extends CustomPainter {
  const _HudButtonPainter({required this.state, required this.accent, required this.dim});

  final HudButtonState state;
  final Color accent;
  final Color dim;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final edge = Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = Hud.line;
    switch (state) {
      case HudButtonState.active:
        paintHatch(canvas, r.deflate(1), color: accent.withValues(alpha: 0.30));
        canvas.drawRect(r.deflate(0.5), edge);
      case HudButtonState.disabled:
        canvas.drawRect(r.deflate(0.5), edge);
        final x = Paint()..strokeWidth = 1..color = dim.withValues(alpha: 0.35);
        canvas.drawLine(r.topLeft, r.bottomRight, x);
        canvas.drawLine(r.bottomLeft, r.topRight, x);
      case HudButtonState.normal:
        canvas.drawRect(r.deflate(0.5), edge);
    }
  }

  @override
  bool shouldRepaint(covariant _HudButtonPainter old) => old.state != state || old.accent != accent || old.dim != dim;
}

/// Una **etiqueta rellena** del acento con el texto oscuro encima (las de la segunda referencia: «GLOBAL WIRE», «MATCH»).
class HudTag extends StatelessWidget {
  const HudTag(this.text, {super.key, this.color, this.outlined = false});

  final String text;

  /// Su color (si no, el acento).
  final Color? color;

  /// Solo el filo, sin relleno (una etiqueta secundaria).
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bg = color ?? c.accent;
    final on = bg.computeLuminance() > 0.18 ? const Color(0xFF0A0B0D) : Colors.white;
    return DecoratedBox(
      decoration: BoxDecoration(color: outlined ? null : bg, border: Border.all(color: bg.withValues(alpha: outlined ? 0.8 : 1))),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        child: Text(text.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Hud.mono(color: outlined ? bg : on, weight: FontWeight.w700, spacing: 1.2)),
      ),
    );
  }
}

/// Un interruptor HUD: dos casillas («NO» · «SÍ») y la elegida rayada. Se toca entero.
class HudSwitch extends StatelessWidget {
  const HudSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final enabled = onChanged != null;
    return Semantics(
      toggled: value,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick().catchError((Object _) {});
                onChanged!(!value);
              }
            : null,
        child: SizedBox(
          width: 64,
          height: 48,
          child: Center(
            child: CustomPaint(
              size: const Size(64, 28),
              painter: _SwitchPainter(value: value, accent: c.accent, ink: c.ink, enabled: enabled),
            ),
          ),
        ),
      ),
    );
  }
}

class _SwitchPainter extends CustomPainter {
  const _SwitchPainter({required this.value, required this.accent, required this.ink, required this.enabled});

  final bool value;
  final Color accent;
  final Color ink;
  final bool enabled;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final half = size.width / 2;
    final on = Rect.fromLTWH(half, 0, half, size.height);
    final off = Rect.fromLTWH(0, 0, half, size.height);
    canvas.drawRect(r.deflate(0.5), Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = enabled ? Hud.lineStrong : Hud.line);
    if (value) {
      canvas.drawRect(on.deflate(3), Paint()..color = enabled ? accent : accent.withValues(alpha: 0.4));
    } else {
      paintHatch(canvas, off.deflate(3), color: ink.withValues(alpha: enabled ? 0.4 : 0.2), gap: 4);
    }
  }

  @override
  bool shouldRepaint(covariant _SwitchPainter old) => old.value != value || old.accent != accent || old.ink != ink || old.enabled != enabled;
}
