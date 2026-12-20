/// La pestaña **TV**: primero buscar televisores (solo televisores: LG y TCL) y, al elegir uno, su mando.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../KYORA/data/tv/tv_device.dart';
import '../../../KYORA/state/tv_controller.dart';
import '../../state/hera_state.dart';
import '../../theme/widgets.dart';
import '../actions.dart';
import '../shell.dart';
import 'tv_apps.dart';
import 'tv_only.dart';
import 'tv_widgets.dart';

class TvTab extends StatelessWidget {
  const TvTab({super.key});

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    // escucha al estado: elegir (o dejar) un televisor cambia toda la pestaña
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final control = state.tv;
        return control == null ? const _Finder() : _Remote(control);
      },
    );
  }
}

// ── buscar ──────────────────────────────────────────────────────────────────

class _Finder extends StatefulWidget {
  const _Finder();

  @override
  State<_Finder> createState() => _FinderState();
}

class _FinderState extends State<_Finder> {
  final _ip = TextEditingController();
  int _brand = 0;
  bool _linking = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final directory = HeraScope.of(context).services.tvDirectory;
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(directory.search()));
  }

  @override
  void dispose() {
    _ip.dispose();
    super.dispose();
  }

  Future<void> _link(HeraState state) async {
    final host = _ip.text.trim();
    if (!RegExp(r'^(\d{1,3}\.){3}\d{1,3}$').hasMatch(host)) {
      heraToast(context, 'Escribe la dirección IP del televisor, por ejemplo 192.168.1.20.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _linking = true);
    final tv = await state.services.tvProbe(host);
    if (!mounted) return;
    setState(() => _linking = false);
    if (tv == null) {
      heraToast(context, 'En $host no contesta ningún televisor LG o TCL.');
      return;
    }
    state.services.tvDirectory.add(tv);
    state.openTv(tv.id);
  }

  Future<void> _menu(HeraState state, TvDevice tv) => showActionSheet(
    context,
    leading: const HeraIconBox(Icons.tv_rounded),
    title: tv.name,
    subtitle: '${tvBrandName(tv.brand)} · ${tv.host}',
    actions: [
      HeraAction(
        id: 'tv-rename',
        icon: Icons.edit_rounded,
        label: 'Renombrar',
        detail: 'El nombre con que lo ves aquí',
        run: (context) async {
          final name = await heraAskText(context, title: 'Nombre del televisor', initial: tv.name);
          if (name != null) state.services.tvDirectory.update(tv.copyWith(name: name));
        },
      ),
      HeraAction(
        id: 'tv-forget',
        icon: Icons.delete_rounded,
        label: 'Olvidar',
        detail: 'Volverá a pedir permiso si aparece',
        danger: true,
        run: (context) async => state.services.tvDirectory.forget(tv.id),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    final directory = state.services.tvDirectory;
    return ListenableBuilder(
      listenable: directory,
      builder: (context, _) {
        final devices = [
          for (final tv in directory.devices)
            if (_brand == 0 || (_brand == 1 ? tv.brand == 'lg' : tv.brand == 'androidtv')) tv,
        ];
        final found = directory.devices.where((tv) => directory.isFound(tv.id)).length;
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            HeraCard(
              sand: true,
              child: Row(
                children: [
                  if (directory.searching)
                    const SizedBox(width: 40, height: 40, child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator(strokeWidth: 3)))
                  else
                    const HeraIconBox.wine(Icons.tv_rounded),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(directory.searching ? 'Buscando televisores…' : (found == 1 ? '1 televisor en la red' : '$found televisores en la red'), style: hTitle(15)),
                        Text('En la misma Wi-Fi que este teléfono', style: hBody(12, color: Hc.muted)),
                      ],
                    ),
                  ),
                  HeraButton(key: const Key('tv-scan'), label: 'Escanear', small: true, onTap: directory.searching ? null : () => unawaited(directory.search())),
                ],
              ),
            ),
            const SizedBox(height: 10),
            HeraChips(labels: const ['Todos', 'LG', 'TCL'], selected: _brand, onSelected: (i) => setState(() => _brand = i)),
            const SizedBox(height: 10),
            if (devices.isEmpty)
              HeraEmpty(
                icon: Icons.tv_off_rounded,
                text: directory.searching ? 'Un momento…' : 'No veo ningún televisor. Enciéndelo y comprueba que está en tu Wi-Fi.',
              )
            else
              HeraList(
                children: [
                  for (final tv in devices)
                    HeraRow(
                      key: Key('tv-row-${tv.id}'),
                      leading: HeraIconBox(Icons.tv_rounded, color: directory.isFound(tv.id) ? Hc.pink : Hc.sand),
                      title: tv.name,
                      subtitle: '${tvBrandName(tv.brand)} · ${directory.isFound(tv.id) ? tv.host : 'sin respuesta'}',
                      trailing: HeraButton(
                        key: Key('tv-open-${tv.id}'),
                        label: directory.isFound(tv.id) ? 'Controlar' : 'Conectar',
                        small: true,
                        soft: !directory.isFound(tv.id),
                        onTap: () => state.openTv(tv.id),
                      ),
                      onLongPress: () => unawaited(_menu(state, tv)),
                    ),
                ],
              ),
            const HeraSection('¿No aparece tu televisor?'),
            HeraCard(
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('tv-ip'),
                      controller: _ip,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(hintText: 'IP: 192.168.1.20', isDense: true),
                      onSubmitted: (_) => unawaited(_link(state)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  HeraButton(key: const Key('tv-link'), label: _linking ? 'Probando…' : 'Vincular IP', small: true, onTap: _linking ? null : () => unawaited(_link(state))),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

// ── el mando ────────────────────────────────────────────────────────────────

class _Remote extends StatelessWidget {
  const _Remote(this.control);

  final TvController control;

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    return ListenableBuilder(
      listenable: control,
      builder: (context, _) {
        final tv = control.device;
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            ClipRRect(borderRadius: BorderRadius.circular(18), child: SizedBox(height: 120, child: CustomPaint(painter: _RoomPainter(on: control.online)))),
            const SizedBox(height: 10),
            Row(
              children: [
                HeraRoundButton(key: const Key('tv-list'), icon: Icons.arrow_back_rounded, color: Hc.sand, size: 38, tooltip: 'Otros televisores', onTap: () => state.openTv(null)),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    key: const Key('tv-name'),
                    onTap: () async {
                      final name = await heraAskText(context, title: 'Nombre del televisor', initial: tv.name);
                      if (name == null) return;
                      final saved = state.services.tvDirectory.byId(tv.id);
                      if (saved != null) state.services.tvDirectory.update(saved.copyWith(name: name));
                      control.rename(name);
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(child: Text(tv.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: hTitle(17))),
                            const SizedBox(width: 6),
                            const Icon(Icons.edit_rounded, size: 14, color: Hc.muted),
                          ],
                        ),
                        Text('${tvBrandName(tv.brand)} · ${control.online ? 'conectada' : 'sin conexión'}', key: const Key('tv-status'), style: hBody(12, color: control.online ? Hc.ok : Hc.muted)),
                      ],
                    ),
                  ),
                ),
                TvPowerButton(control),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: HeraButton(key: const Key('tv-only'), label: 'Solo control', icon: Icons.settings_remote_rounded, soft: true, small: true, expand: true, onTap: () => heraPush<void>(context, TvOnlyScreen(control))),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: HeraButton(key: const Key('tv-apps'), label: 'Apps y teclado', icon: Icons.apps_rounded, small: true, expand: true, onTap: () => heraPush<void>(context, TvAppsScreen(control))),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TvStatusCard(control),
            TvShortcuts(control),
            const SizedBox(height: 14),
            Center(child: TvDpad(control)),
            const SizedBox(height: 14),
            TvDials(control),
            const SizedBox(height: 14),
            TvMediaRow(control),
          ],
        );
      },
    );
  }
}

/// El dibujo de la sala: la pared, el mueble, la tele (encendida o no), una planta y una lámpara.
class _RoomPainter extends CustomPainter {
  const _RoomPainter({required this.on});

  final bool on;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final paint = Paint();
    RRect box(double x, double y, double bw, double bh, [double r = 4]) => RRect.fromRectAndRadius(Rect.fromLTWH(x, y, bw, bh), Radius.circular(r));

    canvas.drawRect(Offset.zero & size, paint..color = Hc.sand);
    canvas.drawRect(Rect.fromLTWH(0, h * 0.86, w, h * 0.14), paint..color = Hc.sandLine);

    // la tele
    final tv = Rect.fromLTWH(w * 0.27, h * 0.1, w * 0.46, h * 0.52);
    canvas.drawRRect(RRect.fromRectAndRadius(tv, const Radius.circular(6)), paint..color = Hc.ink);
    final screen = tv.deflate(4);
    if (on) {
      paint.shader = const LinearGradient(colors: [Hc.wine, Color(0xFFC0566A)], begin: Alignment.bottomLeft, end: Alignment.topRight).createShader(screen);
    } else {
      paint.color = Hc.dark;
    }
    canvas.drawRRect(RRect.fromRectAndRadius(screen, const Radius.circular(3)), paint);
    paint.shader = null;
    canvas.drawRect(Rect.fromLTWH(w * 0.48, tv.bottom, w * 0.04, h * 0.06), paint..color = Hc.ink);

    // el mueble
    canvas.drawRRect(box(w * 0.18, h * 0.67, w * 0.64, h * 0.19, 6), paint..color = Hc.wine);
    for (var i = 1; i < 3; i++) {
      canvas.drawRect(Rect.fromLTWH(w * (0.18 + 0.64 * i / 3), h * 0.69, 1.5, h * 0.15), paint..color = Hc.sandLine);
    }

    // la planta
    canvas.drawRRect(box(w * 0.07, h * 0.66, w * 0.06, h * 0.2), paint..color = Hc.surface);
    paint.color = Hc.ok;
    for (final (dx, dy, r) in const [(0.10, 0.50, 0.11), (0.075, 0.58, 0.085), (0.128, 0.60, 0.085)]) {
      canvas.drawCircle(Offset(w * dx, h * dy), h * r, paint);
    }

    // la lámpara
    canvas.drawRect(Rect.fromLTWH(w * 0.898, h * 0.32, 2.5, h * 0.54), paint..color = Hc.ink);
    final shade = Path()
      ..moveTo(w * 0.875, h * 0.2)
      ..lineTo(w * 0.928, h * 0.2)
      ..lineTo(w * 0.95, h * 0.38)
      ..lineTo(w * 0.853, h * 0.38)
      ..close();
    canvas.drawPath(shade, paint..color = Hc.pink);
  }

  @override
  bool shouldRepaint(_RoomPainter old) => old.on != on;
}
