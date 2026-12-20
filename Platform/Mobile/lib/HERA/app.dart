/// La app HERA: el acceso la primera vez y, después, las pantallas.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'state/hera_state.dart';
import 'theme/theme.dart';
import 'ui/location.dart';
import 'ui/login.dart';
import 'ui/shell.dart';

class HeraApp extends StatefulWidget {
  const HeraApp({super.key, required this.services});

  final HeraServices services;

  @override
  State<HeraApp> createState() => _HeraAppState();
}

class _HeraAppState extends State<HeraApp> with WidgetsBindingObserver {
  late final HeraState _state = HeraState(widget.services);
  final _navigator = GlobalKey<NavigatorState>();
  bool _inside = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // habiendo terminado de entrar antes en este teléfono (lo local funciona sin internet). Una sesión a medias, sin el código
    // canjeado, no cuenta.
    _inside = _state.settings.userId != null;
    if (_inside) _state.start();
  }

  void _entered() {
    setState(() => _inside = true);
    _state.start();
  }

  Future<void> _signOut() async {
    _navigator.currentState?.popUntil((route) => route.isFirst);
    await _state.signOut();
    if (!mounted) return;
    _state.go(HeraTab.all);
    setState(() => _inside = false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_inside) return;
    if (state == AppLifecycleState.resumed) _state.resumed();
    if (state == AppLifecycleState.paused) _state.paused();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'HERA',
    debugShowCheckedModeBanner: false,
    navigatorKey: _navigator,
    theme: heraTheme(),
    locale: const Locale('es'),
    supportedLocales: const [Locale('es')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (context, child) => HeraScope(
      state: _state,
      child: HeraSession(signOut: _signOut, child: child!),
    ),
    home: !_inside
        ? LoginScreen(onEntered: _entered)
        // la primera vez se pregunta por la ubicación, diciendo para qué es
        : (_state.location.needsAsking ? LocationConsentScreen(onDone: () => setState(() {})) : const HeraShell()),
  );
}

/// Para cerrar sesión desde Configuración.
class HeraSession extends InheritedWidget {
  const HeraSession({super.key, required this.signOut, required super.child});

  final Future<void> Function() signOut;

  static HeraSession of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<HeraSession>()!;

  @override
  bool updateShouldNotify(HeraSession old) => false;
}
