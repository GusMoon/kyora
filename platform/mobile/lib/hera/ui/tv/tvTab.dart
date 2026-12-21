/// La pestaña **TV**: primero buscar televisores (solo televisores: LG y TCL) y, al elegir uno, su mando.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../kyora/data/tv/tvDevice.dart';
import '../../../kyora/state/tvController.dart';
import '../../state/heraState.dart';
import '../../theme/widgets.dart';
import '../actions.dart';
import '../shell.dart';
import 'tvApps.dart';
import 'tvOnly.dart';
import 'tvRoom.dart';
import 'tvWidgets.dart';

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
    state.openTv(state.services.tvDirectory.add(tv).id);
  }

  /// La preferida, arriba del todo: cómo está y a un toque.
  Widget _favorite(HeraState state, TvDevice tv) {
    final connected = state.favoriteConnected;
    final original = tvOriginal(tv);
    return HeraCard(
      key: const Key('tv-favorite'),
      radius: 22,
      padding: const EdgeInsets.all(14),
      onTap: () => state.openTv(tv.id),
      child: Row(
        children: [
          const HeraIconBox.wine(Icons.star_rounded, size: 44),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tvLabel(tv), maxLines: 1, overflow: TextOverflow.ellipsis, style: hTitle(17)),
                if (original != null) Text(original, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(10, color: Hc.muted)),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: connected == true ? Hc.ok : Hc.muted, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Text(
                      connected == null ? 'Comprobando…' : (connected ? 'Conectada' : 'No conectada'),
                      key: const Key('tv-favorite-status'),
                      style: hBody(12, weight: 700, color: connected == true ? Hc.ok : Hc.muted),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: Hc.muted),
        ],
      ),
    );
  }

  Future<void> _menu(HeraState state, TvDevice tv) => showActionSheet(
    context,
    leading: const HeraIconBox(Icons.tv_rounded),
    title: tvLabel(tv),
    subtitle: '${tvBrandName(tv.brand)} · ${tv.host}',
    actions: [
      HeraAction(
        id: 'tv-rename',
        icon: Icons.edit_rounded,
        label: 'Renombrar',
        detail: 'El nombre con que lo ves aquí',
        run: (context) async {
          final name = await heraAskText(context, title: 'Nombre del televisor', initial: tvLabel(tv));
          if (name != null) state.services.tvDirectory.update(tv.renamedTo(name));
        },
      ),
      HeraAction(
        id: 'tv-forget',
        icon: Icons.delete_rounded,
        label: 'Olvidar',
        detail: 'Volverá a pedir permiso si aparece',
        danger: true,
        run: (context) async => state.forgetTv(tv.id),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    final directory = state.services.tvDirectory;
    return ListenableBuilder(
      listenable: Listenable.merge([directory, state, state.settings]),
      builder: (context, _) {
        final devices = [
          for (final tv in directory.devices)
            if (_brand == 0 || (_brand == 1 ? tv.brand == 'lg' : tv.brand == 'androidtv')) tv,
        ];
        final found = directory.devices.where((tv) => directory.isFound(tv.id)).length;
        final favorite = state.favoriteTv;
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            TvRoom(on: found > 0),
            const SizedBox(height: 10),
            if (favorite != null) ...[_favorite(state, favorite), const SizedBox(height: 10)],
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
                      title: tvLabel(tv),
                      caption: tvOriginal(tv),
                      subtitle: '${tv.brand == 'androidtv' ? 'TCL' : 'LG'} · ${directory.isFound(tv.id) ? tv.host : 'sin respuesta'}',
                      onTap: () => state.openTv(tv.id),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          HeraRoundButton(
                            key: Key('tv-star-${tv.id}'),
                            icon: tv.id == state.settings.favoriteTv ? Icons.star_rounded : Icons.star_outline_rounded,
                            filled: tv.id == state.settings.favoriteTv,
                            size: 34,
                            tooltip: tv.id == state.settings.favoriteTv ? 'Quitar de preferida' : 'Hacer preferida',
                            onTap: () => unawaited(state.toggleFavoriteTv(tv.id)),
                          ),
                          const SizedBox(width: 6),
                          HeraRoundButton(key: Key('tv-edit-${tv.id}'), icon: Icons.edit_rounded, size: 34, tooltip: 'Renombrar u olvidar', onTap: () => unawaited(_menu(state, tv))),
                          const SizedBox(width: 6),
                          HeraRoundButton(key: Key('tv-open-${tv.id}'), icon: Icons.chevron_right_rounded, size: 34, color: Hc.sand, tooltip: 'Controlar', onTap: () => state.openTv(tv.id)),
                        ],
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
            Row(
              children: [
                HeraRoundButton(key: const Key('tv-list'), icon: Icons.arrow_back_rounded, color: Hc.sand, size: 38, tooltip: 'Otros televisores', onTap: () => state.openTv(null)),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    key: const Key('tv-name'),
                    onTap: () async {
                      final name = await heraAskText(context, title: 'Nombre del televisor', initial: tvLabel(tv));
                      if (name == null) return;
                      final saved = state.services.tvDirectory.byId(tv.id);
                      if (saved != null) state.services.tvDirectory.update(saved.renamedTo(name));
                      control.rename(name);
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(child: Text(tvLabel(tv), maxLines: 1, overflow: TextOverflow.ellipsis, style: hTitle(17))),
                            const SizedBox(width: 6),
                            Icon(Icons.edit_rounded, size: 14, color: Hc.muted),
                          ],
                        ),
                        if (tvOriginal(tv) != null) Text(tvOriginal(tv)!, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(10, color: Hc.muted)),
                        Text(control.online ? 'Conectada' : 'Sin conexión', key: const Key('tv-status'), style: hBody(12, color: control.online ? Hc.ok : Hc.muted)),
                      ],
                    ),
                  ),
                ),
                ListenableBuilder(
                  listenable: state.settings,
                  builder: (context, _) => HeraRoundButton(
                    key: const Key('tv-star-remote'),
                    icon: tv.id == state.settings.favoriteTv ? Icons.star_rounded : Icons.star_outline_rounded,
                    filled: tv.id == state.settings.favoriteTv,
                    size: 38,
                    tooltip: tv.id == state.settings.favoriteTv ? 'Quitar de preferida' : 'Hacer preferida',
                    onTap: () => unawaited(state.toggleFavoriteTv(tv.id)),
                  ),
                ),
                const SizedBox(width: 8),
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
            TvDpad(control, keyHeight: 66),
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
