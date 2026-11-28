import 'package:flutter/material.dart';

import 'pixel_glyph.dart';

/// Una sección de la app: su icono y su nombre (lo que enseña el menú circular) y la pantalla que se ve.
class AppSection {
  const AppSection({required this.id, required this.icon, required this.label, required this.builder, this.glyph, this.inMenu = true});

  /// Con esto se encuentra su botón en el menú (`radial-<id>`) y se salta a ella (`SectionHost.goTo`).
  final String id;
  final IconData icon;
  final String label;
  final WidgetBuilder builder;

  /// Su icono de puntos en el menú circular (sin él, `icon`).
  final PixelGlyph? glyph;

  /// Sale en el menú de funciones. Sin esto (como el Reloj) no hay entrada en el menú, pero a la sección se llega igual (`SectionHost.goTo`).
  final bool inMenu;
}

/// Una opción del menú circular que no es una sección sino una acción (por ejemplo, abrir la hoja de Configuración).
class NavAction {
  const NavAction({required this.id, required this.icon, required this.label, required this.run, this.glyph, this.small = false, this.shortcut = false});

  final String id;
  final IconData icon;
  final String label;

  /// En el mosaico de funciones (CyberKyora) va en un cuadro pequeño (1 × 1); si no, en uno ancho.
  final bool small;

  /// Es un **atajo** (una ficha de Configuración, el Wi-Fi, la voz…): solo sale en el mosaico de CyberKyora, no en el anillo de siempre.
  final bool shortcut;

  /// Su icono de puntos en el menú circular (sin él, `icon`).
  final PixelGlyph? glyph;

  /// Lo que hace al elegirla; recibe el contexto de la sección que se ve.
  final void Function(BuildContext context) run;
}
