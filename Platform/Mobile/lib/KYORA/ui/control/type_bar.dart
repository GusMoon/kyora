/// La barra de abajo de la consola: «Escribir en la PC». Al tocarla (o cuando una acción pide escribir, o la PC deja el cursor en una caja
/// de texto tras algo que se pidió desde el móvil) se abre el teclado de Kyora; lo que se teclea se ve **en la PC al instante** (la PC
/// recibe la diferencia: lo que se borra y lo que se añade). Enter manda Enter.
library;

import 'package:flutter/material.dart';

import '../../state/control_controller.dart';
import '../../theme.dart';
import '../holo/holo.dart';

class ControlTypeBar extends StatefulWidget {
  const ControlTypeBar({super.key, required this.control});

  final ControlController control;

  /// Cuánto tiempo después de pulsar algo en el móvil se abre el teclado si la PC deja el cursor en una caja de texto.
  static const keyboardWindow = Duration(seconds: 3);

  @override
  State<ControlTypeBar> createState() => ControlTypeBarState();
}

class ControlTypeBarState extends State<ControlTypeBar> {
  final _focus = FocusNode();
  final _text = TextEditingController();
  String _last = '';
  DateTime? _asked;
  bool _wasEditable = false;
  bool _openedByPc = false; // el teclado se abrió porque la PC dejó el cursor en una caja de texto (y se cierra cuando la deja)

  ControlController get _c => widget.control;

  @override
  void initState() {
    super.initState();
    _wasEditable = _c.context.editable;
    _c.addListener(_onControl);
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _c.removeListener(_onControl);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  /// Algo se acaba de pedir desde el móvil: si la PC responde con una caja de texto, se abre el teclado.
  void expectKeyboard() => _asked = DateTime.now();

  /// Abre el teclado ya (un botón que pide escribir, o tocar la barra).
  void focus() {
    _openedByPc = false;
    _focus.requestFocus();
  }

  void _onControl() {
    final editable = _c.context.editable;
    final recent = _asked != null && DateTime.now().difference(_asked!) < ControlTypeBar.keyboardWindow;
    if (editable && !_wasEditable && recent && !_focus.hasFocus) {
      _asked = null;
      _openedByPc = true;
      _focus.requestFocus();
    } else if (!editable && _wasEditable && _focus.hasFocus && _openedByPc) {
      _focus.unfocus(); // la PC dejó la caja de texto (Enter, otra página): el teclado ya no hace falta
    }
    _wasEditable = editable;
  }

  void _onFocus() {
    if (_focus.hasFocus) {
      // cada vez que se abre el teclado se empieza de cero
      _text.clear();
      _last = '';
    }
  }

  void _changed(String value) {
    _c.mirror(_last, value);
    _last = value;
  }

  void _submitted(String _) {
    _c.key('enter');
    _text.clear();
    _last = '';
    _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final editable = _c.context.editable;
    return SizedBox(
      height: 38,
      child: TextField(
        key: const Key('control-type-field'),
        focusNode: _focus,
        controller: _text,
        onChanged: _changed,
        onSubmitted: _submitted,
        textInputAction: TextInputAction.send,
        autocorrect: false,
        enableSuggestions: false,
        style: Holo.text(size: 13, color: c.ink),
        cursorColor: c.accent,
        decoration: InputDecoration(
          isDense: true,
          prefixIcon: Icon(Icons.keyboard_alt_outlined, size: 18, color: editable ? c.accent : c.dim),
          prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 20),
          hintText: editable ? 'Escribe: se ve en la PC al instante' : 'Escribir en la PC',
          hintStyle: Holo.text(size: 12, color: c.dim),
          contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c.accent.withValues(alpha: editable ? 0.9 : 0.45))),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c.accent)),
        ),
      ),
    );
  }
}
