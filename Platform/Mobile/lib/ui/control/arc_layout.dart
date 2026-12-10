/// La forma del teclado del Control: un abanico de arcos de comandos a la izquierda y filas curvas de caracteres a la derecha, como el
/// teclado de la referencia. Todo se calcula en un lienzo de [ArcLayout.design] (900×280) que luego se escala al hueco de la sección.
///
/// Cada tecla es un **sector de anillo** (centro, radio interior y exterior, ángulo inicial y final), así que una sola forma sirve para
/// dibujar todas las teclas y saber cuál se toca (por distancia y ángulo, sin cajas).
library;

import 'dart:math' as math;
import 'dart:ui';

/// Cómo va el rótulo: a lo largo del arco (la mayoría) o a lo largo del radio (la tira de escritorios).
enum LabelFlow { along, radial }

/// Qué hace una tecla.
enum ArcAction {
  char,
  backspace,
  enter,
  shift,
  page,
  space,
  left,
  right,
  up,
  down,
  windows,
  apps,
  placeLeft,
  placeRight,
  volumeDown,
  volumeUp,
  mute,
  brightnessDown,
  brightnessUp,
  ctrl,
  alt,
  esc,
  tab,
  delete,
  focus,
  minimize,
  maximize,
  close,
  deskPrev,
  deskNew,
  deskNext,
}

class ArcKey {
  ArcKey({
    required this.id,
    required this.action,
    required this.label,
    required this.center,
    required this.r0,
    required this.r1,
    required this.a0,
    required this.a1,
    this.value = '',
    this.flow = LabelFlow.along,
    this.command = false,
  });

  final String id;
  final ArcAction action;

  /// Lo que se ve; en las letras, la letra en minúscula (el teclado la pone en mayúscula con Shift).
  final String label;

  /// Lo que escribe una tecla de carácter.
  final String value;
  final Offset center;
  final double r0, r1, a0, a1;
  final LabelFlow flow;

  /// Del abanico de comandos (rótulo en Orbitron) y no de los caracteres.
  final bool command;

  double get midAngle => (a0 + a1) / 2;
  double get midRadius => (r0 + r1) / 2;

  /// El centro de la tecla en el lienzo de diseño.
  Offset get mid => center + Offset(math.cos(midAngle), math.sin(midAngle)) * midRadius;

  /// Lo largo del arco por el medio (el espacio para el rótulo).
  double get span => (a1 - a0) * midRadius;

  bool contains(Offset p) {
    final d = p - center;
    final r = d.distance;
    if (r < r0 || r > r1) return false;
    final a = math.atan2(d.dy, d.dx);
    return a >= a0 && a <= a1;
  }

  /// La silueta, un poco más pequeña que su sector para que se vea el hueco entre teclas.
  Path path({double gap = 2.2}) => _cache ??= _sector(center, r0 + gap, r1 - gap, a0 + gap / r1 * 1.2, a1 - gap / r1 * 1.2);
  Path? _cache;
}

Path _sector(Offset c, double r0, double r1, double a0, double a1) {
  final outer = Rect.fromCircle(center: c, radius: r1);
  final inner = Rect.fromCircle(center: c, radius: r0);
  return Path()
    ..arcTo(outer, a0, a1 - a0, true)
    ..arcTo(inner, a1, a0 - a1, false)
    ..close();
}

double _deg(double d) => d * math.pi / 180;

/// Los caracteres de cada página.
enum CharPage { letters, symbols }

class ArcLayout {
  ArcLayout._(this.keys, this.panel);

  static const design = Size(900, 280);

  /// El centro del abanico (por debajo del borde) y sus anillos.
  static const fanCenter = Offset(250, 292);
  static const hollow = 76.0;
  static const fanStart = -160.0, fanEnd = -46.0;
  static const stripStart = -44.0, stripEnd = -32.0;
  static const ruler = (256.0, 264.0);

  /// El centro de las filas de la derecha: muy abajo, así salen apenas curvadas.
  static const rowCenter = Offset(800, 3500);
  static const rowHeight = 50.0, rowGap = 4.0, rowTop = 6.0, right = 896.0;

  final List<ArcKey> keys;

  /// Donde va la lista de ventanas o de apps cuando se abre (en el lugar de los caracteres).
  final Rect panel;

  static final Map<CharPage, ArcLayout> _cache = {};

  static ArcLayout of(CharPage page) => _cache[page] ??= _build(page);

  ArcKey? hit(Offset designPoint) {
    for (final k in keys) {
      if (k.contains(designPoint)) return k;
    }
    return null;
  }

  ArcKey? byId(String id) => keys.where((k) => k.id == id).firstOrNull;

  static ArcLayout _build(CharPage page) {
    final keys = <ArcKey>[..._fan()];
    final rows = page == CharPage.letters ? _letters : _symbols;
    for (var i = 0; i < rows.length; i++) {
      keys.addAll(_row(i, rows[i]));
    }
    // la lista va a la derecha de la tira de escritorios (su punta de fuera) y ocupa todo el alto
    final tip = fanCenter + Offset(math.cos(_deg(stripEnd)), math.sin(_deg(stripEnd))) * ruler.$1;
    return ArcLayout._(keys, Rect.fromLTRB(tip.dx + 8, 3, right, design.height - 3));
  }

  // ---------- el abanico de comandos ----------

  static List<ArcKey> _fan() {
    const rings = <(double, double, double, List<(String, ArcAction, String)>)>[
      (80, 120, 9, [('FOCO', ArcAction.focus, 'focus'), ('MIN', ArcAction.minimize, 'min'), ('MAX', ArcAction.maximize, 'max'), ('CERRAR', ArcAction.close, 'close')]),
      (124, 164, 9.5, [('CTRL', ArcAction.ctrl, 'ctrl'), ('ALT', ArcAction.alt, 'alt'), ('ESC', ArcAction.esc, 'esc'), ('TAB', ArcAction.tab, 'tab'), ('SUPR', ArcAction.delete, 'delete')]),
      (168, 208, 9.5, [
        ('VOL −', ArcAction.volumeDown, 'vol-down'),
        ('VOL +', ArcAction.volumeUp, 'vol-up'),
        ('SILENCIO', ArcAction.mute, 'mute'),
        ('BRILLO −', ArcAction.brightnessDown, 'bright-down'),
        ('BRILLO +', ArcAction.brightnessUp, 'bright-up'),
      ]),
      (212, 252, 10.5, [('VENTANAS', ArcAction.windows, 'windows'), ('APPS', ArcAction.apps, 'apps'), ('IZQUIERDA', ArcAction.placeLeft, 'place-left'), ('DERECHA', ArcAction.placeRight, 'place-right')]),
    ];
    final keys = <ArcKey>[];
    final a0 = _deg(fanStart), a1 = _deg(fanEnd);
    for (final (r0, r1, _, items) in rings) {
      final step = (a1 - a0) / items.length;
      for (var i = 0; i < items.length; i++) {
        final (label, action, id) = items[i];
        keys.add(ArcKey(id: 'cmd-$id', action: action, label: label, center: fanCenter, r0: r0, r1: r1, a0: a0 + step * i, a1: a0 + step * (i + 1), command: true));
      }
    }
    // la tira de los escritorios, a lo largo del radio (como NEW / OPEN / SAVE de la referencia)
    const strip = <(double, double, String, ArcAction, String)>[
      (80, 140, '< ESCR', ArcAction.deskPrev, 'desk-prev'),
      (144, 198, 'NUEVO', ArcAction.deskNew, 'desk-new'),
      (202, 252, 'ESCR >', ArcAction.deskNext, 'desk-next'),
    ];
    for (final (r0, r1, label, action, id) in strip) {
      keys.add(ArcKey(id: 'cmd-$id', action: action, label: label, center: fanCenter, r0: r0, r1: r1, a0: _deg(stripStart), a1: _deg(stripEnd), flow: LabelFlow.radial, command: true));
    }
    return keys;
  }

  /// Tamaño del rótulo de cada anillo del abanico (por radio interior).
  static double commandSize(ArcKey k) => switch (k.r0) {
    >= 212 => 10.5,
    >= 124 => 9.5,
    _ => 9,
  };

  // ---------- las filas de caracteres ----------

  static const _letters = <List<(String, double)>>[
    [('1', 1), ('2', 1), ('3', 1), ('4', 1), ('5', 1), ('6', 1), ('7', 1), ('8', 1), ('9', 1), ('0', 1), ('⌫', 1.5)],
    [('q', 1), ('w', 1), ('e', 1), ('r', 1), ('t', 1), ('y', 1), ('u', 1), ('i', 1), ('o', 1), ('p', 1)],
    [('a', 1), ('s', 1), ('d', 1), ('f', 1), ('g', 1), ('h', 1), ('j', 1), ('k', 1), ('l', 1), ('ñ', 1)],
    [('⇧', 1.4), ('z', 1), ('x', 1), ('c', 1), ('v', 1), ('b', 1), ('n', 1), ('m', 1), (',', 1), ('.', 1), ('↵', 1.6)],
    [('?123', 1.4), ('←', 1), ('↑', 1), ('␣', 3), ('↓', 1), ('→', 1)],
  ];

  static const _symbols = <List<(String, double)>>[
    [('1', 1), ('2', 1), ('3', 1), ('4', 1), ('5', 1), ('6', 1), ('7', 1), ('8', 1), ('9', 1), ('0', 1), ('⌫', 1.5)],
    [('!', 1), ('@', 1), ('#', 1), (r'$', 1), ('%', 1), ('&', 1), ('*', 1), ('(', 1), (')', 1), ('?', 1)],
    [('-', 1), ('_', 1), ('=', 1), ('+', 1), ('/', 1), (r'\', 1), (':', 1), (';', 1), ('"', 1), ("'", 1)],
    [('€', 1.4), ('<', 1), ('>', 1), ('[', 1), (']', 1), ('{', 1), ('}', 1), ('|', 1), ('~', 1), ('^', 1), ('↵', 1.6)],
    [('ABC', 1.4), ('←', 1), ('↑', 1), ('␣', 3), ('↓', 1), ('→', 1)],
  ];

  static (ArcAction, String, String) _meaning(String face) => switch (face) {
    '⌫' => (ArcAction.backspace, 'key-backspace', ''),
    '↵' => (ArcAction.enter, 'key-enter', ''),
    '⇧' => (ArcAction.shift, 'key-shift', ''),
    '?123' || 'ABC' => (ArcAction.page, 'key-page', ''),
    '␣' => (ArcAction.space, 'key-space', ' '),
    '←' => (ArcAction.left, 'key-left', ''),
    '→' => (ArcAction.right, 'key-right', ''),
    '↑' => (ArcAction.up, 'key-up', ''),
    '↓' => (ArcAction.down, 'key-down', ''),
    _ => (ArcAction.char, 'char-$face', face),
  };

  /// ¿Cabe este punto en el lienzo sin pisar el abanico?
  static bool _free(Offset p) {
    if (p.dy < 3 || p.dy > design.height - 3 || p.dx > right || p.dx < 4) return false;
    final d = p - fanCenter;
    final angle = math.atan2(d.dy, d.dx) * 180 / math.pi;
    return !(d.distance < ruler.$2 + 6 && angle < stripEnd + 2);
  }

  static List<ArcKey> _row(int index, List<(String, double)> faces) {
    // el borde de arriba de la fila toca el borde derecho a la altura rowTop + index·(alto + hueco)
    final y = rowTop + index * (rowHeight + rowGap);
    final c = rowCenter;
    final r1 = (Offset(right, y) - c).distance;
    final r0 = r1 - rowHeight;
    Offset at(double r, double a) => c + Offset(math.cos(a), math.sin(a)) * r;
    bool fits(double a) => _free(at(r0, a)) && _free(at(r1, a));
    // desde la izquierda del todo (x≈300) hacia la derecha: el primer ángulo libre y el último
    var a = math.atan2(y - c.dy, 300 - c.dx);
    final stepA = 0.25 / r1;
    while (!fits(a) && at(r1, a).dx < right) {
      a += stepA;
    }
    final start = a;
    while (fits(a + stepA)) {
      a += stepA;
    }
    final end = a;
    final total = faces.fold<double>(0, (sum, f) => sum + f.$2);
    final keys = <ArcKey>[];
    var cursor = start;
    for (final (face, flex) in faces) {
      final width = (end - start) * flex / total;
      final (action, id, value) = _meaning(face);
      keys.add(ArcKey(id: id, action: action, label: face, value: value, center: c, r0: r0, r1: r1, a0: cursor, a1: cursor + width));
      cursor += width;
    }
    return keys;
  }
}
