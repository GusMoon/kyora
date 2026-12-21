/// El contenedor de HERA: la barra de arriba (foto, saludo, red y ajustes), las secciones (se pasa de una a otra deslizando) y el panel
/// de abajo con todas ellas.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/heraState.dart';
import '../theme/widgets.dart';
import 'chat.dart';
import 'config.dart';
import 'files.dart';
import 'home.dart';
import 'images.dart';
import 'music.dart';
import 'search.dart';
import 'tv/tvTab.dart';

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

/// El fondo, la cabecera, el contenido y lo de abajo.
class HeraScaffold extends StatelessWidget {
  const HeraScaffold({super.key, required this.header, required this.body, this.searching = false, this.bottom = true, this.bar});

  final Widget header;
  final Widget body;

  /// ¿Es la búsqueda? (el botón de abajo se marca).
  final bool searching;
  final bool bottom;

  /// Lo de abajo, si no son los botones de Inicio y Buscar (el panel de las secciones).
  final Widget? bar;

  @override
  Widget build(BuildContext context) {
    // con el teclado abierto los botones de abajo estorban
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: heraOverlay,
      child: Scaffold(
        body: DecoratedBox(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Hc.bgTop, Hc.bgBottom])),
          child: SafeArea(
            child: Column(
              children: [
                header,
                Expanded(child: body),
                if (bottom && !keyboard) bar ?? HeraBottomBar(searching: searching),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Los botones de las pantallas que se abren encima: Inicio y Buscar.
class HeraBottomBar extends StatelessWidget {
  const HeraBottomBar({super.key, this.searching = false});

  final bool searching;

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
          button(key: const Key('hera-home'), icon: Icons.home_rounded, label: 'Inicio', active: false, onTap: () => heraGoTab(context, HeraTab.all)),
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
  const HeraBackHeader(this.title, {super.key, this.caption, this.trailing});

  final String title;
  final String? caption;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Hc.line))),
    child: Row(
      children: [
        HeraRoundButton(key: const Key('hera-back'), icon: Icons.arrow_back_rounded, color: Hc.sand, tooltip: 'Atrás', onTap: () => Navigator.of(context).maybePop()),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: hTitle(19)),
              if (caption != null) Text(caption!, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(11, color: Hc.muted)),
            ],
          ),
        ),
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

/// Foto, saludo o título, red y ajustes.
class HeraTopBar extends StatelessWidget {
  const HeraTopBar({super.key, this.title, this.network = true});

  /// Sin título se saluda a la persona.
  final String? title;
  final bool network;

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([state.settings, state.network]),
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
        child: Row(
          children: [
            HeraAvatar(name: state.settings.displayName, imagePath: state.settings.avatarPath),
            const SizedBox(width: 10),
            Expanded(
              child: title != null
                  ? Text(title!, maxLines: 1, overflow: TextOverflow.ellipsis, style: hTitle(19))
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Hola, ${_capitalized(state.settings.displayName)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: hTitle(17)),
                        Text(
                          state.network.online ? 'Tu espacio local · Todo listo' : 'Sin conexión · solo lo del teléfono',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: hBody(12, color: Hc.muted),
                        ),
                      ],
                    ),
            ),
            if (network) const NetworkButton(),
            IconButton(
              key: const Key('hera-settings'),
              tooltip: 'Configuración',
              onPressed: () => heraPush<void>(context, const ConfigScreen(), name: 'config'),
              icon: Icon(Icons.settings_rounded, size: 20, color: Hc.ink),
            ),
          ],
        ),
      ),
    );
  }

  static String _capitalized(String text) => text.isEmpty ? 'HERA' : '${text[0].toUpperCase()}${text.substring(1)}';
}

/// El panel de abajo: todas las secciones y la búsqueda. La puesta enseña su nombre.
class HeraTabBar extends StatelessWidget {
  const HeraTabBar({super.key, required this.current});

  final HeraTab current;

  static const _icons = {
    HeraTab.all: Icons.grid_view_rounded,
    HeraTab.chat: Icons.chat_bubble_rounded,
    HeraTab.music: Icons.music_note_rounded,
    HeraTab.images: Icons.image_rounded,
    HeraTab.files: Icons.folder_rounded,
    HeraTab.tv: Icons.tv_rounded,
  };

  static String _label(HeraTab tab) => tab == HeraTab.music ? 'Música' : tab.label;

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    Widget item({required Key key, required IconData icon, required String label, required bool active, required VoidCallback onTap, int badge = 0}) {
      final content = Stack(
        clipBehavior: Clip.none,
        children: [
          Icon(icon, size: 21, color: active ? Hc.onWine : Hc.muted),
          if (badge > 0)
            Positioned(
              right: -4,
              top: -3,
              child: Container(width: 9, height: 9, decoration: BoxDecoration(color: Hc.wine, shape: BoxShape.circle, border: Border.all(color: Hc.surface, width: 1.5))),
            ),
        ],
      );
      final button = Semantics(
        button: true,
        selected: active,
        label: label,
        child: InkWell(
          key: key,
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Ink(
            height: 42,
            padding: EdgeInsets.symmetric(horizontal: active ? 11 : 7),
            decoration: ShapeDecoration(color: active ? Hc.wine : null, shape: const StadiumBorder()),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                content,
                if (active) ...[
                  const SizedBox(width: 6),
                  Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(13, weight: 800, color: Hc.onWine))),
                ],
              ],
            ),
          ),
        ),
      );
      return active ? Flexible(child: button) : button;
    }

    return ListenableBuilder(
      listenable: state.chat,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: Material(
          color: Hc.surface,
          elevation: 3,
          shadowColor: const Color(0x55000000),
          shape: StadiumBorder(side: BorderSide(color: Hc.line)),
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final tab in HeraTab.values)
                  item(
                    key: Key('hera-tab-${tab.name}'),
                    icon: _icons[tab]!,
                    label: _label(tab),
                    active: tab == current,
                    badge: tab == HeraTab.chat && tab != current ? state.chat.unread : 0,
                    onTap: () => state.go(tab),
                  ),
                item(key: const Key('hera-search'), icon: Icons.search_rounded, label: 'Buscar', active: false, onTap: () => heraOpenSearch(context)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Las secciones, una al lado de la otra.
class HeraShell extends StatefulWidget {
  const HeraShell({super.key});

  @override
  State<HeraShell> createState() => _HeraShellState();
}

class _HeraShellState extends State<HeraShell> {
  HeraState? _state;
  PageController? _pages;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = HeraScope.of(context);
    if (identical(_state, state)) return;
    _state?.removeListener(_follow);
    _state = state..addListener(_follow);
    _pages ??= PageController(initialPage: state.tab.index);
  }

  /// La sección la decide [HeraState.go]; las páginas la siguen.
  void _follow() {
    final pages = _pages!;
    if (!pages.hasClients) return;
    final target = _state!.tab.index;
    if (pages.page!.round() != target) pages.jumpToPage(target);
  }

  void _swiped(int index) {
    // el teclado de la sección que se deja no pinta nada en la siguiente
    FocusManager.instance.primaryFocus?.unfocus();
    _state!.go(HeraTab.values[index]);
  }

  @override
  void dispose() {
    _state?.removeListener(_follow);
    _pages?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = _state!;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final tab = state.tab;
        return PopScope(
          // «atrás» en otra sección vuelve al inicio antes de salir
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
            header: HeraTopBar(title: tab == HeraTab.all ? null : tab.label),
            bar: HeraTabBar(current: tab),
            body: PageView(
              key: const Key('hera-pages'),
              controller: _pages,
              onPageChanged: _swiped,
              children: const [HomeTab(), ChatTab(), MusicTab(), ImagesTab(), FilesTab(), TvTab()],
            ),
          ),
        );
      },
    );
  }
}
