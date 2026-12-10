import 'package:flutter/material.dart';

import '../../data/system_info.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';

/// Lo que dicen los iconos de la barra de arriba (Wi-Fi, datos, BT y batería), en pequeño.
class StatusIcons extends StatelessWidget {
  const StatusIcons({super.key, this.stats});

  final SystemStats? stats;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = stats;
    Widget icon(HoloGlyph glyph, bool? on) => Padding(
      padding: const EdgeInsets.only(left: 12),
      child: HoloIcon(glyph, size: 18, color: on == true ? c.ink : c.dim.withValues(alpha: 0.5), glow: on == true),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        icon(HoloGlyph.data, s?.mobileData),
        icon(HoloGlyph.wifi, s?.wifi),
        icon(HoloGlyph.bluetooth, s?.bluetooth),
        const SizedBox(width: 12),
        HoloIcon(HoloGlyph.battery, size: 20, color: c.ink),
        const SizedBox(width: 6),
        Text(s?.battery == null ? '' : '${s!.battery}%', style: Holo.mono(size: 12, color: c.ink)),
      ],
    );
  }
}
