import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/server_stats.dart';
import '../../data/system_info.dart';
import '../../data/weather_service.dart';
import '../../state/data_usage_controller.dart';
import '../../state/server_controller.dart';
import '../../state/system_controller.dart';
import '../../state/weather_controller.dart';
import '../../theme.dart';
import '../../util/format.dart';
import '../holo/holo.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';

/// El **reactor** (mantener el borde derecho de la pantalla): un semicírculo pegado al borde, al estilo del reactor de JARVIS, con el acceso
/// rápido a todo el estado del teléfono:
///
/// - el **arco de arriba** es el brillo y el **de abajo**, el volumen de la música: se arrastra el dedo a lo largo del arco (se llenan desde
///   el borde hacia el centro);
/// - en el anillo del medio, los interruptores: Wi-Fi, datos, Bluetooth (abren su panel de Android: una app no puede encenderlos), la
///   linterna, el brillo automático y los ajustes de red;
/// - en el núcleo, la batería;
/// - a la izquierda, la telemetría: **solo texto**, pegado, sin cajas ni rayas: el Wi-Fi (nombre, señal, velocidad, banda e IP), los datos
///   (compañía y señal), la batería (temperatura), la memoria, el almacenamiento del teléfono y del servidor y el clima.
class ReactorPanel extends StatefulWidget {
  const ReactorPanel({super.key, this.system, this.weather, this.server, this.dataUsage, this.onClose});

  final SystemController? system;
  final WeatherController? weather;
  final ServerController? server;
  final DataUsageController? dataUsage;
  final VoidCallback? onClose;

  /// El radio máximo del semicírculo.
  static const maxRadius = 200.0;

  /// Los ángulos de los arcos (en grados, 0 = derecha y creciendo en el sentido de las agujas del reloj): el brillo va de 268° (arriba, junto
  /// al borde: 0 %) a 188° (casi a la izquierda: 100 %); el volumen, de 92° (abajo, junto al borde) a 172°.
  static const brightnessFrom = 268.0, brightnessTo = 188.0;
  static const volumeFrom = 92.0, volumeTo = 172.0;

  @override
  State<ReactorPanel> createState() => _ReactorPanelState();
}

enum _Arc { brightness, volume }

class _ReactorPanelState extends State<ReactorPanel> with TickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 14))..repeat();
  late final AnimationController _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 320))..forward();
  bool _torch = false;

  /// ¿Hay permiso de ubicación? Sin él Android no deja leer el nombre del Wi-Fi (`null`: aún no se sabe).
  bool? _location;
  _Arc? _dragging;
  int _lastStep = -1;

  // lo último que se pidió mientras se arrastra (se manda a Android cada pocos milisegundos, no en cada movimiento)
  double? _pendingVolume, _pendingBrightness;
  Timer? _flush;

  SystemController? get _system => widget.system;

  @override
  void initState() {
    super.initState();
    _system?.watch();
    unawaited(_system?.refreshControls());
    unawaited(_checkLocation());
    if (widget.weather?.weather == null) unawaited(widget.weather?.refresh());
  }

  Future<void> _checkLocation() async {
    final granted = await _system?.hasLocation();
    if (mounted) setState(() => _location = granted);
  }

  /// Pide el permiso de ubicación (solo sirve para leer el nombre del Wi-Fi) y, al volver, vuelve a leer la red.
  Future<void> _askLocation() async {
    await _system?.askLocation();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    await _checkLocation();
    await _system?.refresh();
  }

  @override
  void dispose() {
    _system?.unwatch();
    _flush?.cancel();
    _sendPending();
    _spin.dispose();
    _open.dispose();
    super.dispose();
  }

  void _sendPending() {
    final v = _pendingVolume, b = _pendingBrightness;
    _pendingVolume = _pendingBrightness = null;
    if (v != null) unawaited(_system?.setVolume(v));
    if (b != null) unawaited(_system?.setBrightness(b));
  }

  void _schedule() {
    _flush ??= Timer(const Duration(milliseconds: 45), () {
      _flush = null;
      _sendPending();
    });
  }

  /// El ángulo (en grados, de 0 a 360) del punto `p` alrededor de `center`.
  static double _angle(Offset p, Offset center) {
    final a = math.atan2(p.dy - center.dy, p.dx - center.dx) * 180 / math.pi;
    return a < 0 ? a + 360 : a;
  }

  static double _valueAt(double angle, double from, double to) => ((angle - from) / (to - from)).clamp(0.0, 1.0);

  void _drag(Offset local, Offset center, double radius, {bool start = false}) {
    final angle = _angle(local, center);
    final distance = (local - center).distance;
    if (start) {
      _dragging = null;
      if (distance < radius * 0.72 || distance > radius + 24) return; // solo en la banda de los arcos
      if (angle >= 180 && angle <= 275) _dragging = _Arc.brightness;
      if (angle >= 85 && angle < 180) _dragging = _Arc.volume;
    }
    final arc = _dragging;
    if (arc == null) return;
    final double value;
    if (arc == _Arc.brightness) {
      value = _valueAt(angle.clamp(180, 275), ReactorPanel.brightnessFrom, ReactorPanel.brightnessTo);
      _pendingBrightness = value;
    } else {
      value = _valueAt(angle.clamp(85, 180), ReactorPanel.volumeFrom, ReactorPanel.volumeTo);
      _pendingVolume = value;
    }
    final step = (value * 20).round();
    if (step != _lastStep) {
      _lastStep = step;
      unawaited(HapticFeedback.selectionClick());
    }
    // se ve al instante; Android lo recibe a los pocos milisegundos
    setState(() {});
    _schedule();
  }

  void _end() {
    _dragging = null;
    _lastStep = -1;
    _flush?.cancel();
    _flush = null;
    _sendPending();
  }

  Future<void> _toggleTorch() async {
    final next = !_torch;
    final ok = await _system?.setTorch(next) ?? false;
    if (ok && mounted) setState(() => _torch = next);
  }

  Future<void> _toggleAuto(DeviceControls? controls) async {
    final system = _system;
    if (system == null) return;
    if (controls == null || !controls.canWriteSettings) {
      await system.openWriteSettings();
      return;
    }
    await system.setAutoBrightness(!(controls.autoBrightness ?? false));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: Listenable.merge([?widget.system, ?widget.weather, ?widget.server, ?widget.dataUsage]),
      builder: (context, _) {
        final stats = _system?.stats;
        final controls = _system?.controls;
        final brightness = _pendingBrightness ?? controls?.brightness;
        final volume = _pendingVolume ?? controls?.volumeLevel;
        return LayoutBuilder(
          builder: (context, box) {
            final radius = math.min(box.maxHeight / 2 - 8, ReactorPanel.maxRadius);
            final center = Offset(box.maxWidth, box.maxHeight / 2);
            Offset at(double degrees, double r) {
              final a = degrees * math.pi / 180;
              return center + Offset(math.cos(a) * r, math.sin(a) * r);
            }

            Widget button(Key key, double degrees, IconData icon, String label, bool? on, VoidCallback onTap) {
              final p = at(degrees, radius * 0.58);
              const size = 46.0;
              return Positioned(
                left: p.dx - size / 2,
                top: p.dy - size / 2,
                width: size,
                height: size + 22,
                child: _OrbitButton(key: key, icon: icon, label: label, on: on, onTap: onTap),
              );
            }

            final core = radius * 0.32;
            return AnimatedBuilder(
              animation: _open,
              builder: (context, child) {
                final t = Curves.easeOutCubic.transform(_open.value);
                return Opacity(
                  opacity: t,
                  child: Transform.scale(scale: 0.6 + 0.4 * t, alignment: Alignment.centerRight, child: child),
                );
              },
              child: Stack(
                key: const Key('reactor'),
                children: [
                  // el semicírculo: los anillos, los arcos del brillo y del volumen y el núcleo
                  Positioned(
                    right: 0,
                    top: center.dy - radius - 12,
                    width: radius + 12,
                    height: radius * 2 + 24,
                    child: Listener(
                      key: const Key('reactor-dial'),
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (e) => _drag(e.localPosition, _centerIn(radius), radius, start: true),
                      onPointerMove: (e) => _drag(e.localPosition, _centerIn(radius), radius),
                      onPointerUp: (_) => _end(),
                      onPointerCancel: (_) => _end(),
                      child: AnimatedBuilder(
                        animation: _spin,
                        builder: (context, _) => CustomPaint(
                          painter: _ReactorPainter(
                            accent: c.accent,
                            warn: c.warn,
                            ok: c.ok,
                            spin: _spin.value,
                            radius: radius,
                            brightness: brightness,
                            volume: volume,
                            battery: stats?.battery == null ? null : stats!.battery! / 100,
                            charging: stats?.charging == true,
                            active: _dragging,
                          ),
                        ),
                      ),
                    ),
                  ),
                  // los iconos de los dos arcos (arriba el brillo, abajo el volumen)
                  for (final (degrees, icon) in [(258.0, Icons.light_mode_outlined), (102.0, Icons.volume_up_outlined)])
                    Positioned(
                      left: at(degrees, radius - 48).dx - 9,
                      top: at(degrees, radius - 48).dy - 9,
                      child: IgnorePointer(child: Icon(icon, size: 18, color: c.accent.withValues(alpha: 0.85))),
                    ),
                  // el núcleo: la batería
                  Positioned(
                    left: center.dx - core,
                    top: center.dy - core * 0.75,
                    width: core,
                    height: core * 1.5,
                    child: IgnorePointer(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          FittedBox(
                            child: Text(stats?.battery == null ? '—' : '${stats!.battery}', key: const Key('reactor-battery'), style: Holo.label(size: 26, color: c.ink, weight: 800)),
                          ),
                          Text(stats?.charging == true ? 'CARGA' : 'BAT %', style: Holo.label(size: 7.5, color: stats?.charging == true ? c.ok : c.dim, glow: false)),
                        ],
                      ),
                    ),
                  ),
                  // los interruptores, en el anillo del medio
                  button(const Key('reactor-wifi'), 192, Icons.wifi_rounded, 'WIFI', stats?.wifi == true ? (stats?.wifiConnected ?? true) : stats?.wifi, () => unawaited(_system?.openWifi())),
                  button(const Key('reactor-data'), 221, Icons.signal_cellular_alt_rounded, 'DATOS', stats?.transport == null ? stats?.mobileData : stats?.onMobileData, () => unawaited(_system?.openMobileData())),
                  button(const Key('reactor-bt'), 250, Icons.bluetooth_rounded, 'BT', stats?.bluetooth, () => unawaited(_system?.openBluetooth())),
                  button(const Key('reactor-torch'), 168, Icons.flashlight_on_rounded, 'LUZ', _torch, () => unawaited(_toggleTorch())),
                  button(const Key('reactor-auto'), 139, Icons.brightness_auto_rounded, 'AUTO', controls?.autoBrightness, () => unawaited(_toggleAuto(controls))),
                  button(const Key('reactor-network'), 110, Icons.settings_ethernet_rounded, 'RED', null, () => unawaited(_system?.openNetworkSettings())),
                  // la telemetría, a la izquierda del reactor: solo texto
                  Positioned(
                    right: radius + 18,
                    top: 0,
                    bottom: 0,
                    width: math.min(260, box.maxWidth - radius - 30),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: _Telemetry(
                        stats: stats,
                        controls: controls,
                        brightness: brightness,
                        volume: volume,
                        weather: widget.weather,
                        server: widget.server,
                        dataUsage: widget.dataUsage,
                        locationMissing: _location == false,
                        onAllowBrightness: () => unawaited(_system?.openWriteSettings()),
                        onAllowLocation: () => unawaited(_askLocation()),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// Dentro de la caja del dial, el centro del semicírculo (en su borde derecho, a media altura).
  static Offset _centerIn(double radius) => Offset(radius + 12, radius + 12);
}

/// Un interruptor del anillo del medio: un cuadrado de esquinas rectas con marcas en las esquinas (como un visor), su icono (encendido
/// si [on]) y el rótulo debajo.
class _OrbitButton extends StatelessWidget {
  const _OrbitButton({super.key, required this.icon, required this.label, required this.on, required this.onTap});

  final IconData icon;
  final String label;
  final bool? on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lit = on ?? false;
    return HoloTap(
      onTap: () {
        unawaited(HapticFeedback.lightImpact());
        onTap();
      },
      builder: (context, pressed) {
        final strong = lit || pressed;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CustomPaint(
              painter: _BracketPainter(color: c.accent.withValues(alpha: strong ? 1 : 0.5), glow: lit),
              child: Container(
                width: 44,
                height: 44,
                margin: const EdgeInsets.all(1),
                color: Color.alphaBlend(c.accent.withValues(alpha: strong ? 0.28 : 0.07), Holo.deep.withValues(alpha: 0.9)),
                child: Icon(icon, size: 21, color: strong ? c.ink : c.dim),
              ),
            ),
            const SizedBox(height: 3),
            Text(label, style: Holo.label(size: 7.5, color: strong ? c.ink : c.dim, glow: false)),
          ],
        );
      },
    );
  }
}

/// Las cuatro esquinas de un visor alrededor de un cuadrado (y, si [glow], un resplandor tras él).
class _BracketPainter extends CustomPainter {
  _BracketPainter({required this.color, required this.glow});

  final Color color;
  final bool glow;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (glow) {
      canvas.drawRect(
        rect.deflate(3),
        Paint()
          ..color = color.withValues(alpha: 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = color;
    const arm = 9.0;
    final r = rect.deflate(0.8);
    for (final (corner, dx, dy) in [(r.topLeft, 1.0, 1.0), (r.topRight, -1.0, 1.0), (r.bottomLeft, 1.0, -1.0), (r.bottomRight, -1.0, -1.0)]) {
      canvas.drawLine(corner, corner + Offset(arm * dx, 0), paint);
      canvas.drawLine(corner, corner + Offset(0, arm * dy), paint);
    }
    // el filo del cuadrado, muy tenue
    canvas.drawRect(r, Paint()..style = PaintingStyle.stroke..strokeWidth = 0.7..color = color.withValues(alpha: 0.28));
  }

  @override
  bool shouldRepaint(covariant _BracketPainter old) => old.color != color || old.glow != glow;
}

/// Una línea de la telemetría: el rótulo, el valor y, debajo, el detalle (varias líneas si hace falta). [action] es un texto que se toca.
typedef _Line = ({String label, String value, String? detail, String? action, VoidCallback? onAction});

/// La telemetría a la izquierda del reactor: **solo texto pegado** (sin cajas, rayas ni fondos), alineado hacia el reactor, como información
/// adicional sobre el velo.
class _Telemetry extends StatelessWidget {
  const _Telemetry({
    required this.stats,
    required this.controls,
    required this.brightness,
    required this.volume,
    required this.weather,
    required this.server,
    required this.dataUsage,
    required this.locationMissing,
    required this.onAllowBrightness,
    required this.onAllowLocation,
  });

  final SystemStats? stats;
  final DeviceControls? controls;
  final double? brightness;
  final double? volume;
  final WeatherController? weather;
  final ServerController? server;
  final DataUsageController? dataUsage;
  final bool locationMissing;
  final VoidCallback onAllowBrightness;
  final VoidCallback onAllowLocation;

  /// Lo que se ve del Wi-Fi: el nombre (o «Conectado» si Android no lo da) y, debajo, la señal, la velocidad, la banda y la IP.
  _Line _wifi() {
    final s = stats;
    if (s == null || s.wifi == null) return (label: 'WIFI', value: '—', detail: null, action: null, onAction: null);
    if (!s.wifiConnected) {
      return (label: 'WIFI', value: s.wifi! ? 'Sin red' : 'Apagado', detail: null, action: null, onAction: null);
    }
    final signal = [
      if (s.wifiRssi != null) '${s.wifiRssi} dBm',
      if (s.wifiMbps != null) '${s.wifiMbps} Mbps',
      if (s.wifiFreq != null) s.wifiFreq! >= 4900 ? '5 GHz' : '2.4 GHz',
    ].join(' · ');
    final noName = s.ssid == null;
    return (
      label: 'WIFI',
      value: s.ssid ?? 'Red conectada',
      detail: [
        if (signal.isNotEmpty) signal,
        ?s.ip,
        if (s.wifiOnline == false) 'Sin salida a internet',
        if (noName && locationMissing) 'Android no da el nombre sin el permiso de ubicación',
      ].join('\n'),
      action: noName && locationMissing ? 'Permitir ver el nombre' : null,
      onAction: onAllowLocation,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = stats;
    final w = weather?.weather;
    final quotas = server?.quotaList ?? const <Quota>[];
    final files = quotas.where((q) => q.id == QuotaId.files).firstOrNull;
    final usage = dataUsage;
    final onMobile = usage?.onMobile ?? s?.onMobileData ?? false;
    _Line line(String label, String value, [String? detail]) => (label: label, value: value, detail: detail, action: null, onAction: null);
    final lines = <_Line>[
      line('BRILLO', brightness == null ? '—' : percent(brightness!), controls?.autoBrightness == true ? 'Automático' : null),
      line('VOLUMEN', volume == null ? '—' : percent(volume!), controls?.volume == null ? null : '${controls!.volume} de ${controls!.volumeMax}'),
      _wifi(),
      line(
        'DATOS',
        s?.carrier ?? (s?.mobileData == true ? 'En uso' : 'Sin uso'),
        [
          if (s?.cellLevel != null) 'Señal ${s!.cellLevel} de 4',
          if (onMobile) 'Saliendo por datos móviles',
          if (onMobile && usage != null && usage.saver) (usage.overridden ? 'Ahorro: todo permitido por ahora' : 'Ahorro: ${usage.paused.length} en pausa'),
        ].join('\n'),
      ),
      line('BLUETOOTH', s?.bluetooth == null ? '—' : (s!.bluetooth! ? 'Encendido' : 'Apagado')),
      line('BATERÍA', s?.battery == null ? '—' : '${s!.battery} %', [if (s?.charging == true) 'Cargando', if (s?.batteryTemp != null) '${s!.batteryTemp!.toStringAsFixed(1)} °C'].join(' · ')),
      line('RAM', s?.ramUsed == null ? '—' : percent(s!.ramUsed!), s?.ramTotal == null || s?.ramFree == null ? null : '${humanSize(s!.ramTotal! - s.ramFree!)} de ${humanSize(s.ramTotal!)}'),
      line('TELÉFONO', s?.storageUsed == null ? '—' : percent(s!.storageUsed!), s?.storageTotal == null || s?.storageFree == null ? null : '${humanSize(s!.storageFree!)} libres'),
      line('SERVIDOR', files == null ? '—' : percent(files.ratio), files == null ? null : '${humanSize(files.used)} de ${humanSize(files.limit)}'),
      line('CLIMA', w == null ? '—' : '${w.temperature.round()}°', w == null ? null : '${weatherLabel(w.code)} · ${w.city}'),
    ];
    // una sombra oscura da lectura sobre el velo sin poner nada detrás del texto
    final shade = [Shadow(color: Holo.deep, blurRadius: 6), Shadow(color: Holo.deep, blurRadius: 14)];
    return SingleChildScrollView(
      key: const Key('reactor-telemetry'),
      reverse: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // sin el permiso, el brillo solo cambia dentro de Kyora: arriba del todo, junto al brillo, para que se vea
          if (controls != null && !controls!.canWriteSettings)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('El brillo solo cambia dentro de Kyora.', textAlign: TextAlign.end, style: Holo.text(size: 11, color: c.dim).copyWith(shadows: shade)),
                  HoloTextButton(key: const Key('reactor-allow-brightness'), label: 'Permitir', onTap: onAllowBrightness),
                ],
              ),
            ),
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: '${l.label}  ', style: Holo.label(size: 7.5, color: c.accent.withValues(alpha: 0.8), glow: false, spacing: 1.4)),
                        TextSpan(text: l.value, style: Holo.mono(size: 12.5, color: c.ink, weight: FontWeight.w600)),
                      ],
                      style: TextStyle(shadows: shade),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                  ),
                  if (l.detail != null && l.detail!.isNotEmpty)
                    Text(l.detail!, textAlign: TextAlign.end, style: Holo.mono(size: 9.5, color: c.dim).copyWith(shadows: shade)),
                  if (l.action != null)
                    GestureDetector(
                      key: const Key('reactor-allow-location'),
                      behavior: HitTestBehavior.opaque,
                      onTap: l.onAction,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Text(l.action!.toUpperCase(), style: Holo.label(size: 8, color: c.accent, glow: false).copyWith(shadows: shade)),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// El dibujo del reactor: el fondo del semicírculo, los anillos que giran, los arcos del brillo (arriba) y del volumen (abajo) hechos de
/// segmentos que se encienden, la escala de marcas del borde y el núcleo brillante con el anillo de la batería.
class _ReactorPainter extends CustomPainter {
  _ReactorPainter({
    required this.accent,
    required this.warn,
    required this.ok,
    required this.spin,
    required this.radius,
    required this.brightness,
    required this.volume,
    required this.battery,
    required this.charging,
    required this.active,
  });

  final Color accent;
  final Color warn;
  final Color ok;
  final double spin;
  final double radius;
  final double? brightness;
  final double? volume;
  final double? battery;
  final bool charging;
  final _Arc? active;

  static double _rad(double degrees) => degrees * math.pi / 180;

  /// Cuántos segmentos lleva cada arco.
  static const segments = 28;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width, size.height / 2);
    final r = radius;
    final disc = Rect.fromCircle(center: center, radius: r);
    // el fondo: medio disco opaco con un resplandor hacia el núcleo
    canvas.drawArc(
      disc,
      _rad(90),
      _rad(180),
      true,
      Paint()
        ..shader = RadialGradient(colors: [accent.withValues(alpha: 0.30), Holo.deep.withValues(alpha: 0.97)], stops: const [0, 0.78]).createShader(disc),
    );
    // un barrido tenue que gira, como un radar
    canvas.save();
    canvas.clipPath(Path()..addArc(disc, _rad(90), _rad(180))..lineTo(center.dx, center.dy)..close());
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = SweepGradient(
          startAngle: 0,
          endAngle: 2 * math.pi,
          colors: [accent.withValues(alpha: 0), accent.withValues(alpha: 0.16), accent.withValues(alpha: 0)],
          stops: const [0, 0.08, 0.16],
          transform: GradientRotation(spin * 2 * math.pi),
        ).createShader(disc),
    );
    canvas.restore();
    final thin = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = accent.withValues(alpha: 0.5);
    canvas.drawArc(disc, _rad(90), _rad(180), false, thin);
    // anillos finos fijos y otros que giran (en sentidos contrarios), a trozos
    canvas.drawArc(Rect.fromCircle(center: center, radius: r * 0.66), _rad(90), _rad(180), false, thin..color = accent.withValues(alpha: 0.18));
    _dashedRing(canvas, center, r * 0.86, spin * 2 * math.pi, 24, accent.withValues(alpha: 0.3), 1.5);
    _dashedRing(canvas, center, r * 0.43, -spin * 2 * math.pi * 1.6, 12, accent.withValues(alpha: 0.5), 2.5);
    // la escala del borde, cada 5° (más larga cada 45°)
    for (var d = 92.0; d <= 268; d += 5) {
      final a = _rad(d);
      final long = (d - 92) % 45 == 0;
      final p1 = center + Offset(math.cos(a), math.sin(a)) * (r - 3);
      final p2 = center + Offset(math.cos(a), math.sin(a)) * (r - (long ? 12 : 7));
      canvas.drawLine(p1, p2, Paint()..strokeWidth = long ? 1.4 : 0.7..color = accent.withValues(alpha: long ? 0.7 : 0.4));
    }
    // los arcos del brillo y del volumen
    _gauge(canvas, center, r - 22, ReactorPanel.brightnessFrom, ReactorPanel.brightnessTo, brightness, active == _Arc.brightness);
    _gauge(canvas, center, r - 22, ReactorPanel.volumeFrom, ReactorPanel.volumeTo, volume, active == _Arc.volume);
    // el núcleo y, alrededor, el anillo de la batería
    final core = r * 0.32;
    canvas.drawCircle(
      center,
      core,
      Paint()
        ..shader = RadialGradient(colors: [Colors.white.withValues(alpha: 0.85), accent, accent.withValues(alpha: 0.15)], stops: const [0, 0.45, 1])
            .createShader(Rect.fromCircle(center: center, radius: core)),
    );
    canvas.drawCircle(center, core * 0.92, Paint()..color = Holo.deep.withValues(alpha: 0.78));
    canvas.drawCircle(
      center,
      core,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = accent
        ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 4),
    );
    final ring = Rect.fromCircle(center: center, radius: core + 8);
    canvas.drawArc(ring, _rad(90), _rad(180), false, Paint()..style = PaintingStyle.stroke..strokeWidth = 4..color = accent.withValues(alpha: 0.14));
    final level = battery;
    if (level != null) {
      final color = charging ? ok : (level < 0.2 ? warn : accent);
      // se llena de abajo hacia arriba por la izquierda
      canvas.drawArc(ring, _rad(90), _rad(180) * level.clamp(0.0, 1.0), false, Paint()..style = PaintingStyle.stroke..strokeWidth = 4..strokeCap = StrokeCap.butt..color = color);
    }
  }

  void _dashedRing(Canvas canvas, Offset center, double r, double rotation, int dashes, Color color, double width) {
    final rect = Rect.fromCircle(center: center, radius: r);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = color;
    final step = 2 * math.pi / dashes;
    for (var i = 0; i < dashes; i++) {
      final start = rotation + i * step;
      // solo la mitad de la izquierda se ve (la otra está fuera de la pantalla)
      canvas.drawArc(rect, start, step * 0.55, false, paint);
    }
  }

  /// Un arco hecho de [segments] trocitos: los que quedan por debajo del valor están encendidos; en el valor, una aguja.
  void _gauge(Canvas canvas, Offset center, double r, double from, double to, double? value, bool active) {
    final rect = Rect.fromCircle(center: center, radius: r);
    final sweep = _rad(to - from);
    final step = sweep / segments;
    final v = value?.clamp(0.0, 1.0);
    final lit = v == null ? 0 : (v * segments).round();
    final dim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = active ? 14 : 11
      ..strokeCap = StrokeCap.butt
      ..color = accent.withValues(alpha: 0.16);
    final on = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = active ? 14 : 11
      ..strokeCap = StrokeCap.butt
      ..color = accent;
    final halo = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = active ? 18 : 14
      ..color = accent.withValues(alpha: 0.4)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    for (var i = 0; i < segments; i++) {
      final start = _rad(from) + step * i + step * 0.14;
      final length = step * 0.72;
      if (i < lit) canvas.drawArc(rect, start, length, false, halo);
      canvas.drawArc(rect, start, length, false, i < lit ? on : dim);
    }
    if (v == null) return;
    // la aguja
    final a = _rad(from) + sweep * v;
    final dir = Offset(math.cos(a), math.sin(a));
    final tip = center + dir * (r + 11);
    final tail = center + dir * (r - 11);
    canvas.drawLine(tail, tip, Paint()..strokeWidth = active ? 3.4 : 2.6..strokeCap = StrokeCap.round..color = Colors.white);
    canvas.drawCircle(center + dir * r, active ? 4.5 : 3.5, Paint()..color = Holo.deep);
    canvas.drawCircle(center + dir * r, active ? 4.5 : 3.5, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.6..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _ReactorPainter old) =>
      old.spin != spin ||
      old.brightness != brightness ||
      old.volume != volume ||
      old.battery != battery ||
      old.charging != charging ||
      old.active != active ||
      old.radius != radius ||
      old.accent != accent;
}
