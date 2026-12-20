import 'package:flutter/material.dart';

import '../../theme.dart';
import '../cyber/cyber_occupancy.dart';
import '../holo/holo_background.dart';
import 'device_shell.dart';
import 'section_motion.dart';

/// Toda la app dentro de la pantalla: el fondo del holograma y lo de dentro (el acceso, las secciones y lo que se abra encima).
class AppBackdrop extends StatefulWidget {
  const AppBackdrop({super.key, required this.child});

  final Widget child;

  @override
  State<AppBackdrop> createState() => _AppBackdropState();
}

class _AppBackdropState extends State<AppBackdrop> {
  /// Lo que las pantallas ocupan de la retícula (lo usan algunas pantallas del estilo anterior para colocarse).
  final _occupancy = CellOccupancy();

  @override
  void dispose() {
    _occupancy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CellOccupancyScope(
    occupancy: _occupancy,
    child: DeviceShell(key: const Key('app-backdrop'), screen: widget.child),
  );
}

/// El fondo de una pantalla: siempre el del holograma (no hay fondo de pantalla que elegir).
class BackdropLayers extends StatelessWidget {
  const BackdropLayers({super.key});

  @override
  Widget build(BuildContext context) => const HoloBackground(key: Key('screen-backdrop'));
}

/// Una pantalla empujada (una carpeta, un visor, un detalle) con la transición de la app (`mobileTransition`).
class QuickPageRoute<T> extends MaterialPageRoute<T> {
  QuickPageRoute({required super.builder});

  @override
  Duration get transitionDuration => SectionMotion.routeIn;

  @override
  Duration get reverseTransitionDuration => SectionMotion.routeOut;
}

/// Cómo llegan las pantallas empujadas (detalle de tarea, álbum, registro…): con la transición de Merida (`mobileTransition`), la misma que el
/// cambio de sección. Sin el estilo Cyber llevan además su propio fondo detrás.
class LayerPageTransitions extends PageTransitionsBuilder {
  const LayerPageTransitions();

  @override
  Duration get transitionDuration => SectionMotion.routeIn;

  @override
  Duration get reverseTransitionDuration => SectionMotion.routeOut;

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext? context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    final body = mobileTransition(animation, secondaryAnimation, child);
    if (cyberStyle || route.isFirst) return body;
    return Stack(fit: StackFit.expand, children: [const BackdropLayers(), body]);
  }
}
