import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/presence.dart';
import '../state/locations_controller.dart';
import '../state/users_controller.dart';
import '../theme.dart';
import 'settings_rows.dart';

/// **Ubicaciones** (solo el administrador): el mapa en vivo de las cuentas que aceptaron compartirla en HERA, y la lista con lo que se
/// sabe de cada una. Tocar a alguien centra el mapa en su posición.
class LocationsPage extends StatefulWidget {
  const LocationsPage({super.key, required this.users, this.focus, this.tiles, this.now});

  final UsersController users;

  /// La cuenta que se quiere ver al abrir.
  final String? focus;

  /// De dónde salen los cuadros del mapa (en las pruebas, falso).
  final TileProvider? tiles;
  final DateTime Function()? now;

  @override
  State<LocationsPage> createState() => _LocationsPageState();
}

class _LocationsPageState extends State<LocationsPage> {
  late final LocationsController _ctrl = LocationsController(widget.users.backend);
  final _map = MapController();
  late String? _focus = widget.focus;
  Timer? _clock;

  /// Lo último a lo que se movió el mapa, para seguir a quien se mira sin pelear con los gestos.
  LatLng? _shown;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_follow);
    _ctrl.start();
    // los «hace 20 s» avanzan solos
    _clock = Timer.periodic(const Duration(seconds: 5), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock?.cancel();
    _ctrl.dispose();
    _map.dispose();
    super.dispose();
  }

  List<PresenceEntry> get _people => [for (final e in widget.users.entries) if (!e.me) e];

  LatLng? _position(String? id) {
    final l = _ctrl.byUser[id];
    return l == null || !l.hasPosition ? null : LatLng(l.lat!, l.lng!);
  }

  /// Mueve el mapa cuando quien se está mirando se mueve. Sin nadie elegido, se elige al primero con posición.
  void _follow() {
    if (!_ready || !mounted) return;
    if (_focus == null) {
      for (final e in _people) {
        if (_position(e.id) != null) {
          setState(() => _focus = e.id);
          break;
        }
      }
    }
    final at = _position(_focus);
    if (at == null || at == _shown) return;
    final first = _shown == null;
    _shown = at;
    _map.move(at, first ? 15 : _map.camera.zoom);
  }

  void _pick(String id) {
    setState(() => _focus = id);
    _shown = null;
    _follow();
  }

  Future<void> _openMaps(LatLng at) async {
    await launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=${at.latitude},${at.longitude}'), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
              child: Row(
                children: [
                  IconButton(key: const Key('locations-back'), tooltip: 'Volver', icon: Icon(Icons.arrow_back_rounded, color: c.ink), onPressed: () => Navigator.of(context).pop()),
                  Text('UBICACIONES', style: lcdStatus(size: 17, color: c.accent)),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final wide = box.maxWidth > box.maxHeight;
                  final list = ListenableBuilder(listenable: _ctrl, builder: (context, _) => _list(context));
                  return Flex(
                    direction: wide ? Axis.horizontal : Axis.vertical,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: wide ? 300 : null, height: wide ? null : box.maxHeight * 0.4, child: list),
                      Expanded(child: _buildMap(context)),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(BuildContext context) {
    final c = context.colors;
    final now = (widget.now ?? DateTime.now)();
    final people = _people;
    if (_ctrl.loading) return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 12, 12),
      children: [
        if (_ctrl.error != null) Text(_ctrl.error!, key: const Key('locations-error'), style: lcdStatus(size: 15, color: c.warn)),
        if (people.isEmpty) Text('Aún no hay cuentas. Créalas en Usuarios.', style: lcdStatus(size: 15, color: c.dim)),
        for (final e in people)
          SettingsRow(
            key: Key('location-row-${e.username}'),
            leading: Icon(_position(e.id) == null ? Icons.location_off_outlined : Icons.location_on_rounded, color: _position(e.id) == null ? c.dim : c.accent, size: 24),
            title: e.username,
            subtitle: locationText(_ctrl.byUser[e.id], now),
            subtitleColor: e.id == _focus ? c.ink : null,
            trailing: _position(e.id) == null
                ? null
                : IconButton(key: Key('location-open-${e.username}'), tooltip: 'Abrir en Google Maps', icon: Icon(Icons.open_in_new_rounded, size: 20, color: c.accent), onPressed: () => unawaited(_openMaps(_position(e.id)!))),
            onTap: () => _pick(e.id),
          ),
      ],
    );
  }

  Widget _buildMap(BuildContext context) {
    final c = context.colors;
    return FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter: const LatLng(20, -100),
        initialZoom: 3,
        onMapReady: () {
          _ready = true;
          _follow();
        },
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.kyora.kyora_chat',
          tileProvider: widget.tiles,
          // el mapa en oscuro, como el resto de Kyora
          tileBuilder: darkModeTileBuilder,
        ),
        ListenableBuilder(
          listenable: _ctrl,
          builder: (context, _) => MarkerLayer(
            markers: [
              for (final e in _people)
                if (_position(e.id) case final at?)
                  Marker(
                    point: at,
                    width: 120,
                    height: 58,
                    alignment: Alignment.topCenter,
                    child: GestureDetector(
                      onTap: () => _pick(e.id),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: c.background, borderRadius: BorderRadius.circular(8), border: Border.all(color: e.id == _focus ? c.accent : c.edge)),
                            child: Text(e.username, key: Key('location-pin-${e.username}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: c.ink, fontSize: 12)),
                          ),
                          Icon(Icons.location_on_rounded, color: c.accent, size: 30),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        ),
        // OpenStreetMap pide que se diga de quién es el mapa
        Align(
          alignment: Alignment.bottomRight,
          child: ColoredBox(
            color: c.background.withValues(alpha: .7),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), child: Text('© OpenStreetMap', style: TextStyle(color: c.dim, fontSize: 11))),
          ),
        ),
      ],
    );
  }
}
