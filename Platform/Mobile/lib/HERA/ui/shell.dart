/// El contenedor de HERA: la barra de arriba (foto, nombre, red y ajustes), las pestañas y los botones de abajo (Inicio y Buscar).
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/hera_state.dart';
import '../theme/widgets.dart';
import 'chat.dart';
import 'config.dart';
import 'files.dart';
import 'home.dart';
import 'images.dart';
import 'music.dart';
import 'search.dart';
import 'tv/tv_tab.dart';

// ---------- moverse ----------

/// Cierra lo abierto encima y enseña esa pestaña.
void heraGoTab(BuildContext context, HeraTab tab) {
  final state = HeraScope.of(context);
  Navigator.of(context).popUntil((route) => route.isFirst);
  state.go(tab);
}

/// Abre una pantalla encima de las pestañas.
Future<T?> heraPush<T>(BuildContext context, Widget screen, {String? name}) =>
    Navigator.of(context).push<T>(MaterialPageRoute<T>(builder: (_) => screen, settings: RouteSettings(name: name)));

void heraOpenSearch(BuildContext context) {
  Navigator.of(context).popUntil((route) => route.isFirst);
  heraPush<void>(context, const SearchScreen(), name: 'search');
}

// ---------- el armazón de una pantalla ----------

/// Fondo crema, la cabecera, el contenido y los botones de abajo.
class HeraScaffold extends StatelessWidget {
  const HeraScaffold({super.key, required this.header, required this.body, this.searching = false, this.home = false, this.bottom = true});

  final Widget header;
  final Widget body;

  /// ¿Es la búsqueda? (el botón de abajo se marca).
  final bool searching;

  /// ¿Es una de las pestañas? (el botón de Inicio se marca).
  final bool home;
  final bool bottom;

  @override
  Widget build(BuildContext context) {
    // con el teclado abierto los botones de abajo estorban
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: heraOverlay,
      child: Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Hc.bgTop, Hc.bgBottom])),
          child: SafeArea(
            child: Column(
              children: [
                header,
                Expanded(child: body),
                if (bottom && !keyboard) HeraBottomBar(searching: searching, home: home),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class HeraBottomBar extends StatelessWidget {
  const HeraBottomBar({super.key, this.searching = false, this.home = false});

  final bool searching;
  final bool home;

  @override
  Widget build(BuildContext context) {
    Widget button({required Key key, required IconData icon, required String label, required bool active, required VoidCallback onTap}) {
      if (!active) return HeraRoundButton(key: key, icon: icon, onTap: onTap, size: 46, tooltip: label, iconColor: Hc.wine);
      return HeraButton(key: key, label: label, icon: icon, onTap: onTap);
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          button(key: const Key('hera-home'), icon: Icons.home_rounded, label: 'Inicio', active: home, onTap: () => heraGoTab(context, HeraTab.all)),
          const SizedBox(width: 12),
          button(
            key: const Key('hera-search'),
            icon: Icons.search_rounded,
            label: 'Buscar',
            active: searching,
            onTap: () {
              if (!searching) heraOpenSearch(context);
            },
          ),
        ],
      ),
    );
  }
}

/// La cabecera de las pantallas que se abren encima: atrás, título y algo a la derecha.
class HeraBackHeader extends StatelessWidget {
  const HeraBackHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Hc.line))),
    child: Row(
      children: [
        HeraRoundButton(key: const Key('hera-back'), icon: Icons.arrow_back_rounded, color: Hc.sand, tooltip: 'Atrás', onTap: () => Navigator.of(context).maybePop()),
        const SizedBox(width: 12),
        Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: hTitle(19))),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    ),
  );
}

/// La etiqueta pequeña de la derecha en la cabecera («Servidor», «1 pista»).
class HeraTag extends StatelessWidget {
  const HeraTag(this.label, {super.key, this.icon, this.wine = false});

  final String label;
  final IconData? icon;
  final bool wine;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: ShapeDecoration(color: wine ? Hc.wine : Hc.pink, shape: const StadiumBorder()),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 13, color: wine ? Hc.onWine : Hc.wine), const SizedBox(width: 4)],
        Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(11, weight: 700, color: wine ? Hc.onWine : Hc.wine))),
      ],
    ),
  );
}

/// El botón de la red: dice si HERA puede hablar con el servidor y enciende o apaga el modo sin conexión.
class NetworkButton extends StatelessWidget {
  const NetworkButton({super.key});

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    return ListenableBuilder(
      listenable: state.network,
      builder: (context, _) {
        final online = state.network.online;
        return HeraRoundButton(
          key: const Key('hera-network'),
          icon: online ? Icons.wifi_rounded : Icons.wifi_off_rounded,
          color: Hc.pink,
          iconColor: Hc.wine,
          size: 38,
          tooltip: online ? 'Conectada' : 'Sin conexión',
          onTap: () async {
            final offline = !state.settings.offline;
            await state.settings.setOffline(offline);
            if (!context.mounted) return;
            heraToast(context, offline ? 'Modo sin conexión: solo lo del teléfono.' : (state.network.connected ? 'Conectada otra vez.' : 'Sin red todavía.'));
          },
        );
      },
    );
  }
}

/// Foto, nombre, red y ajustes.
class HeraTopBar extends StatelessWidget {
  const HeraTopBar({super.key, this.title, this.network = true});

  /// Sin título se enseña el nombre de la persona.
  final String? title;
  final bool network;

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    return ListenableBuilder(
      listenable: state.settings,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
        child: Row(
          children: [
            HeraAvatar(name: state.settings.displayName, imagePath: state.settings.avatarPath),
            const SizedBox(width: 10),
            Expanded(
              child: Text(title ?? _capitalized(state.settings.displayName), maxLines: 1, overflow: TextOverflow.ellipsis, style: hTitle(title == null ? 16 : 19)),
            ),
            if (network) const NetworkButton(),
            IconButton(
              key: const Key('hera-settings'),
              tooltip: 'Configuración',
              onPressed: () => heraPush<void>(context, const ConfigScreen(), name: 'config'),
              icon: const Icon(Icons.settings_rounded, size: 20, color: Hc.ink),
            ),
          ],
        ),
      ),
    );
  }

  static String _capitalized(String text) => text.isEmpty ? 'HERA' : '${text[0].toUpperCase()}${text.substring(1)}';
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.current});

  final HeraTab current;

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    return Container(
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Hc.line))),
      width: double.infinity,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            for (final tab in HeraTab.values)
              InkWell(
                key: Key('hera-tab-${tab.name}'),
                onTap: () => state.go(tab),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tab == current ? Hc.wine : Colors.transparent, width: 2.5))),
                  child: Text(tab.label, style: hBody(13, weight: tab == current ? 800 : 500, color: tab == current ? Hc.wine : Hc.muted)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Las pestañas.
class HeraShell extends StatelessWidget {
  const HeraShell({super.key});

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final tab = state.tab;
        return PopScope(
          // «atrás» en otra pestaña vuelve al inicio antes de salir
          canPop: tab == HeraTab.all,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (tab == HeraTab.tv && state.tv != null) {
              state.openTv(null);
            } else {
              state.go(HeraTab.all);
            }
          },
          child: HeraScaffold(
            home: true,
            header: Column(mainAxisSize: MainAxisSize.min, children: [const HeraTopBar(), _Tabs(current: tab)]),
            body: switch (tab) {
              HeraTab.all => const HomeTab(),
              HeraTab.chat => const ChatTab(),
              HeraTab.music => const MusicTab(),
              HeraTab.images => const ImagesTab(),
              HeraTab.files => const FilesTab(),
              HeraTab.tv => const TvTab(),
            },
          ),
        );
      },
    );
  }
}
