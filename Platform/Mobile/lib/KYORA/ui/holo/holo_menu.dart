import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../state/notice_center.dart';
import '../notices/notice_layer.dart';
import 'holo.dart';
import 'holo_icons.dart';
import 'holo_panel.dart';

/// Una opción de un [showHoloMenu].
class HoloMenuItem<T> {
  const HoloMenuItem({required this.value, required this.label, this.glyph, this.danger = false, this.selected = false});

  final T value;
  final String label;
  final HoloGlyph? glyph;

  /// Una acción que borra o no se deshace: va en el color de aviso.
  final bool danger;

  /// Lo que ya está elegido (se marca).
  final bool selected;
}

/// Un menú del holograma: un panel centrado con un título y las opciones una debajo de otra. Devuelve la elegida, o `null` si se cerró.
Future<T?> showHoloMenu<T>(BuildContext context, {required String title, String? subtitle, required List<HoloMenuItem<T>> items}) =>
    showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Cerrar',
      barrierColor: Colors.black.withValues(alpha: 0.55),
      transitionDuration: Holo.fast,
      transitionBuilder: (context, animation, _, child) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(animation), child: child),
      ),
      pageBuilder: (context, _, _) => _HoloMenu<T>(title: title, subtitle: subtitle, items: items),
    );

class _HoloMenu<T> extends StatelessWidget {
  const _HoloMenu({required this.title, required this.subtitle, required this.items});

  final String title;
  final String? subtitle;
  final List<HoloMenuItem<T>> items;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 420, maxHeight: MediaQuery.sizeOf(context).height * 0.86),
        child: Material(
          type: MaterialType.transparency,
          child: HoloPanel(
            key: const Key('holo-menu'),
            padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(title.toUpperCase(), maxLines: 2, overflow: TextOverflow.ellipsis, style: Holo.label(size: 13, color: c.accent)),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                    child: Text(subtitle!, style: Holo.text(size: 14, color: c.dim)),
                  ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    children: [
                      for (final item in items)
                        HoloTap(
                          key: ValueKey('holo-menu-${item.label}'),
                          onTap: () => Navigator.of(context).pop(item.value),
                          builder: (context, pressed) {
                            final color = item.danger ? c.warn : (item.selected ? c.accent : c.ink);
                            return AnimatedContainer(
                              duration: Holo.fast,
                              height: 48,
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              decoration: BoxDecoration(
                                color: pressed ? c.accent.withValues(alpha: 0.16) : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                children: [
                                  if (item.glyph != null) ...[HoloIcon(item.glyph!, size: 20, color: color), const SizedBox(width: 14)],
                                  Expanded(child: Text(item.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 16, color: color))),
                                  if (item.selected) HoloIcon(HoloGlyph.check, size: 18, color: c.accent),
                                ],
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pide un texto (el nombre de una división, de una carpeta…) en un panel del holograma. Devuelve el texto sin espacios de los lados, o
/// `null` si se canceló o quedó vacío.
Future<String?> askHoloText(BuildContext context, {required String title, String hint = '', String initial = '', String confirm = 'Aceptar'}) =>
    showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Cerrar',
      barrierColor: Colors.black.withValues(alpha: 0.55),
      transitionDuration: Holo.fast,
      transitionBuilder: (context, animation, _, child) => FadeTransition(opacity: animation, child: child),
      pageBuilder: (context, _, _) => _HoloTextPrompt(title: title, hint: hint, initial: initial, confirm: confirm),
    );

class _HoloTextPrompt extends StatefulWidget {
  const _HoloTextPrompt({required this.title, required this.hint, required this.initial, required this.confirm});

  final String title;
  final String hint;
  final String initial;
  final String confirm;

  @override
  State<_HoloTextPrompt> createState() => _HoloTextPromptState();
}

class _HoloTextPromptState extends State<_HoloTextPrompt> {
  late final TextEditingController _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() {
    final value = _text.text.trim();
    Navigator.of(context).pop(value.isEmpty ? null : value);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Align(
      alignment: const Alignment(0, -0.5),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Material(
          type: MaterialType.transparency,
          child: HoloPanel(
            key: const Key('holo-prompt'),
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(widget.title.toUpperCase(), style: Holo.label(size: 13, color: c.accent)),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('holo-prompt-field'),
                  controller: _text,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  style: Holo.text(size: 17),
                  decoration: InputDecoration(hintText: widget.hint, isDense: true),
                  onSubmitted: (_) => _done(),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    HoloTextButton(label: 'Cancelar', onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 10),
                    HoloTextButton(key: const Key('holo-prompt-ok'), label: widget.confirm, primary: true, onTap: _done),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Un botón de texto del holograma: el rótulo en mayúsculas en un panel pequeño (`primary` va encendido).
class HoloTextButton extends StatelessWidget {
  const HoloTextButton({super.key, required this.label, this.onTap, this.primary = false, this.glyph, this.danger = false});

  final String label;
  final VoidCallback? onTap;
  final bool primary;
  final HoloGlyph? glyph;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = danger ? c.warn : c.accent;
    return Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: HoloTap(
        onTap: onTap,
        builder: (context, pressed) => HoloPanel(
          color: color,
          active: primary || pressed,
          glow: primary,
          radius: 10,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (glyph != null) ...[HoloIcon(glyph!, size: 18, color: danger ? c.warn : c.ink), const SizedBox(width: 10)],
              Flexible(child: Text(label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 11.5, color: danger ? c.warn : c.ink, glow: false))),
            ],
          ),
        ),
      ),
    );
  }
}

/// Un aviso corto: «No se pudo abrir la app», «División creada»… Sale en la tarjeta flotante de arriba y queda en la campana (ver
/// `showNotice`).
void holoToast(BuildContext context, String message) => showNotice(context, message, kind: _toneOf(message));

/// Los avisos que empiezan por «No se pudo…» o «Error» son de error.
NoticeKind _toneOf(String message) {
  final m = message.toLowerCase();
  return m.startsWith('no se pudo') || m.startsWith('no se puede') || m.startsWith('error') ? NoticeKind.error : NoticeKind.info;
}
