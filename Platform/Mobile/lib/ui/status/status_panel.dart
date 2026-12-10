import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/server_stats.dart';
import '../../data/system_info.dart';
import '../../data/weather_service.dart';
import '../../state/server_controller.dart';
import '../../state/system_controller.dart';
import '../../state/weather_controller.dart';
import '../../theme.dart';
import '../../util/format.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_panel.dart';

/// El **panel de estado** (deslizar a la izquierda desde cualquier sección): una columna a la derecha con anillos y cifras del Wi-Fi, los datos
/// móviles, el Bluetooth, el clima, la batería, la memoria y el almacenamiento (el del teléfono y el del servidor). Tocar el Wi-Fi, los datos
/// o el Bluetooth abre su panel de Android (una app no puede encenderlos por su cuenta). Con [compact] es la versión pequeña que se ve siempre
/// en la esquina del inicio: los mismos datos, con anillos y letras más chicos.
class StatusPanel extends StatefulWidget {
  const StatusPanel({super.key, this.system, this.weather, this.server, this.onClose, this.compact = false});

  final SystemController? system;
  final WeatherController? weather;
  final ServerController? server;
  final VoidCallback? onClose;
  final bool compact;

  /// El ancho del panel (el grande y el del inicio).
  static const width = 360.0;
  static const compactWidth = 236.0;

  @override
  State<StatusPanel> createState() => _StatusPanelState();
}

class _StatusPanelState extends State<StatusPanel> {
  @override
  void initState() {
    super.initState();
    widget.system?.watch();
    if (widget.weather?.weather == null) unawaited(widget.weather?.refresh());
  }

  @override
  void dispose() {
    widget.system?.unwatch();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final small = widget.compact;
    final ring = small ? 34.0 : 54.0;
    return ListenableBuilder(
      listenable: Listenable.merge([?widget.system, ?widget.weather, ?widget.server]),
      builder: (context, _) {
        final stats = widget.system?.stats;
        final weather = widget.weather?.weather;
        final quotas = widget.server?.quotaList ?? const <Quota>[];
        Quota? quota(QuotaId id) => quotas.where((q) => q.id == id).firstOrNull;
        final db = quota(QuotaId.db), files = quota(QuotaId.files);
        return HoloPanel(
          key: Key(small ? 'home-status' : 'status-panel'),
          padding: small ? const EdgeInsets.fromLTRB(10, 8, 10, 6) : const EdgeInsets.fromLTRB(16, 14, 16, 14),
          radius: small ? 12 : 16,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text('ESTADO', style: Holo.label(size: small ? 10 : 14, color: c.ink)),
                  const Spacer(),
                  Text(clockText(DateTime.now()), style: Holo.mono(size: small ? 10 : 12, color: c.dim)),
                ],
              ),
              SizedBox(height: small ? 4 : 8),
              const HoloLine(),
              SizedBox(height: small ? 2 : 6),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    Row(
                      children: [
                        Expanded(child: _Toggle(key: const Key('status-wifi'), ring: ring, glyph: HoloGlyph.wifi, label: 'WIFI', on: stats?.wifi, onTap: () => unawaited(widget.system?.openWifi()))),
                        Expanded(child: _Toggle(key: const Key('status-data'), ring: ring, glyph: HoloGlyph.data, label: 'DATOS', on: stats?.mobileData, onTap: () => unawaited(widget.system?.openMobileData()))),
                        Expanded(child: _Toggle(key: const Key('status-bt'), ring: ring, glyph: HoloGlyph.bluetooth, label: 'BT', on: stats?.bluetooth, onTap: () => unawaited(widget.system?.openBluetooth()))),
                      ],
                    ),
                    _Row(
                      compact: small,
                      key: const Key('status-weather'),
                      label: 'CLIMA',
                      ring: HoloRing(value: null, size: ring, child: HoloIcon(HoloGlyph.weather, size: ring * 0.44)),
                      value: weather == null ? '—' : '${weather.temperature.round()}°',
                      detail: weather == null ? (widget.weather?.city == null ? 'Elige tu ciudad en Config' : 'Sin datos') : '${weatherLabel(weather.code)} · ${weather.city}',
                    ),
                    _Row(
                      compact: small,
                      key: const Key('status-battery'),
                      label: 'BAT',
                      ring: _ring(stats?.battery == null ? null : stats!.battery! / 100, HoloGlyph.battery),
                      value: stats?.battery == null ? '—' : '${stats!.battery} %',
                      detail: stats == null ? '' : (stats.charging ? 'Cargando' : 'Con batería'),
                    ),
                    _Row(
                      compact: small,
                      key: const Key('status-ram'),
                      label: 'RAM',
                      ring: _ring(stats?.ramUsed, HoloGlyph.ram),
                      value: stats?.ramUsed == null ? '—' : percent(stats!.ramUsed!),
                      detail: _used(stats?.ramTotal, stats?.ramFree),
                    ),
                    _Row(
                      compact: small,
                      key: const Key('status-storage'),
                      label: 'ALM · LOCAL',
                      ring: _ring(stats?.storageUsed, HoloGlyph.phone),
                      value: stats?.storageUsed == null ? '—' : percent(stats!.storageUsed!),
                      detail: _used(stats?.storageTotal, stats?.storageFree),
                    ),
                    _Row(
                      compact: small,
                      key: const Key('status-server'),
                      label: 'ALM · SERVER',
                      ring: _ring(files?.ratio, HoloGlyph.server),
                      value: files == null ? '—' : percent(files.ratio),
                      detail: files == null
                          ? (widget.server == null ? 'Sin servidor' : 'Midiendo…')
                          : 'Archivos ${humanSize(files.used)} de ${humanSize(files.limit)}\nBase ${humanSize(db?.used ?? 0)} de ${humanSize(db?.limit ?? 0)}',
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _ring(double? value, HoloGlyph glyph) {
    final size = widget.compact ? 34.0 : 54.0;
    return HoloRing(value: value, size: size, child: HoloIcon(glyph, size: size * 0.37));
  }

  static String _used(int? total, int? free) => total == null || free == null ? '' : '${humanSize(total - free)} de ${humanSize(total)}';
}

/// Un interruptor del sistema (Wi-Fi, datos, BT): su icono en un aro que se enciende si está activo. Tocarlo abre el panel de Android.
class _Toggle extends StatelessWidget {
  const _Toggle({super.key, required this.glyph, required this.label, required this.on, required this.onTap, this.ring = 54});

  final double ring;
  final HoloGlyph glyph;
  final String label;
  final bool? on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lit = on ?? false;
    return HoloTap(
      onTap: onTap,
      builder: (context, pressed) => Padding(
        padding: EdgeInsets.symmetric(vertical: ring < 50 ? 5 : 10),
        child: Column(
          children: [
            HoloRing(value: lit ? 1 : 0, size: ring, color: lit ? c.accent : c.dim, child: HoloIcon(glyph, size: ring * 0.37, color: lit ? c.accent : c.dim)),
            SizedBox(height: ring < 50 ? 3 : 6),
            Text(ring < 50 ? '$label ${on == null ? '—' : (lit ? 'ON' : 'OFF')}' : label, style: Holo.label(size: ring < 50 ? 8.5 : 10.5, color: lit ? c.ink : c.dim, glow: lit)),
            if (ring >= 50) Text(on == null ? '—' : (lit ? 'ON' : 'OFF'), style: Holo.mono(size: 11, color: lit ? c.accent : c.dim)),
          ],
        ),
      ),
    );
  }
}

/// Un renglón del panel: el anillo a la izquierda, el rótulo y la cifra grande, y el detalle debajo.
class _Row extends StatelessWidget {
  const _Row({super.key, required this.label, required this.ring, required this.value, required this.detail, this.compact = false});

  final bool compact;
  final String label;
  final Widget ring;
  final String value;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: EdgeInsets.symmetric(vertical: compact ? 4 : 9),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.accent.withValues(alpha: 0.12)))),
      child: Row(
        children: [
          ring,
          SizedBox(width: compact ? 9 : 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: compact ? 8.5 : 11, color: c.dim, glow: false))),
                    Text(value, style: Holo.label(size: compact ? 12.5 : 17, color: c.ink, spacing: 0.5, glow: !compact)),
                  ],
                ),
                if (detail.isNotEmpty) ...[
                  SizedBox(height: compact ? 1 : 4),
                  Text(
                    detail,
                    maxLines: compact ? 1 : null,
                    overflow: compact ? TextOverflow.ellipsis : null,
                    style: Holo.mono(size: compact ? 9.5 : 11.5, color: c.dim),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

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
