/// La primera pantalla del Control: los **dispositivos** que se pueden manejar (la PC y las televisiones de la Wi-Fi), cada uno como un modelo
/// de holograma que gira despacio y, debajo, su nombre y cómo está. Se toca uno y el Control se adapta a él.
library;

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../holo/holo.dart';
import '../widgets/edge_motion.dart';
import '../widgets/hack_text.dart';
import 'control_buttons.dart';
import 'device_models.dart';

/// Cómo está un dispositivo (el color del punto).
enum HubTone { on, off, warn }

/// Un dispositivo de la cuadrícula.
class HubEntry {
  const HubEntry({required this.id, required this.kind, required this.name, required this.status, this.tone = HubTone.off, this.enabled = true});

  final String id;
  final DeviceKind kind;
  final String name;

  /// «EN LÍNEA», «APAGADA», «SIN SEÑAL»…
  final String status;
  final HubTone tone;

  /// Si se puede abrir (una PC apagada no).
  final bool enabled;
}

class DevicesHub extends StatefulWidget {
  const DevicesHub({super.key, required this.entries, required this.searching, required this.onOpen, required this.onSearch, this.note = ''});

  final List<HubEntry> entries;
  final bool searching;
  final void Function(HubEntry entry) onOpen;
  final VoidCallback onSearch;

  /// Un aviso de abajo (p. ej. «La PC está apagada»).
  final String note;

  @override
  State<DevicesHub> createState() => _DevicesHubState();
}

class _DevicesHubState extends State<DevicesHub> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 18))..repeat();

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final entries = widget.entries;
    final hasTv = entries.any((e) => e.kind == DeviceKind.tv);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EdgeSlot(
            child: SizedBox(
              height: 34,
              child: Row(
                children: [
                  HackText('DISPOSITIVOS', textKey: const Key('hub-title'), style: Holo.label(size: 12, color: c.ink, spacing: 2.4)),
                  const SizedBox(width: 10),
                  Text('${entries.length}', style: Holo.label(size: 10, color: c.dim, glow: false)),
                  const Spacer(),
                  ControlButton(
                    key: const Key('hub-search'),
                    label: widget.searching ? 'BUSCANDO…' : 'BUSCAR',
                    enabled: !widget.searching,
                    onTap: widget.onSearch,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                const gap = 12.0;
                final n = entries.isEmpty ? 1 : entries.length;
                final fit = (box.maxWidth - gap * (n - 1)) / n;
                final width = fit.clamp(150.0, 240.0);
                final scrolls = width * n + gap * (n - 1) > box.maxWidth + 0.5;
                final cards = [
                  for (var i = 0; i < entries.length; i++)
                    SizedBox(
                      width: width,
                      child: _DeviceCard(entry: entries[i], spin: _spin, phase: i * 0.21, onTap: () => widget.onOpen(entries[i])),
                    ),
                ];
                final row = Row(mainAxisSize: MainAxisSize.min, children: [for (var i = 0; i < cards.length; i++) ...[if (i > 0) const SizedBox(width: gap), cards[i]]]);
                return HoloMaterialize(
                  child: scrolls
                      ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: SizedBox(height: box.maxHeight, child: row))
                      : Center(child: SizedBox(height: box.maxHeight, child: row)),
                );
              },
            ),
          ),
          SizedBox(
            height: 30,
            child: Center(
              child: Text(
                widget.note.isNotEmpty ? widget.note : (hasTv ? '' : 'No veo ninguna televisión en esta Wi-Fi. Enciéndela y pulsa BUSCAR.'),
                key: const Key('hub-note'),
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: Holo.text(size: 11, color: widget.note.isNotEmpty ? c.warn : c.dim),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({required this.entry, required this.spin, required this.phase, required this.onTap});

  final HubEntry entry;
  final Animation<double> spin;
  final double phase;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tone = switch (entry.tone) {
      HubTone.on => c.accent,
      HubTone.warn => c.warn,
      HubTone.off => c.dim,
    };
    final live = entry.enabled && entry.tone == HubTone.on;
    return GestureDetector(
      key: Key('device-${entry.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: c.accent.withValues(alpha: live ? 0.07 : 0.03),
          border: Border.all(color: c.accent.withValues(alpha: live ? 0.6 : 0.25)),
        ),
        child: Column(
          children: [
            Expanded(
              child: RepaintBoundary(
                child: CustomPaint(
                  key: Key('model-${entry.id}'),
                  size: Size.infinite,
                  painter: DeviceModelPainter(kind: entry.kind, color: c.accent, active: live, dim: !live, spin: spin, phase: phase),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(entry.name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 11, color: live ? c.ink : c.dim, glow: false, spacing: 1.6)),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(width: 6, height: 6, decoration: BoxDecoration(shape: BoxShape.circle, color: tone)),
                const SizedBox(width: 5),
                Text(entry.status, key: Key('status-${entry.id}'), style: Holo.label(size: 8.5, color: tone, glow: false, spacing: 1.4)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
