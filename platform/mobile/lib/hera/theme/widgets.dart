/// Las piezas visuales de HERA: tarjetas, filas, fichas de filtro, botones, avisos y diálogos.
library;

import 'dart:io';

import 'package:flutter/material.dart';

import 'theme.dart';

export 'theme.dart';

/// Una tarjeta redondeada (blanca, o de arena con [sand]).
class HeraCard extends StatelessWidget {
  const HeraCard({super.key, required this.child, this.sand = false, this.color, this.padding = const EdgeInsets.all(12), this.onTap, this.radius = 16});

  final Widget child;
  final bool sand;
  final Color? color;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: BorderSide(color: sand ? Hc.sandLine : Hc.line));
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [BoxShadow(color: Hc.palette.shadow, blurRadius: 14, offset: const Offset(0, 4))],
      ),
      child: Material(
        color: color ?? (sand ? Hc.sand : Hc.surface),
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? Padding(padding: padding, child: child) : InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      ),
    );
  }
}

/// Varias filas en una sola tarjeta, separadas por una línea.
class HeraList extends StatelessWidget {
  const HeraList({super.key, required this.children, this.sand = false});

  final List<Widget> children;
  final bool sand;

  @override
  Widget build(BuildContext context) => HeraCard(
    sand: sand,
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: sand ? Hc.sandLine : Hc.line),
          children[i],
        ],
      ],
    ),
  );
}

/// Una fila: algo a la izquierda, título y detalle, y algo a la derecha.
class HeraRow extends StatelessWidget {
  const HeraRow({super.key, this.leading, required this.title, this.caption, this.subtitle, this.trailing, this.onTap, this.onLongPress, this.selected = false, this.titleColor});

  final Widget? leading;
  final String title;

  /// Una línea pequeña bajo el título (el nombre original de una tele renombrada).
  final String? caption;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final Color? titleColor;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? Hc.pink : Colors.transparent,
    child: InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 12)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(14, weight: 700, color: titleColor ?? Hc.ink)),
                  if (caption != null) Text(caption!, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(10, color: Hc.muted)),
                  if (subtitle != null) Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(12, color: Hc.muted)),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ],
        ),
      ),
    ),
  );
}

/// El cuadrito con un icono que va a la izquierda de las filas.
class HeraIconBox extends StatelessWidget {
  const HeraIconBox(this.icon, {super.key, this.color, this.iconColor, this.size = 40}) : _tone = _Tone.soft;

  /// El mismo, en vino.
  const HeraIconBox.wine(this.icon, {super.key, this.size = 40}) : _tone = _Tone.wine, color = null, iconColor = null;

  const HeraIconBox.sand(this.icon, {super.key, this.size = 40}) : _tone = _Tone.sand, color = null, iconColor = null;

  const HeraIconBox.dark(this.icon, {super.key, this.size = 40}) : _tone = _Tone.dark, color = null, iconColor = null;

  final IconData icon;
  final Color? color;
  final Color? iconColor;
  final double size;
  final _Tone _tone;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (_tone) {
      _Tone.soft => (Hc.pink, Hc.wine),
      _Tone.wine => (Hc.wine, Hc.onWine),
      _Tone.sand => (Hc.sand, Hc.ink),
      _Tone.dark => (Hc.dark, Hc.sand),
    };
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color ?? background, borderRadius: BorderRadius.circular(size * 0.3)),
      child: Icon(icon, color: iconColor ?? foreground, size: size * 0.48),
    );
  }
}

enum _Tone { soft, wine, sand, dark }

/// Una ficha de filtro («Todos», «PDF»…).
class HeraChip extends StatelessWidget {
  const HeraChip({super.key, required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? Hc.wine : Hc.sand,
    shape: StadiumBorder(side: BorderSide(color: selected ? Hc.wine : Hc.sandLine)),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Text(label, style: hBody(12, weight: 700, color: selected ? Hc.onWine : Hc.ink)),
      ),
    ),
  );
}

/// Una tira de fichas que se desliza si no caben.
class HeraChips extends StatelessWidget {
  const HeraChips({super.key, required this.labels, required this.selected, required this.onSelected});

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Padding(padding: const EdgeInsets.only(right: 8), child: HeraChip(label: labels[i], selected: i == selected, onTap: () => onSelected(i))),
      ],
    ),
  );
}

/// Un botón en forma de píldora: vino (principal), arena ([soft]) o rosado ([pink]).
class HeraButton extends StatelessWidget {
  const HeraButton({super.key, required this.label, required this.onTap, this.icon, this.soft = false, this.pink = false, this.dark = false, this.small = false, this.expand = false});

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool soft;
  final bool pink;
  final bool dark;
  final bool small;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final color = soft ? Hc.sand : pink ? Hc.pink : dark ? Hc.dark : Hc.wine;
    final ink = soft ? Hc.ink : pink ? Hc.wine : Hc.onWine;
    final text = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(small ? 12 : 14, weight: 700, color: ink));
    return Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: Material(
        color: color,
        shape: StadiumBorder(side: BorderSide(color: soft ? Hc.sandLine : color)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: small ? 12 : 18, vertical: small ? 7 : 13),
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[Icon(icon, size: small ? 14 : 18, color: ink), const SizedBox(width: 6)],
                Flexible(child: text),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Un botón redondo (los del reproductor y los de abajo).
class HeraRoundButton extends StatelessWidget {
  const HeraRoundButton({super.key, required this.icon, required this.onTap, this.filled = false, this.size = 40, this.tooltip, this.color, this.iconColor});

  final IconData icon;
  final VoidCallback? onTap;
  final bool filled;
  final double size;
  final String? tooltip;
  final Color? color;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: color ?? (filled ? Hc.wine : Hc.surface),
      shape: CircleBorder(side: BorderSide(color: filled ? Hc.wine : Hc.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(width: size, height: size, child: Icon(icon, size: size * 0.45, color: iconColor ?? (filled ? Hc.onWine : Hc.ink))),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// El número de avisos, en un círculo vino.
class HeraBadge extends StatelessWidget {
  const HeraBadge(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
    padding: const EdgeInsets.symmetric(horizontal: 5),
    decoration: ShapeDecoration(color: Hc.wine, shape: StadiumBorder()),
    child: Center(widthFactor: 1, heightFactor: 1, child: Text('$count', style: hBody(11, weight: 700, color: Hc.onWine))),
  );
}

/// El título de un bloque, con su número y algo a la derecha.
class HeraSection extends StatelessWidget {
  const HeraSection(this.title, {super.key, this.badge, this.trailing, this.big = false});

  final String title;
  final int? badge;
  final Widget? trailing;
  final bool big;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Row(
            children: [
              // si no cabe junto a lo de la derecha, baja a una segunda línea
              Flexible(child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: hTitle(big ? 18 : 15))),
              if (badge != null && badge! > 0) ...[const SizedBox(width: 8), HeraBadge(badge!)],
            ],
          ),
        ),
        const SizedBox(width: 8),
        ?trailing,
      ],
    ),
  );
}

/// Un enlace pequeño de texto («Ver todos», «Carpeta /Música»).
class HeraLink extends StatelessWidget {
  const HeraLink(this.label, {super.key, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(8),
    child: Padding(padding: const EdgeInsets.all(4), child: Text(label, style: hBody(12, weight: 700, color: Hc.wine))),
  );
}

/// La foto de la persona (la que eligió) o sus iniciales.
class HeraAvatar extends StatelessWidget {
  const HeraAvatar({super.key, required this.name, this.imagePath, this.size = 36});

  final String name;
  final String? imagePath;
  final double size;

  static String initials(String name) {
    final words = name.trim().split(RegExp(r'[\s._-]+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return 'H';
    final first = words.first.characters.first;
    final second = words.length > 1 ? words[1].characters.first : '';
    return '$first$second'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final letters = Center(child: Text(initials(name), style: hTitle(size * 0.36, color: Hc.wine)));
    final path = imagePath;
    // el aro es solo para las iniciales: la foto llena el círculo entero
    final initialsCircle = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: Hc.sand, shape: BoxShape.circle, border: Border.all(color: Hc.wine, width: 1.5)),
      child: letters,
    );
    if (path == null || path.isEmpty) return initialsCircle;
    return ClipOval(child: Image.file(File(path), width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => initialsCircle));
  }
}

/// Lo que se ve cuando no hay nada que enseñar.
class HeraEmpty extends StatelessWidget {
  const HeraEmpty({super.key, required this.icon, required this.text, this.action, this.onAction});

  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => HeraCard(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
    child: SizedBox(
      width: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          HeraIconBox(icon, size: 48),
          const SizedBox(height: 10),
          Text(text, textAlign: TextAlign.center, style: hBody(13, color: Hc.muted)),
          if (action != null) ...[const SizedBox(height: 14), HeraButton(label: action!, onTap: onAction, small: true)],
        ],
      ),
    ),
  );
}

/// Un aviso corto abajo.
void heraToast(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 3)));
}

/// «¿Seguro?». `true` si se confirma.
Future<bool> heraConfirm(BuildContext context, {required String title, required String message, String accept = 'Aceptar'}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(accept)),
      ],
    ),
  );
  return answer == true;
}

/// Pide un texto (nombre de carpeta, nombre nuevo…). `null` si se cancela o se deja vacío.
Future<String?> heraAskText(BuildContext context, {required String title, String initial = '', String hint = '', String accept = 'Guardar', TextInputType? keyboard}) async {
  final answer = await showDialog<String>(context: context, builder: (context) => _AskText(title: title, initial: initial, hint: hint, accept: accept, keyboard: keyboard));
  final clean = answer?.trim();
  return clean == null || clean.isEmpty ? null : clean;
}

class _AskText extends StatefulWidget {
  const _AskText({required this.title, required this.initial, required this.hint, required this.accept, this.keyboard});

  final String title;
  final String initial;
  final String hint;
  final String accept;
  final TextInputType? keyboard;

  @override
  State<_AskText> createState() => _AskTextState();
}

class _AskTextState extends State<_AskText> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void initState() {
    super.initState();
    // al renombrar, se selecciona el nombre sin la extensión
    final dot = widget.initial.lastIndexOf('.');
    _controller.selection = TextSelection(baseOffset: 0, extentOffset: dot > 0 ? dot : widget.initial.length);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      keyboardType: widget.keyboard,
      decoration: InputDecoration(hintText: widget.hint),
      onSubmitted: (value) => Navigator.pop(context, value),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
      FilledButton(onPressed: () => Navigator.pop(context, _controller.text), child: Text(widget.accept)),
    ],
  );
}
