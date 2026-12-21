/// La app HERA: el acceso la primera vez y, después, las pantallas.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'state/heraState.dart';
import 'theme/theme.dart';
import 'theme/widgets.dart';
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
    Hc.palette = _palette();
    SystemChrome.setSystemUIOverlayStyle(heraOverlay);
    _state.settings.addListener(_applyTheme);
    // habiendo terminado de entrar antes en este teléfono (lo local funciona sin internet). Una sesión a medias, sin el código
    // canjeado, no cuenta.
    _inside = _state.settings.userId != null || _state.settings.withoutAccount;
    if (_inside) _state.start();
  }

  HeraPalette _palette() {
    final dark = switch (_state.settings.themeMode) {
      'dark' => true,
      'light' => false,
      _ => WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark,
    };
    return dark ? HeraPalette.night : HeraPalette.light;
  }

  /// Pone el modo que toca. Los colores se leen al dibujar, así que hay que redibujarlo todo (también lo `const`), sin perder la pantalla.
  void _applyTheme() {
    final next = _palette();
    if (identical(next, Hc.palette) || !mounted) return;
    Hc.palette = next;
    SystemChrome.setSystemUIOverlayStyle(heraOverlay);
    setState(() {});
    void redraw(Element element) {
      element.markNeedsBuild();
      element.visitChildren(redraw);
    }

    (context as Element).visitChildren(redraw);
  }

  @override
  void didChangePlatformBrightness() => _applyTheme();

  void _entered() {
    setState(() => _inside = true);
    _state.start();
  }

  /// «Usar sin cuenta»: se entra y se recuerda para la próxima vez.
  Future<void> _withoutAccount() async {
    await _state.settings.setWithoutAccount(true);
    if (!mounted) return;
    _entered();
  }

  /// Desde el uso sin cuenta, volver a la pantalla de entrada para poner el correo.
  void _signIn() {
    _navigator.currentState?.popUntil((route) => route.isFirst);
    setState(() => _inside = false);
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
    _state.settings.removeListener(_applyTheme);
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
      child: HeraSession(signOut: _signOut, signIn: _signIn, child: child!),
    ),
    home: !_inside
        ? LoginScreen(onEntered: _entered, onWithoutAccount: () => unawaited(_withoutAccount()))
        // la primera vez se pregunta por la ubicación, diciendo para qué es
        : (_state.location.needsAsking ? LocationConsentScreen(onDone: () => setState(() {})) : const HeraShell()),
  );
}

/// Para cerrar sesión desde Configuración.
class HeraSession extends InheritedWidget {
  const HeraSession({super.key, required this.signOut, required this.signIn, required super.child});

  final Future<void> Function() signOut;

  /// Sin cuenta: vuelve a la pantalla de entrada.
  final VoidCallback signIn;

  static HeraSession of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<HeraSession>()!;

  @override
  bool updateShouldNotify(HeraSession old) => false;
}
