import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme.dart';

/// Los iconos propios de Mobile: **trazos** finos dibujados en una cuadrícula de 24 × 24 con un brillo del mismo color debajo, como los
/// iconos de holograma de la referencia. Ninguno sale de Material.
enum HoloGlyph {
  calendar,
  music,
  server,
  chat,
  config,
  apps,
  wifi,
  data,
  bluetooth,
  battery,
  ram,
  storage,
  weather,
  phone,
  cloud,
  folder,
  file,
  image,
  video,
  audio,
  play,
  pause,
  next,
  prev,
  shuffle,
  repeat,
  heart,
  heartFull,
  plus,
  close,
  back,
  forward,
  bell,
  bellOff,
  trash,
  check,
  warn,
  list,
  more,
  edit,
  send,
  upload,
  download,
  share,
  lock,
  user,
  users,
  search,
  refresh,
  home,
  speed,
  notes,
  control,
  history,
  serverOff,
  mic,
}

/// Un icono del holograma. Sin [color], el acento.
class HoloIcon extends StatelessWidget {
  const HoloIcon(this.glyph, {super.key, this.size = 24, this.color, this.stroke = 1.6, this.glow = true});

  final HoloGlyph glyph;
  final double size;
  final Color? color;

  /// El grosor del trazo, en unidades de la cuadrícula de 24.
  final double stroke;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.colors.accent;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: HoloGlyphPainter(glyph, color: c, stroke: stroke, glow: glow)),
    );
  }
}

class HoloGlyphPainter extends HoloShapePainter {
  HoloGlyphPainter(this.glyph, {required super.color, super.stroke, super.glow}) : super(shape: glyphPath(glyph));

  final HoloGlyph glyph;

  @override
  bool shouldRepaint(covariant HoloGlyphPainter old) => old.glyph != glyph || old.color != color || old.stroke != stroke || old.glow != glow;
}

/// Pinta un dibujo de trazo hecho en una cuadrícula de 24 × 24 (un `HoloGlyph` o una pieza del paquete de iconos): primero un brillo (dos
/// trazos más anchos y translúcidos del mismo color: un difuminado de verdad cuesta mucho más y hay iconos en toda la pantalla), luego el
/// trazo y, encima, lo relleno.
class HoloShapePainter extends CustomPainter {
  HoloShapePainter({required this.shape, required this.color, this.stroke = 1.6, this.glow = true});

  final ({Path stroke, Path? fill}) shape;
  final Color color;
  final double stroke;
  final bool glow;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 24;
    canvas.save();
    canvas.translate((size.width - 24 * scale) / 2, (size.height - 24 * scale) / 2);
    canvas.scale(scale);
    if (glow) {
      for (final (extra, alpha) in _glowPasses) {
        canvas.drawPath(shape.stroke, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke + extra
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = color.withValues(alpha: alpha));
      }
    }
    canvas.drawPath(shape.stroke, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color);
    if (shape.fill != null) canvas.drawPath(shape.fill!, Paint()..color = color);
    canvas.restore();
  }

  /// El brillo: (grosor de más, opacidad), del más ancho y tenue al más fino.
  static const _glowPasses = [(3.2, 0.10), (1.6, 0.22)];

  @override
  bool shouldRepaint(covariant HoloShapePainter old) => old.shape != shape || old.color != color || old.stroke != stroke || old.glow != glow;
}

/// El dibujo de un icono: lo que va a trazo y, si hace falta, lo que va relleno (puntos, triángulos de reproducir). Se hace una vez por
/// icono y se guarda: rehacer los trazos en cada pintada costaba en cada pantalla.
({Path stroke, Path? fill}) glyphPath(HoloGlyph glyph) => _glyphPaths.putIfAbsent(glyph, () => _buildGlyphPath(glyph));

final _glyphPaths = <HoloGlyph, ({Path stroke, Path? fill})>{};

({Path stroke, Path? fill}) _buildGlyphPath(HoloGlyph glyph) {
  final p = Path();
  Path? fill;
  void rrect(double l, double t, double r, double b, [double radius = 2]) =>
      p.addRRect(RRect.fromLTRBR(l, t, r, b, Radius.circular(radius)));
  void line(double x1, double y1, double x2, double y2) => p
    ..moveTo(x1, y1)
    ..lineTo(x2, y2);
  void poly(List<double> xy, {bool close = false}) {
    p.moveTo(xy[0], xy[1]);
    for (var i = 2; i < xy.length; i += 2) {
      p.lineTo(xy[i], xy[i + 1]);
    }
    if (close) p.close();
  }

  void circle(double x, double y, double r) => p.addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
  void dot(double x, double y, [double r = 1.1]) => (fill ??= Path()).addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
  void solid(List<double> xy) {
    final f = fill ??= Path();
    f.moveTo(xy[0], xy[1]);
    for (var i = 2; i < xy.length; i += 2) {
      f.lineTo(xy[i], xy[i + 1]);
    }
    f.close();
  }

  void arc(double x, double y, double r, double startDeg, double sweepDeg) =>
      p.addArc(Rect.fromCircle(center: Offset(x, y), radius: r), startDeg * math.pi / 180, sweepDeg * math.pi / 180);
  void cloud(double dx, double dy, double s) {
    // una nube: tres lóbulos sobre una base recta
    p.moveTo(dx + 4 * s, dy + 14 * s);
    p.arcToPoint(Offset(dx + 5 * s, dy + 8.4 * s), radius: Radius.circular(3 * s));
    p.arcToPoint(Offset(dx + 13.5 * s, dy + 6.2 * s), radius: Radius.circular(4.8 * s));
    p.arcToPoint(Offset(dx + 17 * s, dy + 14 * s), radius: Radius.circular(4 * s));
    p.close();
  }

  switch (glyph) {
    case HoloGlyph.calendar:
      rrect(3, 5, 21, 21);
      line(3, 9.5, 21, 9.5);
      line(8, 3, 8, 7);
      line(16, 3, 16, 7);
      for (final (x, y) in [(7.5, 13.5), (12.0, 13.5), (16.5, 13.5), (7.5, 17.5), (12.0, 17.5)]) {
        dot(x, y);
      }
    case HoloGlyph.music:
      circle(6.5, 17.5, 2.8);
      circle(17.5, 15.5, 2.8);
      line(9.3, 17.5, 9.3, 5.5);
      line(20.3, 15.5, 20.3, 3.5);
      poly([9.3, 5.5, 20.3, 3.5]);
      poly([9.3, 9, 20.3, 7]);
    case HoloGlyph.server || HoloGlyph.serverOff:
      rrect(3.5, 3, 20.5, 8.2, 1.5);
      rrect(3.5, 9.4, 20.5, 14.6, 1.5);
      rrect(3.5, 15.8, 20.5, 21, 1.5);
      for (final y in [5.6, 12.0, 18.4]) {
        dot(6.6, y, 0.9);
        line(12, y, 17.5, y);
      }
      if (glyph == HoloGlyph.serverOff) line(2, 2, 22, 22);
    case HoloGlyph.mic:
      // un micrófono: la cápsula, el soporte en U y el pie
      rrect(9, 3, 15, 14.5, 3);
      arc(12, 11, 6, 0, 180);
      line(12, 17, 12, 21);
      line(8.5, 21, 15.5, 21);
    case HoloGlyph.history:
      // un reloj con la flecha hacia atrás
      arc(12, 12, 8, -150, 300);
      poly([3.4, 5.2, 5.1, 8, 8.2, 6.9]);
      line(12, 12, 12, 7.5);
      line(12, 12, 15.2, 14);
    case HoloGlyph.chat:
      p.moveTo(7, 4);
      p.lineTo(17, 4);
      p.arcToPoint(const Offset(21, 8), radius: const Radius.circular(4));
      p.lineTo(21, 12.5);
      p.arcToPoint(const Offset(17, 16.5), radius: const Radius.circular(4));
      p.lineTo(11.5, 16.5);
      p.lineTo(6.5, 20.5);
      p.lineTo(7, 16.5);
      p.arcToPoint(const Offset(3, 12.5), radius: const Radius.circular(4));
      p.lineTo(3, 8);
      p.arcToPoint(const Offset(7, 4), radius: const Radius.circular(4));
      p.close();
      dot(8, 10.3);
      dot(12, 10.3);
      dot(16, 10.3);
    case HoloGlyph.config:
      // un engranaje de 8 dientes con su eje
      const teeth = 8;
      for (var i = 0; i < teeth * 2; i++) {
        final a0 = (i / (teeth * 2)) * 2 * math.pi;
        final a1 = ((i + 1) / (teeth * 2)) * 2 * math.pi;
        final r = i.isEven ? 9.5 : 7.4;
        final x0 = 12 + r * math.cos(a0), y0 = 12 + r * math.sin(a0);
        final x1 = 12 + r * math.cos(a1), y1 = 12 + r * math.sin(a1);
        if (i == 0) p.moveTo(x0, y0);
        p.lineTo(x0, y0);
        p.lineTo(x1, y1);
      }
      p.close();
      circle(12, 12, 3.2);
    case HoloGlyph.apps:
      for (final x in [3.5, 10.0, 16.5]) {
        for (final y in [3.5, 10.0, 16.5]) {
          rrect(x, y, x + 4, y + 4, 1.2);
        }
      }
    case HoloGlyph.wifi:
      arc(12, 19, 15, 225, 90);
      arc(12, 19, 10, 225, 90);
      arc(12, 19, 5, 225, 90);
      dot(12, 19, 1.4);
    case HoloGlyph.data:
      poly([8, 20, 8, 4]);
      poly([4, 8, 8, 4, 12, 8]);
      poly([16, 4, 16, 20]);
      poly([12, 16, 16, 20, 20, 16]);
    case HoloGlyph.bluetooth:
      poly([6.5, 7.5, 17, 16.5, 12, 21.5, 12, 2.5, 17, 7.5, 6.5, 16.5]);
    case HoloGlyph.battery:
      rrect(2.5, 7, 19.5, 17);
      line(21.5, 10.5, 21.5, 13.5);
      for (final x in [5.5, 9.5, 13.5]) {
        line(x, 10, x, 14);
      }
    case HoloGlyph.ram:
      rrect(6, 6, 18, 18, 1.5);
      rrect(9, 9, 15, 15, 1);
      for (final k in [9.0, 12.0, 15.0]) {
        line(k, 3, k, 6);
        line(k, 18, k, 21);
        line(3, k, 6, k);
        line(18, k, 21, k);
      }
    case HoloGlyph.storage:
      p.addOval(const Rect.fromLTRB(4, 3, 20, 8));
      line(4, 5.5, 4, 18.5);
      line(20, 5.5, 20, 18.5);
      p.addArc(const Rect.fromLTRB(4, 9.5, 20, 14.5), 0, math.pi);
      p.addArc(const Rect.fromLTRB(4, 16, 20, 21), 0, math.pi);
    case HoloGlyph.weather:
      circle(9, 8.5, 3.6);
      for (final a in [180.0, 225, 270, 315]) {
        final r = a * math.pi / 180;
        line(9 + 5.3 * math.cos(r), 8.5 + 5.3 * math.sin(r), 9 + 7 * math.cos(r), 8.5 + 7 * math.sin(r));
      }
      cloud(3.5, 6.5, 1.05);
    case HoloGlyph.phone:
      rrect(6.5, 2, 17.5, 22, 2.5);
      line(10.5, 4.6, 13.5, 4.6);
      line(10, 19.2, 14, 19.2);
    case HoloGlyph.cloud:
      cloud(1, 2, 1.25);
    case HoloGlyph.folder:
      poly([2.5, 19, 2.5, 5, 9, 5, 11, 7.5, 21.5, 7.5, 21.5, 19], close: true);
      line(2.5, 10.5, 21.5, 10.5);
    case HoloGlyph.file:
      poly([5, 2.5, 14, 2.5, 19, 7.5, 19, 21.5, 5, 21.5], close: true);
      poly([14, 2.5, 14, 7.5, 19, 7.5]);
      line(8, 12, 16, 12);
      line(8, 15.5, 16, 15.5);
      line(8, 19, 12.5, 19);
    case HoloGlyph.image:
      rrect(2.5, 4.5, 21.5, 19.5);
      poly([2.5, 17, 9, 11, 14, 15.5, 16.5, 13, 21.5, 17.5]);
      circle(16, 8.8, 1.6);
    case HoloGlyph.video:
      rrect(2.5, 6, 16, 18);
      poly([16, 10, 21.5, 7, 21.5, 17, 16, 14]);
    case HoloGlyph.audio:
      poly([3, 9.5, 7, 9.5, 12, 5, 12, 19, 7, 14.5, 3, 14.5], close: true);
      arc(12, 12, 4.5, -45, 90);
      arc(12, 12, 8, -45, 90);
    case HoloGlyph.play:
      solid([7, 4.5, 19.5, 12, 7, 19.5]);
    case HoloGlyph.pause:
      (fill ??= Path())
        ..addRRect(RRect.fromLTRBR(6.5, 4.5, 10, 19.5, const Radius.circular(1)))
        ..addRRect(RRect.fromLTRBR(14, 4.5, 17.5, 19.5, const Radius.circular(1)));
    case HoloGlyph.next:
      solid([5, 5, 15.5, 12, 5, 19]);
      line(18.5, 5, 18.5, 19);
    case HoloGlyph.prev:
      solid([19, 5, 8.5, 12, 19, 19]);
      line(5.5, 5, 5.5, 19);
    case HoloGlyph.shuffle:
      poly([3, 7, 7, 7, 15, 17, 20, 17]);
      poly([3, 17, 7, 17, 9.5, 13.8]);
      poly([12.5, 10.2, 15, 7, 20, 7]);
      poly([17.5, 4.5, 20, 7, 17.5, 9.5]);
      poly([17.5, 14.5, 20, 17, 17.5, 19.5]);
    case HoloGlyph.repeat:
      poly([4, 11, 4, 7, 19, 7]);
      poly([16.5, 4.5, 19, 7, 16.5, 9.5]);
      poly([20, 13, 20, 17, 5, 17]);
      poly([7.5, 14.5, 5, 17, 7.5, 19.5]);
    case HoloGlyph.heart || HoloGlyph.heartFull:
      final heart = Path()
        ..moveTo(12, 20)
        ..cubicTo(4, 14.5, 2.5, 11, 2.5, 8.3)
        ..cubicTo(2.5, 5.5, 4.7, 3.8, 7.2, 3.8)
        ..cubicTo(9.3, 3.8, 11, 5, 12, 6.8)
        ..cubicTo(13, 5, 14.7, 3.8, 16.8, 3.8)
        ..cubicTo(19.3, 3.8, 21.5, 5.5, 21.5, 8.3)
        ..cubicTo(21.5, 11, 20, 14.5, 12, 20)
        ..close();
      p.addPath(heart, Offset.zero);
      if (glyph == HoloGlyph.heartFull) (fill ??= Path()).addPath(heart, Offset.zero);
    case HoloGlyph.plus:
      line(12, 4, 12, 20);
      line(4, 12, 20, 12);
    case HoloGlyph.close:
      line(5.5, 5.5, 18.5, 18.5);
      line(18.5, 5.5, 5.5, 18.5);
    case HoloGlyph.back:
      poly([15, 4, 7, 12, 15, 20]);
    case HoloGlyph.forward:
      poly([9, 4, 17, 12, 9, 20]);
    case HoloGlyph.bell || HoloGlyph.bellOff:
      p.moveTo(5, 17);
      p.lineTo(6.5, 15);
      p.lineTo(6.5, 10.5);
      p.arcToPoint(const Offset(17.5, 10.5), radius: const Radius.circular(5.5));
      p.lineTo(17.5, 15);
      p.lineTo(19, 17);
      p.close();
      arc(12, 18.5, 2.3, 0, 180);
      if (glyph == HoloGlyph.bellOff) line(3.5, 3.5, 20.5, 20.5);
    case HoloGlyph.trash:
      line(3.5, 6.5, 20.5, 6.5);
      poly([9, 6.5, 9.5, 3.5, 14.5, 3.5, 15, 6.5]);
      poly([5.5, 6.5, 7, 21, 17, 21, 18.5, 6.5]);
      line(10, 10.5, 10, 17);
      line(14, 10.5, 14, 17);
    case HoloGlyph.check:
      poly([4, 12.5, 9.5, 18, 20, 6]);
    case HoloGlyph.warn:
      poly([12, 3, 22, 20.5, 2, 20.5], close: true);
      line(12, 9.5, 12, 14.5);
      dot(12, 17.5);
    case HoloGlyph.list:
      for (final y in [6.0, 12.0, 18.0]) {
        dot(4.5, y);
        line(8.5, y, 20.5, y);
      }
    case HoloGlyph.more:
      dot(5.5, 12, 1.5);
      dot(12, 12, 1.5);
      dot(18.5, 12, 1.5);
    case HoloGlyph.edit:
      poly([4, 20, 5, 15.5, 16, 4.5, 19.5, 8, 8.5, 19, 4, 20], close: true);
      line(13.5, 7, 17, 10.5);
    case HoloGlyph.send:
      poly([3, 11, 21, 3, 14, 21, 11, 13, 3, 11], close: true);
      line(11, 13, 21, 3);
    case HoloGlyph.upload:
      poly([12, 16, 12, 3]);
      poly([7, 8, 12, 3, 17, 8]);
      poly([4, 15, 4, 20.5, 20, 20.5, 20, 15]);
    case HoloGlyph.download:
      poly([12, 3, 12, 16]);
      poly([7, 11, 12, 16, 17, 11]);
      poly([4, 15, 4, 20.5, 20, 20.5, 20, 15]);
    case HoloGlyph.share:
      circle(18, 5.5, 2.5);
      circle(6, 12, 2.5);
      circle(18, 18.5, 2.5);
      line(8.3, 10.8, 15.7, 6.7);
      line(8.3, 13.2, 15.7, 17.3);
    case HoloGlyph.lock:
      rrect(4.5, 10.5, 19.5, 21);
      p.moveTo(8, 10.5);
      p.lineTo(8, 7.5);
      p.arcToPoint(const Offset(16, 7.5), radius: const Radius.circular(4));
      p.lineTo(16, 10.5);
      line(12, 14.5, 12, 17);
    case HoloGlyph.user:
      circle(12, 8, 4);
      p.moveTo(4, 21);
      p.arcToPoint(const Offset(20, 21), radius: const Radius.circular(8.5));
    case HoloGlyph.users:
      circle(9, 8.5, 3.5);
      p.moveTo(2.5, 20.5);
      p.arcToPoint(const Offset(15.5, 20.5), radius: const Radius.circular(7));
      arc(16.5, 8, 3.2, -90, 200);
      p.moveTo(17.5, 13.5);
      p.arcToPoint(const Offset(21.5, 20.5), radius: const Radius.circular(6.5));
    case HoloGlyph.search:
      circle(10.5, 10.5, 6.5);
      line(15.3, 15.3, 20.5, 20.5);
    case HoloGlyph.refresh:
      arc(12, 12, 8, -60, 300);
      poly([16, 3.5, 16.2, 7.3, 20, 7]);
    case HoloGlyph.home:
      poly([3, 11, 12, 3.5, 21, 11]);
      poly([5.5, 9, 5.5, 20.5, 18.5, 20.5, 18.5, 9]);
      rrect(10, 14, 14, 20.5, 1);
    case HoloGlyph.speed:
      arc(12, 14, 9, 180, 180);
      line(12, 14, 16.5, 8.5);
      dot(12, 14, 1.5);
      line(3, 14, 5, 14);
      line(19, 14, 21, 14);
    case HoloGlyph.notes:
      rrect(5, 4, 19, 21.5, 2);
      line(9, 2.5, 9, 6);
      line(15, 2.5, 15, 6);
      line(8.5, 10.5, 15.5, 10.5);
      line(8.5, 14, 15.5, 14);
      line(8.5, 17.5, 12.5, 17.5);
    case HoloGlyph.control:
      // la pantalla de la PC con su pie y, dentro, el puntero
      rrect(2.5, 3.5, 21.5, 16, 1.6);
      line(12, 16, 12, 19.5);
      line(7.5, 20.5, 16.5, 20.5);
      poly([10, 6.5, 10, 13, 11.7, 11.4, 13, 14.2, 14.3, 13.6, 13, 10.9, 15.2, 10.7], close: true);
  }
  return (stroke: p, fill: fill);
}
