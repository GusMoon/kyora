import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../data/installed_apps.dart';
import '../../theme.dart';
import '../../util/format.dart';
import '../widgets/app_icon_lines.dart';
import '../widgets/pixel_glyph.dart';
import '../widgets/radial_menu.dart' show ReactorSpin;
import '../widgets/section_motion.dart';

/// Un grupo de apps de la esfera: la letra (o `★`, las elegidas) y sus apps.
class AppGroup {
  const AppGroup(this.letter, this.apps);

  final String letter;
  final List<InstalledApp> apps;
}

/// La letra de las apps elegidas (las del disco).
const favoritesLetter = '★';

/// Los grupos de la esfera: primero **★** con las apps elegidas ([favorites], si hay alguna) y después A…Z y `#`, **solo las letras que
/// tienen apps** (de [all], ya en orden alfabético).
List<AppGroup> appGroups(List<InstalledApp?> favorites, List<InstalledApp> all) {
  final picked = [for (final app in favorites) ?app];
  final byLetter = <String, List<InstalledApp>>{};
  for (final app in all) {
    byLetter.putIfAbsent(letterOf(app.label), () => []).add(app);
  }
  final letters = byLetter.keys.toList()..sort((a, b) => a == '#' ? 1 : (b == '#' ? -1 : a.compareTo(b)));
  return [
    if (picked.isNotEmpty) AppGroup(favoritesLetter, picked),
    for (final l in letters) AppGroup(l, byLetter[l]!),
  ];
}

/// Un punto en 3D (sobre la esfera de radio 1).
typedef Vec3 = ({double x, double y, double z});

/// La esfera de apps: solo geometría (sin widgets) para poder probarla. Los puntos se reparten por igual con la **espiral de Fibonacci**, se
/// giran ([yaw] alrededor del eje vertical, [pitch] alrededor del horizontal) y se proyectan con una perspectiva sencilla: lo de delante (z
/// positiva, hacia quien mira) se ve más grande.
class SphereGeometry {
  SphereGeometry(this.size) : center = Offset(size.width / 2, size.height * 0.5), radius = size.width * 0.40;

  final Size size;
  final Offset center;
  final double radius;

  /// La distancia de la cámara (en radios): cuanto menor, más perspectiva.
  static const camera = 3.2;

  /// El lado de un icono en el frente, y el radio del centro (donde va la letra).
  static const icon = 46.0;
  static const hub = 48.0;

  /// [n] puntos repartidos por igual sobre la esfera. Con uno solo, delante.
  static List<Vec3> fibonacci(int n) {
    if (n <= 0) return const [];
    if (n == 1) return const [(x: 0, y: 0, z: 1)];
    final golden = math.pi * (3 - math.sqrt(5));
    return [
      for (var i = 0; i < n; i++)
        () {
          final y = 1 - 2 * (i + 0.5) / n;
          final r = math.sqrt(math.max(0, 1 - y * y));
          final a = i * golden;
          return (x: r * math.cos(a), y: y, z: r * math.sin(a));
        }(),
    ];
  }

  /// [p] girado.
  static Vec3 rotate(Vec3 p, double yaw, double pitch) {
    final cy = math.cos(yaw), sy = math.sin(yaw);
    final x1 = p.x * cy + p.z * sy;
    final z1 = -p.x * sy + p.z * cy;
    final cp = math.cos(pitch), sp = math.sin(pitch);
    final y2 = p.y * cp - z1 * sp;
    final z2 = p.y * sp + z1 * cp;
    return (x: x1, y: y2, z: z2);
  }

  /// Dónde se ve [p] (ya girado), lo cerca que está del frente ([depth]: 1 delante, 0 detrás) y su escala.
  ({Offset position, double depth, double scale}) project(Vec3 p) {
    final s = camera / (camera - p.z);
    return (position: center + Offset(p.x * radius * s, p.y * radius * s), depth: (p.z + 1) / 2, scale: s);
  }

  /// ¿El punto cae en el centro (la letra)?
  bool inHub(Offset point) => (point - center).distance <= hub;

  /// ¿El punto cae sobre la esfera (o cerca)?
  bool contains(Offset point) => (point - center).distance <= radius * 1.2;
}

/// La **esfera de apps** (se abre con un giro del dedo): una esfera de partículas, simulada en 3D, con los iconos de las apps de un grupo
/// repartidos por su superficie y, en el centro, **la letra** del grupo. Se gira arrastrando (y sigue un poco con la inercia; con
/// [ReactorSpin.enabled] gira sola, despacio).
///
/// **Mantener el centro** y deslizar hacia arriba pasa a la letra siguiente (hacia abajo, a la anterior): los iconos se deshacen y se
/// materializan los de la nueva letra. Tocar un icono abre la app ([onOpen]); tocar lejos de la esfera la cierra ([onClose]). Con
/// [closing] se deshace y después avisa con [onClosed].
class AppSphere extends StatefulWidget {
  const AppSphere({super.key, required this.groups, required this.onOpen, required this.onClose, this.closing = false, this.onClosed});

  final List<AppGroup> groups;
  final ValueChanged<InstalledApp> onOpen;
  final VoidCallback onClose;
  final bool closing;
  final VoidCallback? onClosed;

  /// Lo que hay que deslizar (px) con el centro mantenido para pasar de letra, y lo que hay que mantenerlo.
  static const letterStep = 36.0;
  static const hold = Duration(milliseconds: 250);

  /// Lo que tarda en materializarse y en deshacerse.
  static const appear = Duration(milliseconds: 420);

  @override
  State<AppSphere> createState() => _AppSphereState();
}

class _AppSphereState extends State<AppSphere> with TickerProviderStateMixin {
  late final AnimationController _open = AnimationController(vsync: this, duration: AppSphere.appear);

  /// El cambio de letra: los iconos se materializan (0 → 1).
  late final AnimationController _swap = AnimationController(vsync: this, duration: const Duration(milliseconds: 320), value: 1);

  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  double _yaw = 0.35, _pitch = -0.25;
  Offset _velocity = Offset.zero; // rad/s (yaw, pitch)
  int _group = 0;

  /// Mantener el centro: desde qué grupo y altura empezó.
  bool _scrubbing = false;
  int _scrubFrom = 0;
  double _scrubY = 0;

  static const _perPixel = 0.009; // rad por px al arrastrar
  static const _autoSpin = 0.18; // rad/s

  @override
  void initState() {
    super.initState();
    unawaited(_open.forward());
    if (ReactorSpin.enabled) unawaited(_ticker.start());
  }

  @override
  void didUpdateWidget(AppSphere old) {
    super.didUpdateWidget(old);
    if (_group >= widget.groups.length) _group = math.max(0, widget.groups.length - 1);
    if (widget.closing && !old.closing) {
      unawaited(_open.reverse().whenComplete(() {
        if (mounted) widget.onClosed?.call();
      }));
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _open.dispose();
    _swap.dispose();
    super.dispose();
  }

  void _tick(Duration now) {
    final dt = _last == Duration.zero ? 0.0 : (now - _last).inMicroseconds / 1e6;
    _last = now;
    if (dt <= 0) return;
    setState(() {
      _yaw += (_velocity.dx + (ReactorSpin.enabled ? _autoSpin : 0)) * dt;
      _pitch = (_pitch + _velocity.dy * dt).clamp(-1.2, 1.2);
      _velocity *= math.exp(-3.2 * dt);
    });
    if (!ReactorSpin.enabled && _velocity.distance < 0.02) {
      _velocity = Offset.zero;
      _ticker.stop();
      _last = Duration.zero;
    }
  }

  void _drag(Offset delta) {
    setState(() {
      _yaw += delta.dx * _perPixel;
      _pitch = (_pitch - delta.dy * _perPixel).clamp(-1.2, 1.2);
    });
  }

  void _fling(Offset pxPerSecond) {
    _velocity = Offset(pxPerSecond.dx * _perPixel, -pxPerSecond.dy * _perPixel) * 0.6;
    if (!_ticker.isActive) {
      _last = Duration.zero;
      unawaited(_ticker.start());
    }
  }

  void _toGroup(int i) {
    final next = i.clamp(0, math.max(0, widget.groups.length - 1)).toInt();
    if (next == _group) return;
    setState(() => _group = next);
    unawaited(_swap.forward(from: 0));
  }

  /// Los iconos del grupo actual, ya proyectados, de atrás hacia delante.
  List<({InstalledApp app, Offset position, double depth, double scale})> _icons(SphereGeometry g) {
    if (widget.groups.isEmpty) return const [];
    final apps = widget.groups[_group].apps;
    final points = SphereGeometry.fibonacci(apps.length);
    final out = [
      for (var i = 0; i < apps.length; i++)
        () {
          final p = g.project(SphereGeometry.rotate(points[i], _yaw, _pitch));
          return (app: apps[i], position: p.position, depth: p.depth, scale: p.scale);
        }(),
    ]..sort((a, b) => a.depth.compareTo(b.depth));
    return out;
  }

  void _tap(SphereGeometry g, Offset point) {
    if (widget.closing) return;
    if (g.inHub(point)) return;
    // el icono más al frente bajo el dedo
    final icons = _icons(g);
    for (final i in icons.reversed) {
      if ((i.position - point).distance <= SphereGeometry.icon * i.scale / 2 + 6) {
        widget.onOpen(i.app);
        return;
      }
    }
    if (!g.contains(point)) widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, box) {
        final g = SphereGeometry(box.biggest);
        final icons = _icons(g);
        final groups = widget.groups;
        final letter = groups.isEmpty ? '' : groups[_group].letter;
        return AnimatedBuilder(
          animation: Listenable.merge([_open, _swap]),
          builder: (context, _) {
            final t = Curves.easeOutCubic.transform(_open.value);
            final swap = SectionMotion.glitchOpacity(_swap.value, 13).clamp(0.0, 1.0);
            return Opacity(
              opacity: SectionMotion.glitchOpacity(_open.value, 11).clamp(0.0, 1.0),
              child: Transform.scale(
                scale: 0.8 + 0.2 * t,
                child: RawGestureDetector(
                  key: const Key('app-sphere'),
                  behavior: HitTestBehavior.opaque,
                  gestures: {
                    TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                      TapGestureRecognizer.new,
                      (r) => r.onTapUp = (d) => _tap(g, d.localPosition),
                    ),
                    PanGestureRecognizer: GestureRecognizerFactoryWithHandlers<PanGestureRecognizer>(PanGestureRecognizer.new, (r) {
                      r
                        ..onStart = (_) {
                          _velocity = Offset.zero;
                        }
                        ..onUpdate = (d) {
                          _drag(d.delta);
                        }
                        ..onEnd = (d) {
                          _fling(d.velocity.pixelsPerSecond);
                        };
                    }),
                    // mantener el centro y deslizar: cambiar de letra (mantener fuera del centro y mover: girar)
                    LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                      () => LongPressGestureRecognizer(duration: AppSphere.hold),
                      (r) {
                        r
                          ..onLongPressStart = (d) {
                            _scrubbing = g.inHub(d.localPosition);
                            _scrubFrom = _group;
                            _scrubY = d.localPosition.dy;
                          }
                          ..onLongPressMoveUpdate = (d) {
                            if (_scrubbing) {
                              _toGroup(_scrubFrom + ((_scrubY - d.localPosition.dy) / AppSphere.letterStep).truncate());
                            } else {
                              _drag(d.offsetFromOrigin - (_lastLongOffset ?? Offset.zero));
                              _lastLongOffset = d.offsetFromOrigin;
                            }
                          }
                          ..onLongPressEnd = (_) {
                            _scrubbing = false;
                            _lastLongOffset = null;
                          };
                      },
                    ),
                  },
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(painter: SpherePainter(geometry: g, yaw: _yaw, pitch: _pitch, accent: c.accent)),
                      for (final i in icons)
                        Positioned(
                          left: i.position.dx - SphereGeometry.icon * i.scale / 2,
                          top: i.position.dy - SphereGeometry.icon * i.scale / 2,
                          width: SphereGeometry.icon * i.scale,
                          height: SphereGeometry.icon * i.scale,
                          child: IgnorePointer(
                            child: Opacity(
                              key: Key('sphere-app-${i.app.package}'),
                              opacity: (swap * (0.15 + 0.85 * i.depth)).clamp(0.0, 1.0),
                              child: ScanlineAppIcon(
                                bytes: i.app.icon,
                                size: SphereGeometry.icon * i.scale,
                                lines: false,
                                errorBuilder: (_, _, _) => LcdIcon(Icons.apps_rounded, size: SphereGeometry.icon * i.scale * 0.7, color: c.ink),
                              ),
                            ),
                          ),
                        ),
                      // el centro: la letra, con la anterior y la siguiente tenues
                      Positioned(
                        left: g.center.dx - SphereGeometry.hub,
                        top: g.center.dy - SphereGeometry.hub * 1.8,
                        width: SphereGeometry.hub * 2,
                        height: SphereGeometry.hub * 3.6,
                        child: IgnorePointer(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(_group > 0 ? groups[_group - 1].letter : '', style: display(size: 18, color: c.dim.withValues(alpha: 0.5))),
                              Text(letter, key: const Key('sphere-letter'), style: display(size: 56, color: c.accent, weight: FontWeight.w600).copyWith(height: 1.1)),
                              Text(
                                groups.isEmpty ? '' : '${groups[_group].apps.length} APPS',
                                style: TextStyle(fontFamily: monoFont, fontSize: 11, letterSpacing: 1.4, color: c.dim),
                              ),
                              Text(_group < groups.length - 1 ? groups[_group + 1].letter : '', style: display(size: 18, color: c.dim.withValues(alpha: 0.5))),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Offset? _lastLongOffset;
}

/// La esfera de partículas: cientos de puntos sobre la superficie, más grandes y brillantes cuanto más al frente, con un halo del acento y
/// el contorno.
class SpherePainter extends CustomPainter {
  SpherePainter({required this.geometry, required this.yaw, required this.pitch, required this.accent});

  final SphereGeometry geometry;
  final double yaw;
  final double pitch;
  final Color accent;

  static final List<Vec3> _particles = SphereGeometry.fibonacci(700);

  @override
  void paint(Canvas canvas, Size size) {
    final g = geometry;
    // el halo
    canvas.drawCircle(
      g.center,
      g.radius * 1.25,
      Paint()
        ..shader = RadialGradient(
          colors: [accent.withValues(alpha: 0.16), accent.withValues(alpha: 0.05), accent.withValues(alpha: 0)],
          stops: const [0.0, 0.75, 1.0],
        ).createShader(Rect.fromCircle(center: g.center, radius: g.radius * 1.25)),
    );
    canvas.drawCircle(g.center, g.radius * SphereGeometry.camera / (SphereGeometry.camera - 0.2), Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = accent.withValues(alpha: 0.25));
    // las partículas
    final dot = Paint();
    final tint = Color.lerp(Colors.white, accent, 0.55)!;
    for (final p in _particles) {
      final q = g.project(SphereGeometry.rotate(p, yaw, pitch));
      dot.color = tint.withValues(alpha: 0.06 + 0.6 * q.depth * q.depth);
      canvas.drawCircle(q.position, 0.5 + 1.3 * q.depth, dot);
    }
    // el centro
    canvas.drawCircle(g.center, SphereGeometry.hub, Paint()..color = Colors.black.withValues(alpha: 0.45));
    canvas.drawCircle(g.center, SphereGeometry.hub, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = accent.withValues(alpha: 0.6));
  }

  @override
  bool shouldRepaint(covariant SpherePainter old) => old.yaw != yaw || old.pitch != pitch || old.accent != accent || old.geometry.size != geometry.size;
}
