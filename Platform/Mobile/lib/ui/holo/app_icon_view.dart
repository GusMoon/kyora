import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../state/app_icons_controller.dart';
import '../../theme.dart';
import 'holo_app_icon.dart';
import 'holo_pack.dart';

/// Pone los iconos elegidos al alcance de quien dibuja el icono de una app (sin pasarlos por cada pantalla). Sin esto, todas van con el suyo.
class AppIconsScope extends InheritedNotifier<AppIconsController> {
  const AppIconsScope({super.key, super.notifier, required super.child});

  static AppIconsController? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppIconsScope>()?.notifier;
}

/// El icono de una app: el que se le puso del paquete de Mobile (en una ficha de holograma) o, si no tiene, el suyo de siempre teñido del
/// acento. Es el único sitio que dibuja iconos de apps, así lo elegido se ve igual en la barra, en la cuadrícula y en los listados.
class AppIconView extends StatelessWidget {
  const AppIconView({super.key, required this.package, required this.label, required this.bytes, this.size = 44, this.reflection = false, this.boxed = true, this.pack = false});

  final String package;
  final String label;
  final Uint8List bytes;
  final double size;
  final bool reflection;

  /// Con su ficha (`false`: el dibujo suelto, translúcido y con halo de neón, como en la barra de abajo).
  final bool boxed;

  /// Siempre con un icono del paquete (la barra de abajo): el elegido o, si no hay, el que le va por su nombre.
  final bool pack;

  @override
  Widget build(BuildContext context) {
    final glyph = AppIconsScope.maybeOf(context)?.glyphFor(package, label) ?? (pack ? AppIconsController.suggest(package, label) : null);
    if (glyph == null) return HoloAppIcon(bytes: bytes, size: size, reflection: reflection, translucent: !boxed);
    return PackTile(glyph: glyph, size: size, reflection: reflection, boxed: boxed);
  }
}

/// Un icono del paquete dentro de su ficha: un cuadrado de esquinas redondeadas con filo luminoso y el dibujo dentro.
class PackTile extends StatelessWidget {
  const PackTile({super.key, required this.glyph, this.size = 44, this.reflection = false, this.selected = false, this.boxed = true});

  final PackGlyph glyph;
  final double size;
  final bool reflection;
  final bool selected;

  /// Con la ficha (`false`: solo el dibujo, translúcido y con halo de neón).
  final bool boxed;

  @override
  Widget build(BuildContext context) {
    final accent = context.colors.accent;
    if (!boxed) {
      return RepaintBoundary(
        child: HoloAppIcon.neon(
          size: size,
          tint: accent,
          glyph: SizedBox.square(
            dimension: size,
            child: Center(child: HoloPackIcon(glyph, size: size * 0.82, color: Color.lerp(accent, Colors.white, 0.35)!.withValues(alpha: 0.82), stroke: 1.6)),
          ),
        ),
      );
    }
    final tile = SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.26),
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [accent.withValues(alpha: 0.2), accent.withValues(alpha: 0.05)]),
          border: Border.all(color: accent.withValues(alpha: selected ? 1 : 0.6), width: selected ? 1.6 : 1),
        ),
        child: Center(child: HoloPackIcon(glyph, size: size * 0.62, color: Color.lerp(accent, Colors.white, 0.3), stroke: 1.5, glow: size >= 30)),
      ),
    );
    return HoloAppIcon.decorate(glyph: tile, size: size, tint: accent, reflection: reflection);
  }
}
