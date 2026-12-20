/// La pregunta de la primera vez: compartir la ubicación, diciendo claro que sirve para rastreo.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/hera_state.dart';
import '../theme/widgets.dart';

/// Lo que se le dice a la persona antes de pedir el permiso (también al volver a encenderlo en Configuración).
const locationNotice =
    'HERA usará tu ubicación para rastreo: si aceptas, el administrador verá dónde está este teléfono en tiempo real, también con la app cerrada '
    'o la pantalla apagada.\n\nMientras se comparte verás un aviso fijo en las notificaciones, y puedes dejar de compartir cuando quieras en Configuración.';

class LocationConsentScreen extends StatefulWidget {
  const LocationConsentScreen({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<LocationConsentScreen> createState() => _LocationConsentScreenState();
}

class _LocationConsentScreenState extends State<LocationConsentScreen> {
  /// Ya dio el permiso: falta «todo el tiempo».
  bool _second = false;
  bool _denied = false;

  Future<void> _accept(HeraState state) async {
    final ok = await state.location.enable();
    if (!mounted) return;
    if (!ok) {
      setState(() => _denied = true);
    } else if (state.location.background) {
      widget.onDone();
    } else {
      setState(() => _second = true);
    }
  }

  Future<void> _later(HeraState state) async {
    await state.location.decline();
    if (mounted) widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    final location = state.location;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: heraOverlay,
      child: Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Hc.bgTop, Hc.bgBottom])),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: ListenableBuilder(
                    listenable: location,
                    builder: (context, _) => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 76,
                          height: 76,
                          decoration: BoxDecoration(color: Hc.wine, borderRadius: BorderRadius.circular(22)),
                          child: const Icon(Icons.location_on_rounded, color: Hc.onWine, size: 40),
                        ),
                        const SizedBox(height: 16),
                        Text(_second ? 'Un paso más' : 'Tu ubicación', textAlign: TextAlign.center, style: hTitle(26, color: Hc.wine)),
                        const SizedBox(height: 14),
                        HeraCard(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            _second
                                ? 'Para que siga funcionando aunque reinicies el teléfono, en la siguiente pantalla elige «Permitir todo el tiempo».'
                                : locationNotice,
                            key: const Key('location-notice'),
                            style: hBody(15),
                          ),
                        ),
                        if (_denied) ...[
                          const SizedBox(height: 12),
                          Text(location.problem ?? '', key: const Key('location-denied'), textAlign: TextAlign.center, style: hBody(13, color: Hc.danger, weight: 700)),
                          HeraLink('Abrir los ajustes del teléfono', onTap: () => unawaited(location.openSettings())),
                        ],
                        const SizedBox(height: 18),
                        HeraButton(
                          key: const Key('location-accept'),
                          label: _second ? 'Permitir todo el tiempo' : 'Aceptar y compartir',
                          expand: true,
                          onTap: location.busy
                              ? null
                              : () async {
                                  if (!_second) {
                                    await _accept(state);
                                  } else {
                                    await location.askBackground();
                                    if (mounted) widget.onDone();
                                  }
                                },
                        ),
                        const SizedBox(height: 10),
                        HeraButton(
                          key: const Key('location-later'),
                          label: _second ? 'Saltar' : 'Ahora no',
                          soft: true,
                          expand: true,
                          onTap: location.busy ? null : () => _second ? widget.onDone() : unawaited(_later(state)),
                        ),
                      ],
                    ),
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
