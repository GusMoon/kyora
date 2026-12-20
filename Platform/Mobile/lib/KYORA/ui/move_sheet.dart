import 'dart:async';

import 'package:flutter/material.dart';

import 'widgets/focus_space.dart';
import 'widgets/form_page.dart';

/// Adónde se van a mover las canciones: una carpeta (`uri` `null` = la raíz elegida) y su nombre, para avisar.
class MoveTarget {
  const MoveTarget({required this.uri, required this.name});

  final String? uri;
  final String name;
}

/// Pregunta un nombre (con `initial` ya escrito, para cambiarlo). `null` si se cancela.
Future<String?> askName(BuildContext context, {required String title, required String hint, required String confirm, String initial = ''}) =>
    showFormPage<String>(context, title: title, builder: (context) => _NameDialog(hint: hint, confirm: confirm, initial: initial));

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.hint, required this.confirm, required this.initial});

  final String hint;
  final String confirm;
  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.initial)..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FocusDialog(
      content: TextField(
        key: const Key('folder-name-field'),
        controller: _name,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: widget.hint),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(key: const Key('folder-create'), style: FilledButton.styleFrom(minimumSize: const Size(0, 40)), onPressed: () => Navigator.of(context).pop(_name.text), child: Text(widget.confirm)),
      ],
    );
  }
}
