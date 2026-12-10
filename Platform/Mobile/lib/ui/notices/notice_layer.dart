import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/gesture_settings.dart';
import '../../data/installed_apps.dart';
import '../../state/dock_controller.dart';
import '../../state/notice_center.dart';
import '../../theme.dart';
import '../holo/app_icon_view.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';

/// Un aviso de la app (lo que antes salía abajo): con las tarjetas flotantes puestas ([NoticeHost]) sale arriba y queda en la campana; sin
/// ellas (algunas pruebas), abajo como siempre.
void showNotice(BuildContext context, String message, {NoticeKind kind = NoticeKind.info, String? actionLabel, VoidCallback? action}) =>
    noticeTo(ScaffoldMessenger.maybeOf(context), message, kind: kind, actionLabel: actionLabel, action: action);

/// Igual que [showNotice], con el `ScaffoldMessenger` ya buscado (para usarlo después de un `await`).
void noticeTo(ScaffoldMessengerState? messenger, String message, {NoticeKind kind = NoticeKind.info, String? actionLabel, VoidCallback? action}) {
  final center = NoticeCenter.main;
  if (center.hosted) {
    center.say(message, kind: kind, actionLabel: actionLabel, action: action);
    return;
  }
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        duration: Duration(seconds: action != null ? 5 : 3),
        action: action == null ? null : SnackBarAction(label: actionLabel ?? 'Abrir', onPressed: action),
      ),
    );
}

/// El icono de una app del teléfono por su paquete (de las apps que ya conoce la barra de abajo), o `null`.
InstalledApp? _appOf(DockController? apps, String? package) => package == null ? null : apps?.installed.where((a) => a.package == package).firstOrNull;

/// Pone encima de la app las **tarjetas flotantes** de los avisos: arriba en el centro, salen al llegar uno y se van solas a los pocos
/// segundos; se quitan antes deslizándolas a un lado o con su ✕. Tocar una abre lo suyo.
class NoticeHost extends StatefulWidget {
  const NoticeHost({super.key, required this.child, this.center, this.apps});

  final Widget child;

  /// Los avisos (en las pruebas, unos propios). Sin esto, los de la app.
  final NoticeCenter? center;

  /// Para los iconos de las apps.
  final DockController? apps;

  /// El ancho de la tarjeta.
  static const width = 380.0;

  @override
  State<NoticeHost> createState() => _NoticeHostState();
}

class _NoticeHostState extends State<NoticeHost> {
  NoticeCenter get _center => widget.center ?? NoticeCenter.main;

  @override
  void initState() {
    super.initState();
    _center.hosts++;
  }

  @override
  void dispose() {
    _center.hosts--;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned(
          top: top + Holo.topBarHeight + 4,
          left: 0,
          right: 0,
          child: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: NoticeHost.width,
              child: ListenableBuilder(
                listenable: _center,
                builder: (context, _) => Column(
                  key: const Key('notice-popups'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final n in _center.popups)
                      Padding(
                        key: ValueKey('popup-${n.id}'),
                        padding: const EdgeInsets.only(bottom: 6),
                        child: _PopupEntrance(
                          child: Dismissible(
                            key: ValueKey('dismiss-${n.id}'),
                            direction: GestureScope.of(context).isOn(Gesture.noticeSwipe) ? DismissDirection.horizontal : DismissDirection.none,
                            onDismissed: (_) => _center.hidePopup(n.id),
                            child: NoticeCard(
                              notice: n,
                              apps: widget.apps,
                              floating: true,
                              onTap: () => unawaited(_center.open(n)),
                              onClose: () => _center.hidePopup(n.id),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// La tarjeta baja desde arriba al aparecer.
class _PopupEntrance extends StatelessWidget {
  const _PopupEntrance({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: Holo.medium,
    curve: Curves.easeOutCubic,
    builder: (context, t, child) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, -14 * (1 - t)), child: child)),
    child: child,
  );
}

/// Un aviso: el icono de su app (o el de su tipo), la app y la hora, el título y el texto. Con [floating] es la tarjeta flotante (opaca,
/// con halo); si no, un renglón de la lista de la campana.
class NoticeCard extends StatelessWidget {
  const NoticeCard({super.key, required this.notice, this.apps, this.floating = false, this.onTap, this.onClose});

  final Notice notice;
  final DockController? apps;
  final bool floating;
  final VoidCallback? onTap;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final n = notice;
    final app = _appOf(apps, n.package);
    final tone = switch (n.kind) {
      NoticeKind.error => c.warn,
      NoticeKind.success => c.ok,
      _ => c.accent,
    };
    final icon = app != null
        ? AppIconView(package: app.package, label: app.label, bytes: app.icon, size: 30, boxed: false)
        : HoloIcon(
            switch (n.kind) {
              NoticeKind.phone => HoloGlyph.bell,
              NoticeKind.error => HoloGlyph.warn,
              NoticeKind.success => HoloGlyph.check,
              NoticeKind.info => HoloGlyph.bell,
            },
            size: 22,
            color: tone,
          );
    final source = n.fromPhone ? (app?.label ?? n.app ?? n.package ?? '') : 'Kyora';
    return HoloTap(
      key: Key('notice-${n.id}'),
      onTap: onTap,
      builder: (context, pressed) => Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
        decoration: BoxDecoration(
          // la flotante, opaca: encima de cualquier pantalla se tiene que leer
          color: floating ? Color.alphaBlend(tone.withValues(alpha: 0.12), Holo.deep) : tone.withValues(alpha: pressed ? 0.14 : 0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tone.withValues(alpha: floating ? 0.8 : 0.3)),
          boxShadow: floating ? [BoxShadow(color: tone.withValues(alpha: 0.3), blurRadius: 18, spreadRadius: -4)] : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox.square(dimension: 32, child: Center(child: icon)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(source.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 9, color: tone, glow: false)),
                      ),
                      Text(_ago(n.time), style: Holo.mono(size: 10, color: c.dim)),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(n.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Holo.text(size: 14.5, color: c.ink, weight: FontWeight.w600)),
                  if (n.text != null) ...[
                    const SizedBox(height: 2),
                    Text(n.text!, maxLines: floating ? 2 : 3, overflow: TextOverflow.ellipsis, style: Holo.text(size: 13, color: c.dim)),
                  ],
                  if (n.action != null && n.actionLabel != null) ...[
                    const SizedBox(height: 8),
                    HoloTextButton(label: n.actionLabel!, primary: true, onTap: onTap),
                  ],
                ],
              ),
            ),
            if (onClose != null)
              HoloIconButton(key: Key('notice-close-${n.id}'), size: 32, icon: HoloIcon(HoloGlyph.close, size: 14, color: c.dim), onTap: onClose),
          ],
        ),
      ),
    );
  }

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inSeconds < 60) return 'ahora';
    if (d.inMinutes < 60) return 'hace ${d.inMinutes} min';
    if (d.inHours < 24) return 'hace ${d.inHours} h';
    return '${t.day}/${t.month}';
  }
}

/// La campana de la barra de arriba: los iconos de las apps con notificaciones (hasta 4) y la campana con cuántos avisos hay. Tocarla abre
/// la lista.
class NoticeBell extends StatelessWidget {
  const NoticeBell({super.key, required this.onTap, this.center, this.apps});

  final VoidCallback onTap;
  final NoticeCenter? center;
  final DockController? apps;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final notices = center ?? NoticeCenter.main;
    return ListenableBuilder(
      listenable: notices,
      builder: (context, _) {
        final count = notices.count;
        final packages = <String>[];
        for (final n in notices.phone) {
          final p = n.package;
          if (p != null && !packages.contains(p)) packages.add(p);
          if (packages.length == 4) break;
        }
        return GestureDetector(
          key: const Key('notice-bell'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            unawaited(HapticFeedback.selectionClick());
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final p in packages)
                  if (_appOf(apps, p) case final app?)
                    Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: AppIconView(package: app.package, label: app.label, bytes: app.icon, size: 18, boxed: false),
                    ),
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    HoloIcon(HoloGlyph.bell, size: 19, color: count > 0 ? c.ink : c.dim.withValues(alpha: 0.6), glow: count > 0),
                    if (count > 0)
                      Positioned(
                        right: -7,
                        top: -5,
                        child: Container(
                          key: const Key('notice-count'),
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(8)),
                          child: Text(count > 99 ? '99+' : '$count', style: Holo.mono(size: 9, color: Holo.deep, weight: FontWeight.w700, spacing: 0)),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// La lista de la campana (se abre a la derecha, como el panel de estado): todos los avisos, del más nuevo al más viejo. Tocar uno lo abre;
/// su ✕ lo quita; «Borrar todo» los quita todos. Sin el acceso a las notificaciones del teléfono, un botón para darlo.
class NoticePanel extends StatelessWidget {
  const NoticePanel({super.key, this.center, this.apps, this.onClose});

  final NoticeCenter? center;
  final DockController? apps;
  final VoidCallback? onClose;

  static const width = 400.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final notices = center ?? NoticeCenter.main;
    return ListenableBuilder(
      listenable: notices,
      builder: (context, _) {
        final all = notices.all;
        return Container(
          key: const Key('notice-panel'),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: Color.alphaBlend(c.accent.withValues(alpha: 0.06), Holo.deep),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.accent.withValues(alpha: 0.6)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text('AVISOS', style: Holo.label(size: 14, color: c.ink)),
                  const SizedBox(width: 10),
                  Text('${all.length}', style: Holo.mono(size: 12, color: c.dim)),
                  const Spacer(),
                  if (all.isNotEmpty) HoloTextButton(key: const Key('notice-clear'), label: 'Borrar todo', glyph: HoloGlyph.trash, onTap: () => unawaited(notices.clearAll())),
                  if (onClose != null) ...[
                    const SizedBox(width: 6),
                    HoloIconButton(size: 34, icon: HoloIcon(HoloGlyph.close, size: 15, color: c.dim), onTap: onClose),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              const HoloLine(),
              const SizedBox(height: 8),
              if (notices.phoneAccess == false)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Para ver aquí las notificaciones del teléfono, activa «Kyora» en Acceso a notificaciones.',
                          style: Holo.text(size: 12.5, color: c.dim),
                        ),
                      ),
                      const SizedBox(width: 8),
                      HoloTextButton(key: const Key('notice-access'), label: 'Activar', primary: true, onTap: () => unawaited(notices.openSettings())),
                    ],
                  ),
                ),
              Expanded(
                child: all.isEmpty
                    ? Center(child: Text('Sin avisos', style: Holo.label(size: 11, color: c.dim, glow: false)))
                    : ListView.separated(
                        padding: EdgeInsets.zero,
                        itemCount: all.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (context, i) => NoticeCard(
                          notice: all[i],
                          apps: apps,
                          onTap: () => unawaited(notices.open(all[i])),
                          onClose: () => unawaited(notices.dismiss(all[i].id)),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
