import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../hud/hud_meters.dart';
import '../../data/system_info.dart';
import '../../state/system_controller.dart';
import '../../state/weather_controller.dart';
import '../../theme.dart';
import '../../util/format.dart';
import '../cyber/cyber_cell.dart';
import '../cyber/cyber_flow.dart';
import '../cyber/cyber_gauge.dart';
import 'cyber_panel.dart';
import 'cut_border.dart';
import 'hack_text.dart';
import 'pixel_glyph.dart';
import 'section_motion.dart';
import 'weather_detail.dart';

/// El tablero de Inicio: la hora, el clima, el estado del sistema (batería, memoria y almacenamiento) y los accesos rápidos (Wi-Fi, datos y Bluetooth).
/// Cada panel aparece en su turno.
///
/// **Tocar la hora** ([onOpenTime]) o **el clima** ([onOpenWeather]) no agranda la tesela: la pantalla de Inicio (`HomePage`) abre esa
/// información a pantalla completa, sin marco, directamente sobre el fondo.
class HomeGrid extends StatelessWidget {
  const HomeGrid({super.key, required this.now, this.weather, this.system, this.onNeedCity, this.onOpenTime, this.onHoldTime, this.onOpenWeather});

  final DateTime now;

  /// El clima. Sin esto el panel dice que no hay.
  final WeatherController? weather;

  /// El estado del teléfono. Sin esto el panel del sistema y los accesos dicen que no hay.
  final SystemController? system;

  /// Se toca el clima cuando falta la ciudad (abre la configuración).
  final VoidCallback? onNeedCity;

  /// Se toca la hora: abre la agenda a pantalla completa. Sin esto la hora no se toca.
  final VoidCallback? onOpenTime;

  /// Se **mantiene pulsada** la hora un instante ([holdTime]): abre el reloj. Sin esto la hora no responde a mantenerla.
  final VoidCallback? onHoldTime;

  /// Lo poco que hay que mantener pulsada la hora para abrir el reloj (casi inmediato).
  static const holdTime = Duration(milliseconds: 120);

  /// Se toca el clima ya cargado: abre el detalle a pantalla completa. Sin esto se abre el detalle en un panel flotante.
  final VoidCallback? onOpenWeather;

  /// El alto de cada fila y el hueco entre paneles.
  static const rowHeight = 176.0;
  static const gap = 10.0;

  /// El tablero mide dos filas y el hueco.
  static const collapsedHeight = rowHeight * 2 + gap;

  /// El hueco entre el tablero y lo que va debajo: con el estilo Cyber no hay (los paneles se tocan, como los cuadros del fondo).
  static double get spacing => cyberStyle ? 0 : gap;

  @override
  Widget build(BuildContext context) {
    // con el estilo Cyber, el tablero son bloques de un `GridFlow` (los arma `HomePage` con `blocks()`, junto al reloj y al reproductor)
    if (cyberStyle) return GridFlow(key: const Key('home-grid'), children: blocks());
    return LayoutBuilder(
      builder: (context, box) {
        final cw = (box.maxWidth - gap) / 2; // ancho de una celda de la cuadrícula
        Widget panel(Rect rect, int order, MotionEdge edge, Widget child) => Positioned.fromRect(
          rect: rect,
          child: FlyIn(edge: edge, order: order, child: CyberPanel(child: child)),
        );

        return SizedBox(
          key: const Key('home-grid'),
          height: collapsedHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              panel(Rect.fromLTWH(0, 0, cw, rowHeight), 0, MotionEdge.left, _TimeTile(now: now, onTap: onOpenTime, onHold: onHoldTime)),
              panel(Rect.fromLTWH(cw + gap, 0, cw, rowHeight), 1, MotionEdge.right, _WeatherTile(controller: weather, onNeedCity: onNeedCity, onOpen: onOpenWeather)),
              panel(Rect.fromLTWH(0, rowHeight + gap, cw, rowHeight), 2, MotionEdge.left, _SystemTile(controller: system)),
              panel(Rect.fromLTWH(cw + gap, rowHeight + gap, cw, rowHeight), 3, MotionEdge.right, _QuickTile(controller: system)),
            ],
          ),
        );
      },
    );
  }

  /// El estilo Cyber: los paneles como **bloques sobre los cuadros del fondo** (`GridFlow`), sin caja ni velo propios —los cuadros del fondo
  /// que ocupan son su contenedor—. La hora y el clima, de 2 × 2 cuadros; la batería, la memoria y el almacenamiento (un medidor circular) y
  /// el Wi-Fi, los datos y el Bluetooth (el cuadro entero es el botón), **cada uno en su cuadrito**, en dos columnas junto a la hora:
  ///
  /// ```
  /// [ HORA  ][BAT][WIFI]
  /// [ HORA  ][RAM][DAT ]
  /// [ CLIMA ][ALM]
  /// [ CLIMA ][ BT ]
  /// ```
  ///
  /// (`GridFlow` los coloca así solo, por el orden de la lista: cada uno en el primer hueco libre.)
  List<GridBlock> blocks() {
    GridBlock big(int order, MotionEdge edge, Widget child) =>
        GridBlock(minCols: 2, maxCols: 2, minRows: 2, order: order, child: FlyIn(edge: edge, order: order, child: child));
    GridBlock small(int order, Widget child) => GridBlock(minCols: 1, maxCols: 1, order: order, child: FlyIn(edge: MotionEdge.right, order: order, child: child));
    final system = this.system;
    return [
      big(0, MotionEdge.left, _TimeTile(now: now, onTap: onOpenTime, onHold: onHoldTime)),
      small(1, _GaugeTile(kind: _Gauge.battery, controller: system)),
      small(1, _QuickCell(kind: _Quick.wifi, controller: system)),
      small(2, _GaugeTile(kind: _Gauge.ram, controller: system)),
      small(2, _QuickCell(kind: _Quick.data, controller: system)),
      big(1, MotionEdge.left, _WeatherTile(controller: weather, onNeedCity: onNeedCity, onOpen: onOpenWeather)),
      small(3, _GaugeTile(kind: _Gauge.storage, controller: system)),
      small(3, _QuickCell(kind: _Quick.bluetooth, controller: system)),
    ];
  }
}

/// La cabecera técnica de un panel: un código corto en mono y el icono.
class _TileHeader extends StatelessWidget {
  const _TileHeader(this.code, {this.glyph});

  final String code;
  final PixelGlyph? glyph;

  @override
  Widget build(BuildContext context) {
    if (cyberStyle) return CyberHeader(code: code.replaceAll('::', '.'), glyph: glyph);
    final c = context.colors;
    return Row(
      children: [
        Expanded(child: HackText(code, maxLines: 1, overflow: TextOverflow.clip, style: TextStyle(fontFamily: monoFont, fontSize: 15, letterSpacing: 1.2, color: c.accent))),
        if (glyph != null) PixelIcon(glyph!, size: 20, color: c.accent),
      ],
    );
  }
}

/// La hora (con su fecha). Con [onTap] se puede tocar: abre la agenda a pantalla completa.
class _TimeTile extends StatelessWidget {
  const _TimeTile({required this.now, this.onTap, this.onHold});

  final DateTime now;
  final VoidCallback? onTap;

  /// Mantenerla pulsada (un instante, [HomeGrid.holdTime]): abre el reloj.
  final VoidCallback? onHold;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final body = Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: GridTileBody(
        header: _TileHeader('SYS::TIME', glyph: onTap == null ? null : PixelGlyphs.calendar),
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(clockText(now), key: const Key('home-time'), style: display(size: 46, color: c.ink, weight: FontWeight.w500).copyWith(height: 1)),
          ),
          const SizedBox(height: 6),
          HackText(longDate(now), textKey: const Key('home-date'), order: 1, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: monoFont, fontSize: 15, color: c.dim)),
          // ronda 18 (HUD): lo que va del día, en 24 segmentos (uno por hora) con su regla
          const SizedBox(height: 8),
          HudBar(key: const Key('home-day-bar'), value: (now.hour * 60 + now.minute) / 1440, segments: 24, height: 6),
        ],
      ),
    );
    if (onTap == null && onHold == null) return body;
    final hold = onHold;
    return Semantics(
      button: true,
      label: 'Abrir la agenda: tareas, hábitos y recordatorios',
      onLongPressHint: hold == null ? null : 'abrir el reloj',
      child: RawGestureDetector(
        key: const Key('home-time-tile'),
        behavior: HitTestBehavior.opaque,
        gestures: {
          if (onTap != null) TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(TapGestureRecognizer.new, (r) => r.onTap = onTap),
          // casi inmediato: basta un instante, no el medio segundo de siempre
          if (hold != null)
            LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(duration: HomeGrid.holdTime),
              (r) => r.onLongPress = () {
                unawaited(HapticFeedback.selectionClick());
                hold();
              },
            ),
        },
        child: body,
      ),
    );
  }
}

class _WeatherTile extends StatelessWidget {
  const _WeatherTile({required this.controller, this.onNeedCity, this.onOpen});

  final WeatherController? controller;
  final VoidCallback? onNeedCity;

  /// Abre el detalle a pantalla completa; sin esto, en un panel flotante.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final controller = this.controller;
    if (controller == null) {
      // CyberKyora: sin cabecera, solo el contenido
      if (cyberStyle) return Padding(padding: const EdgeInsets.all(14), child: Text('SIN CLIMA', style: TextStyle(fontFamily: monoFont, fontSize: 15, color: c.dim)));
      return const Padding(padding: EdgeInsets.all(14), child: _TileHeader('ENV::WEATHER'));
    }
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final weather = controller.weather;
        final status = controller.status;
        final needsCity = status == WeatherStatus.noCity || status == WeatherStatus.unknownCity;
        final String line;
        if (status == WeatherStatus.noCity) {
          line = 'Elige tu ciudad';
        } else if (status == WeatherStatus.unknownCity) {
          line = 'No encontré «${controller.city}»';
        } else if (weather == null) {
          line = status == WeatherStatus.offline ? 'Sin conexión' : 'Cargando…';
        } else {
          line = '${weather.label}${controller.stale ? ' · sin conexión' : ''}';
        }
        return GestureDetector(
          key: const Key('home-weather'),
          behavior: HitTestBehavior.opaque,
          onTap: needsCity ? onNeedCity : (weather == null ? null : (onOpen ?? () => unawaited(showWeatherDetail(context, controller)))),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: GridTileBody(
              header: _TileHeader('ENV::WEATHER', glyph: weather == null ? PixelGlyphs.cloud : pixelWeatherGlyph(weather.code)),
              children: [
                if (weather != null)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text('${weather.temperature.round()}°', key: const Key('home-weather-temp'), maxLines: 1, style: display(size: 40, color: c.ink, weight: FontWeight.w500).copyWith(height: 1)),
                  ),
                const SizedBox(height: 4),
                HackText(line, textKey: const Key('home-weather-text'), order: 2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: monoFont, fontSize: 15, color: needsCity ? c.accent : c.dim)),
                if (weather != null)
                  Text(weather.city, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: monoFont, fontSize: 15, color: c.dim.withValues(alpha: 0.7))),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Mientras se ve, lee el estado del teléfono cada poco (y deja de hacerlo al irse).
class _Watching extends StatefulWidget {
  const _Watching({required this.controller, required this.builder});

  final SystemController controller;
  final Widget Function(BuildContext context, SystemStats? stats) builder;

  @override
  State<_Watching> createState() => _WatchingState();
}

class _WatchingState extends State<_Watching> {
  @override
  void initState() {
    super.initState();
    widget.controller.watch();
  }

  @override
  void dispose() {
    widget.controller.unwatch();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: widget.controller, builder: (context, _) => widget.builder(context, widget.controller.stats));
}

class _SystemTile extends StatelessWidget {
  const _SystemTile({required this.controller});

  final SystemController? controller;

  @override
  Widget build(BuildContext context) {
    final controller = this.controller;
    Widget body(SystemStats? s) => Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: GridTileBody(
        header: const _TileHeader('SYS::STATUS'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Meter(key: const Key('home-battery'), label: 'BAT', value: s?.battery == null ? null : s!.battery! / 100, text: s?.battery == null ? '--' : '${s!.battery}%${s.charging ? '+' : ''}'),
          const SizedBox(height: 5),
          _Meter(key: const Key('home-ram'), label: 'RAM', value: s?.ramUsed, text: s?.ramUsed == null ? '--' : '${(s!.ramUsed! * 100).round()}%'),
          const SizedBox(height: 5),
          _Meter(key: const Key('home-storage'), label: 'ALM', value: s?.storageUsed, text: s?.storageFree == null ? '--' : humanSize(s!.storageFree!)),
        ],
      ),
    );
    if (controller == null) return KeyedSubtree(key: const Key('home-system'), child: body(null));
    return KeyedSubtree(key: const Key('home-system'), child: _Watching(controller: controller, builder: (context, s) => body(s)));
  }
}

/// Una métrica: la etiqueta y el valor y, debajo, una barra de segmentos.
class _Meter extends StatelessWidget {
  const _Meter({super.key, required this.label, required this.value, required this.text});

  final String label;
  final double? value;
  final String text;

  static const segments = 10;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lit = value == null ? 0 : (value! * segments).round().clamp(0, segments);
    final mono = TextStyle(fontFamily: monoFont, fontSize: 15, height: 1.2, color: c.dim);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(label, style: mono),
            const SizedBox(width: 6),
            Expanded(child: Text(text, key: Key('$label-value'), textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.clip, style: mono.copyWith(color: c.ink))),
          ],
        ),
        const SizedBox(height: 3),
        Row(
          children: [
            for (var i = 0; i < segments; i++)
              Expanded(child: Container(height: cyberStyle ? 4 : 6, margin: EdgeInsets.only(right: cyberStyle ? 1.5 : 2), color: i < lit ? c.accent : c.accent.withValues(alpha: 0.16))),
          ],
        ),
      ],
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({required this.controller});

  final SystemController? controller;

  @override
  Widget build(BuildContext context) {
    final controller = this.controller;
    Widget body(SystemStats? s) => Padding(
      padding: cyberStyle ? const EdgeInsets.fromLTRB(12, 10, 12, 10) : const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: GridTileBody(
        header: const _TileHeader('NET::LINK'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _QuickButton(
            key: const Key('quick-wifi'),
            icon: Icons.wifi_rounded,
            label: 'WI-FI',
            on: s?.wifi,
            onTap: controller == null ? null : () => unawaited(controller.openWifi()),
            onLongPress: controller == null ? null : () => unawaited(controller.openNetworkSettings()),
          ),
          SizedBox(height: cyberStyle ? 4 : 6),
          _QuickButton(
            key: const Key('quick-data'),
            icon: Icons.signal_cellular_alt_rounded,
            label: 'DATOS',
            on: s?.mobileData,
            inUse: true,
            onTap: controller == null ? null : () => unawaited(controller.openInternetPanel()),
            onLongPress: controller == null ? null : () => unawaited(controller.openMobileData()),
          ),
          SizedBox(height: cyberStyle ? 4 : 6),
          _QuickButton(
            key: const Key('quick-bluetooth'),
            icon: Icons.bluetooth_rounded,
            label: 'BT',
            on: s?.bluetooth,
            onTap: controller == null ? null : () => unawaited(controller.openBluetooth()),
          ),
        ],
      ),
    );
    if (controller == null) return KeyedSubtree(key: const Key('home-quick'), child: body(null));
    return KeyedSubtree(key: const Key('home-quick'), child: _Watching(controller: controller, builder: (context, s) => body(s)));
  }
}

enum _Gauge { battery, ram, storage }

/// CyberKyora: un medidor de Inicio (batería, memoria o almacenamiento) en su propio cuadrito: un círculo con el valor (`CyberGauge`).
class _GaugeTile extends StatelessWidget {
  const _GaugeTile({required this.kind, required this.controller});

  final _Gauge kind;
  final SystemController? controller;

  @override
  Widget build(BuildContext context) {
    final controller = this.controller;
    Widget body(SystemStats? s) {
      final (key, label, value, text, unit) = switch (kind) {
        _Gauge.battery => (
          const Key('home-battery'),
          'BAT',
          s?.battery == null ? null : s!.battery! / 100,
          s?.battery == null ? '--' : '${s!.battery}${s.charging ? '+' : ''}',
          '%',
        ),
        _Gauge.ram => (const Key('home-ram'), 'RAM', s?.ramUsed, s?.ramUsed == null ? '--' : '${(s!.ramUsed! * 100).round()}', '%'),
        _Gauge.storage => (
          const Key('home-storage'),
          'ALM',
          s?.storageUsed,
          s?.storageFree == null ? '--' : (s!.storageFree! / (1024 * 1024 * 1024)).round().toString(),
          'GB',
        ),
      };
      return KeyedSubtree(key: key, child: Center(child: CyberGauge(value: value, text: text, unit: unit, label: label, textKey: Key('$label-value'))));
    }

    if (controller == null) return body(null);
    return _Watching(controller: controller, builder: (context, s) => body(s));
  }
}

enum _Quick { wifi, data, bluetooth }

/// CyberKyora: un acceso rápido de Inicio (Wi-Fi, datos o Bluetooth) en su propio cuadrito: **el cuadro entero es el botón** (sin caja
/// dentro), con el icono, el nombre y si está encendido; encendido, en el acento (sin franjas ni barras).
class _QuickCell extends StatelessWidget {
  const _QuickCell({required this.kind, required this.controller});

  final _Quick kind;
  final SystemController? controller;

  @override
  Widget build(BuildContext context) {
    final controller = this.controller;
    Widget body(SystemStats? s) => switch (kind) {
      _Quick.wifi => _QuickButton(
        key: const Key('quick-wifi'),
        icon: Icons.wifi_rounded,
        label: 'WI-FI',
        on: s?.wifi,
        onTap: controller == null ? null : () => unawaited(controller.openWifi()),
        onLongPress: controller == null ? null : () => unawaited(controller.openNetworkSettings()),
      ),
      _Quick.data => _QuickButton(
        key: const Key('quick-data'),
        icon: Icons.signal_cellular_alt_rounded,
        label: 'DATOS',
        on: s?.mobileData,
        inUse: true,
        onTap: controller == null ? null : () => unawaited(controller.openInternetPanel()),
        onLongPress: controller == null ? null : () => unawaited(controller.openMobileData()),
      ),
      _Quick.bluetooth => _QuickButton(
        key: const Key('quick-bluetooth'),
        icon: Icons.bluetooth_rounded,
        label: 'BT',
        on: s?.bluetooth,
        onTap: controller == null ? null : () => unawaited(controller.openBluetooth()),
      ),
    };
    if (controller == null) return body(null);
    return _Watching(controller: controller, builder: (context, s) => body(s));
  }
}

/// Un acceso rápido: el icono, el nombre y si está encendido. Tocarlo abre el panel del sistema; mantenerlo, sus ajustes. Con [inUse] el
/// estado es «en uso» (no se puede leer el interruptor).
class _QuickButton extends StatelessWidget {
  const _QuickButton({super.key, required this.icon, required this.label, required this.on, required this.onTap, this.onLongPress, this.inUse = false});

  final IconData icon;
  final String label;
  final bool? on;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool inUse;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lit = on == true;
    return Semantics(
      button: true,
      label: '$label ${inUse ? (lit ? 'en uso' : 'sin uso') : (lit ? 'encendido' : 'apagado')}',
      onLongPress: onLongPress,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: cyberStyle ? _cyber(c, lit) : Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: cutDecoration(color: lit ? c.accent.withValues(alpha: 0.22) : Colors.black.withValues(alpha: 0.3), edge: lit ? c.accent : c.edge, cut: 8),
          child: Row(
            children: [
              LcdIcon(icon, size: 20, color: lit ? c.accent : c.dim),
              const SizedBox(width: 8),
              Expanded(child: Text(label, maxLines: 1, style: TextStyle(fontFamily: monoFont, fontSize: 15, color: c.ink))),
              Text(on == null ? '--' : (lit ? 'ON' : 'OFF'), key: Key('$label-state'), style: TextStyle(fontFamily: monoFont, fontSize: 15, fontWeight: FontWeight.w700, color: lit ? c.accent : c.dim)),
            ],
          ),
        ),
      ),
    );
  }

  /// El estilo Cyber: **el cuadrito entero es el botón** (sin caja dentro): el icono, el nombre y si está encendido, centrados; encendido, en
  /// el acento. Sin franja de color abajo.
  Widget _cyber(KyoraColors c, bool lit) {
    final tone = lit ? c.accent : c.dim;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          LcdIcon(icon, size: 24, color: lit ? c.accent : c.ink),
          const SizedBox(height: 4),
          FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: TextStyle(fontFamily: monoFont, fontSize: 13, letterSpacing: 1, color: c.ink))),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(on == null ? '--' : (lit ? 'ON' : 'OFF'), key: Key('$label-state'), style: TextStyle(fontFamily: monoFont, fontSize: 13, fontWeight: FontWeight.w700, color: tone)),
          ),
        ],
      ),
    );
  }
}
