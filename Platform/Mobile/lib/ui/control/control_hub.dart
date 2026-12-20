/// La sección **Control**: primero los **dispositivos** (la PC y las televisiones de la Wi-Fi, cada uno un holograma con su nombre) y, al
/// elegir uno, su consola: la de la PC (`control_section.dart`) o el mando de la tele (`tv/tv_console.dart`).
///
/// Al entrar busca televisiones en la Wi-Fi. «Atrás» vuelve de la consola a los dispositivos y de ahí sale al inicio de la app.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/tv/screen_cast.dart';
import '../../data/tv/tv_device.dart';
import '../../data/tv/tv_driver.dart';
import '../../data/tv/wake_on_lan.dart';
import '../../state/bridge_controller.dart';
import '../../state/control_controller.dart';
import '../../state/tv_controller.dart';
import '../../state/tv_directory.dart';
import 'control_section.dart';
import 'device_models.dart';
import 'devices_hub.dart';
import 'tv/tv_console.dart';

/// El id con que la PC sale en la cuadrícula.
const pcDeviceId = 'pc';

class ControlSection extends StatefulWidget {
  const ControlSection({super.key, required this.pc, required this.bridge, required this.tvs, this.cast = const NoScreenCast(), this.tvDriverFactory, this.waker});

  /// El Control de la PC.
  final ControlController pc;

  /// De dónde sale si la PC está encendida.
  final BridgeController bridge;

  /// Las televisiones conocidas y la búsqueda.
  final TvDirectory tvs;
  final ScreenCast cast;

  /// Cómo se habla con cada tele y cómo se enciende (en las pruebas, falsos).
  final TvDriverFactory? tvDriverFactory;
  final TvWaker? waker;

  @override
  State<ControlSection> createState() => _ControlSectionState();
}

class _ControlSectionState extends State<ControlSection> {
  /// Lo que está abierto: `pcDeviceId`, el id de una tele o `null` (la cuadrícula).
  String? _open;
  TvController? _tv;
  String _note = '';

  @override
  void initState() {
    super.initState();
    unawaited(widget.tvs.search());
  }

  @override
  void dispose() {
    _tv?.dispose();
    super.dispose();
  }

  HubEntry _pcEntry() {
    final (status, tone) = switch (widget.bridge.presence) {
      PcPresence.online => ('EN LÍNEA', HubTone.on),
      PcPresence.offline || PcPresence.never => ('APAGADA', HubTone.off),
      PcPresence.unknown => ('SIN DATOS', HubTone.warn),
    };
    return HubEntry(id: pcDeviceId, kind: DeviceKind.pc, name: 'Mi PC', status: status, tone: tone, enabled: widget.bridge.pcOnline);
  }

  HubEntry _tvEntry(TvDevice tv) {
    final found = widget.tvs.isFound(tv.id);
    final (status, tone) = found
        ? ('EN LÍNEA', HubTone.on)
        : widget.tvs.searching
        ? ('BUSCANDO…', HubTone.off)
        : ('SIN SEÑAL', HubTone.off);
    // una tele recordada que no contesta se puede abrir igual: para encenderla
    return HubEntry(id: tv.id, kind: DeviceKind.tv, name: tv.name, status: status, tone: tone);
  }

  void _openEntry(HubEntry entry) {
    if (entry.id == pcDeviceId) {
      if (!entry.enabled) {
        setState(() => _note = widget.bridge.pcOnline ? '' : 'La PC está apagada: enciéndela para manejarla desde aquí.');
        return;
      }
      setState(() {
        _note = '';
        _open = pcDeviceId;
      });
      return;
    }
    final device = widget.tvs.byId(entry.id);
    if (device == null) return;
    _tv?.dispose();
    setState(() {
      _note = '';
      _tv = TvController(device, driverFactory: widget.tvDriverFactory, waker: widget.waker ?? UdpWaker(), onDevice: widget.tvs.update);
      _open = device.id;
    });
  }

  void _close() {
    final tv = _tv;
    setState(() {
      _open = null;
      _tv = null;
    });
    // la tele se suelta después de dibujar la cuadrícula (su pantalla aún la está usando en este fotograma)
    if (tv != null) WidgetsBinding.instance.addPostFrameCallback((_) => tv.dispose());
    unawaited(widget.tvs.search());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.tvs, widget.bridge]),
      builder: (context, _) {
        final open = _open;
        if (open == pcDeviceId) return PcConsole(key: const ValueKey('pc-console'), control: widget.pc, onExit: _close);
        final tv = _tv;
        if (open != null && tv != null) return TvConsole(key: ValueKey('tv-console-$open'), control: tv, cast: widget.cast, onExit: _close);
        final entries = [_pcEntry(), for (final tv in widget.tvs.devices) _tvEntry(tv)];
        return Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
          child: DevicesHub(entries: entries, searching: widget.tvs.searching, note: _note, onOpen: _openEntry, onSearch: () => unawaited(widget.tvs.search())),
        );
      },
    );
  }
}
