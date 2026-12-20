import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/gesture_settings.dart';
import '../../data/contacts_source.dart';
import '../../state/contacts_controller.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';

/// **Chat → Contactos**: la agenda del teléfono. A la izquierda, las pestañas, la búsqueda y el resumen; a la derecha, la lista: primero
/// quien tiene Kyora («CON APP», con su punto de en línea) y después los demás, de la A a la Z. Tocar a alguien abre su chat de WhatsApp;
/// mantenerlo deja elegir otro número, llamar o decir si es (o no) usuario de Kyora.
class ContactsPane extends StatefulWidget {
  const ContactsPane({super.key, required this.controller, required this.sideWidth, this.tabs});

  final ContactsController controller;
  final double sideWidth;

  /// Las pestañas «Trabajo · Contactos», arriba a la izquierda (las pone el Chat).
  final Widget? tabs;

  @override
  State<ContactsPane> createState() => _ContactsPaneState();
}

class _ContactsPaneState extends State<ContactsPane> {
  late final TextEditingController _search = TextEditingController(text: widget.controller.query);

  ContactsController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    unawaited(_c.start());
    _c.watch();
  }

  @override
  void dispose() {
    _c.unwatch();
    _search.dispose();
    super.dispose();
  }

  Future<void> _open(ContactEntry e, [String? phone]) async {
    unawaited(HapticFeedback.selectionClick());
    final ok = await _c.whatsapp(e.contact, phone);
    if (!ok && mounted) holoToast(context, 'No se pudo abrir WhatsApp.');
  }

  Future<void> _call(ContactEntry e, [String? phone]) async {
    final number = phone ?? e.contact.phones.firstOrNull;
    if (number == null) return;
    final ok = await _c.call(number);
    if (!ok && mounted) holoToast(context, 'No se pudo abrir el marcador.');
  }

  Future<void> _menu(ContactEntry e) async {
    unawaited(HapticFeedback.mediumImpact());
    final phones = e.contact.phones;
    final linked = widget.controller.users.isNotEmpty;
    final choice = await showHoloMenu<String>(
      context,
      title: e.contact.name,
      subtitle: e.withApp ? 'Kyora: ${e.user!.username}${e.auto ? ' (por el nombre)' : ''}' : null,
      items: [
        for (final (i, p) in phones.indexed) HoloMenuItem(value: 'wa:$i', label: 'WhatsApp · $p', glyph: HoloGlyph.chat),
        for (final (i, p) in phones.indexed) HoloMenuItem(value: 'call:$i', label: 'Llamar · $p', glyph: HoloGlyph.phone),
        if (linked) const HoloMenuItem(value: 'link', label: 'Es usuario de Kyora…', glyph: HoloGlyph.user),
        if (e.withApp) const HoloMenuItem(value: 'not', label: 'No es usuario de Kyora', glyph: HoloGlyph.close),
        if (!e.auto && !e.withApp && linked) const HoloMenuItem(value: 'forget', label: 'Volver a sugerir por el nombre', glyph: HoloGlyph.refresh),
      ],
    );
    if (!mounted || choice == null) return;
    if (choice.startsWith('wa:')) return _open(e, phones[int.parse(choice.substring(3))]);
    if (choice.startsWith('call:')) return _call(e, phones[int.parse(choice.substring(5))]);
    if (choice == 'not') return _c.markNotUser(e.contact);
    if (choice == 'forget') return _c.forget(e.contact);
    if (choice == 'link') {
      final users = _c.users;
      final id = await showHoloMenu<String>(
        context,
        title: '¿Qué cuenta de Kyora es ${e.contact.name}?',
        items: [for (final u in users) HoloMenuItem(value: u.id, label: u.username, glyph: HoloGlyph.user, selected: u.id == e.user?.id)],
      );
      if (id == null) return;
      final user = users.where((u) => u.id == id).firstOrNull;
      if (user != null) await _c.link(e.contact, user);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) => Row(
        key: const Key('contacts-pane'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: widget.sideWidth, child: _side(context)),
          const SizedBox(width: 12),
          Expanded(child: _list(context)),
        ],
      ),
    );
  }

  Widget _side(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?widget.tabs,
        if (widget.tabs != null) const SizedBox(height: 8),
        SizedBox(
          height: 38,
          child: TextField(
            key: const Key('contacts-search'),
            controller: _search,
            onChanged: _c.search,
            style: Holo.mono(size: 13, color: c.ink),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Buscar nombre o número',
              prefixIcon: Padding(padding: const EdgeInsets.all(9), child: HoloIcon(HoloGlyph.search, size: 16, color: c.dim)),
              prefixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: HoloPanel(
            radius: 10,
            fill: 0.5,
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('AGENDA', style: Holo.label(size: 10, color: c.dim, glow: false)),
                const SizedBox(height: 4),
                Text('${_c.total} CONTACTOS', key: const Key('contacts-total'), style: Holo.label(size: 12, color: c.ink, glow: false)),
                if (_c.knowsUsers)
                  Text('${_c.withAppCount} CON APP', key: const Key('contacts-with-app'), style: Holo.label(size: 12, color: c.accent, glow: false)),
                const Spacer(),
                Row(
                  children: [
                    Expanded(child: Text('WHATSAPP +${_c.countryCode}', style: Holo.mono(size: 10.5, color: c.dim))),
                    HoloIconButton(
                      key: const Key('contacts-refresh'),
                      size: 30,
                      icon: HoloIcon(HoloGlyph.refresh, size: 16, color: c.accent),
                      onTap: _c.status == ContactsStatus.ready || _c.status == ContactsStatus.failed ? () => unawaited(_refresh()) : null,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _refresh() async {
    await Future.wait([_c.refresh(), _c.refreshUsers()]);
  }

  Widget _message(BuildContext context, {required Key key, required String text, String? action, VoidCallback? onAction}) {
    final c = context.colors;
    return Center(
      key: key,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, textAlign: TextAlign.center, style: Holo.mono(size: 12.5, color: c.dim)),
            if (action != null) ...[
              const SizedBox(height: 10),
              HoloTextButton(key: Key('${(key as ValueKey<String>).value}-action'), label: action, primary: true, onTap: onAction),
            ],
          ],
        ),
      ),
    );
  }

  Widget _list(BuildContext context) {
    final entries = _c.entries;
    final body = switch (_c.status) {
      ContactsStatus.idle || ContactsStatus.loading => _message(context, key: const Key('contacts-loading'), text: 'LEYENDO LA AGENDA…'),
      ContactsStatus.denied => _message(
        context,
        key: const Key('contacts-denied'),
        text: 'Para ver tu agenda, Kyora necesita el permiso de contactos. Solo se lee en el teléfono: no se sube a ningún lado.',
        action: 'Dar permiso',
        onAction: () => unawaited(_c.grant()),
      ),
      ContactsStatus.failed => _message(
        context,
        key: const Key('contacts-failed'),
        text: _c.error ?? 'No se pudieron leer los contactos.',
        action: 'Reintentar',
        onAction: () => unawaited(_c.refresh()),
      ),
      ContactsStatus.ready when entries.isEmpty => _message(
        context,
        key: const Key('contacts-empty'),
        text: _c.query.trim().isEmpty ? 'No hay contactos con teléfono.' : 'Nadie se llama así.',
      ),
      ContactsStatus.ready => ListView.builder(
        key: const Key('contacts-list'),
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
        itemExtent: 52,
        itemCount: entries.length,
        itemBuilder: (context, i) => _ContactRow(entry: entries[i], onTap: () => _open(entries[i]), onLongPress: GestureScope.of(context).isOn(Gesture.chatHold) ? () => _menu(entries[i]) : null, onCall: () => _call(entries[i])),
      ),
    };
    return HoloPanel(padding: EdgeInsets.zero, child: body);
  }
}

class _ContactRow extends StatelessWidget {
  const _ContactRow({required this.entry, required this.onTap, required this.onLongPress, required this.onCall});

  final ContactEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final Contact contact = entry.contact;
    final id = contact.id;
    final app = entry.withApp;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: HoloTap(
        key: Key('contact-row-$id'),
        onTap: onTap,
        onLongPress: onLongPress,
        builder: (context, pressed) => Container(
          padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
          decoration: BoxDecoration(
            color: c.accent.withValues(alpha: pressed ? 0.16 : (app ? 0.07 : 0.0)),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: c.accent.withValues(alpha: pressed || app ? 0.5 : 0.14)),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: (app ? c.accent : c.dim).withValues(alpha: 0.8))),
                child: Text(contact.initial, style: Holo.label(size: 13, color: app ? c.accent : c.ink, glow: false)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(contact.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: c.ink)),
                    Text(
                      contact.phones.isEmpty ? '—' : '${contact.phones.first}${contact.phones.length > 1 ? '  +${contact.phones.length - 1}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Holo.mono(size: 10.5, color: c.dim),
                    ),
                  ],
                ),
              ),
              if (app) ...[
                Container(
                  key: Key('contact-app-$id'),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(8)),
                  child: Text('CON APP', style: Holo.label(size: 9, color: c.accent, glow: false)),
                ),
                const SizedBox(width: 6),
                Container(
                  key: Key(entry.online ? 'contact-online-$id' : 'contact-offline-$id'),
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: entry.online ? c.accent : c.dim.withValues(alpha: 0.4),
                    boxShadow: entry.online ? [BoxShadow(color: c.accent.withValues(alpha: 0.6), blurRadius: 6)] : null,
                  ),
                ),
                const SizedBox(width: 4),
              ],
              HoloIconButton(key: Key('contact-call-$id'), size: 34, icon: HoloIcon(HoloGlyph.phone, size: 16, color: c.dim), onTap: onCall),
              HoloIconButton(key: Key('contact-wa-$id'), size: 34, icon: HoloIcon(HoloGlyph.chat, size: 17, color: c.accent), onTap: onTap),
            ],
          ),
        ),
      ),
    );
  }
}

/// **Contactos**: la agenda del teléfono como sección propia (antes era una pestaña del Chat).
class ContactsSection extends StatelessWidget {
  const ContactsSection({super.key, required this.controller});

  final ContactsController controller;

  @override
  Widget build(BuildContext context) {
    final sideWidth = (MediaQuery.sizeOf(context).width * 0.25).clamp(170.0, 230.0);
    return Padding(
      key: const Key('contacts-section'),
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
      child: ContactsPane(controller: controller, sideWidth: sideWidth),
    );
  }
}
