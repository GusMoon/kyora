import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../data/speech_input.dart';

/// Las mayúsculas del teclado: apagadas, **una** (la siguiente letra) o **fijas** (dos toques seguidos en ⇧).
enum KeyboardShift { off, once, lock }

/// Lo que enseña el teclado: las letras o los números y signos.
enum KeyboardPage { letters, symbols }

/// El **teclado de Kyora**: sustituye al del sistema en **todos** los campos de la app (Flutter deja poner un teclado propio con
/// [TextInput.setInputControl]). Aquí está solo la lógica: a qué campo escribe, qué texto tiene, las mayúsculas y la página; lo que se ve
/// (las dos mitades a los lados y el texto en el centro) es `SplitKeyboardHost`.
///
/// Además mira el botón «atrás» de Android: con el teclado abierto, «atrás» solo lo cierra. Para eso tiene que apuntarse **antes** que la app
/// (en `main`, con [install]): Flutter pregunta a quien se apuntó primero.
class KyoraKeyboard extends ChangeNotifier with TextInputControl, WidgetsBindingObserver {
  KyoraKeyboard();

  /// El de la app (el que pone [install]).
  static final KyoraKeyboard instance = KyoraKeyboard();

  static bool _installed = false;

  /// ¿Está puesto en vez del teclado del sistema? (en las pruebas, no: usan el del sistema simulado).
  static bool get installed => _installed;

  /// Lo pone en vez del teclado del sistema. Se llama una vez, en `main`, antes de `runApp`.
  static void install() {
    if (_installed) return;
    _installed = true;
    TextInput.setInputControl(instance);
    WidgetsBinding.instance.addObserver(instance);
  }

  /// El reconocimiento de voz para el botón de dictar del teclado (sin él no hay botón).
  SpeechInput? speech;

  TextInputClient? _client;
  TextInputConfiguration _config = const TextInputConfiguration();
  TextEditingValue _value = TextEditingValue.empty;
  bool _shown = false;
  KeyboardShift _shift = KeyboardShift.off;
  KeyboardPage _page = KeyboardPage.letters;

  /// ¿Se ve? (hay un campo y pidió el teclado).
  bool get visible => _shown && _client != null;

  /// El texto del campo, con la selección.
  TextEditingValue get value => _value;

  /// Cómo es el campo (contraseña, varias líneas, números…).
  TextInputConfiguration get configuration => _config;

  KeyboardShift get shift => _shift;
  KeyboardPage get page => _page;

  /// ¿Es un campo de contraseña? (el texto del centro va en puntos).
  bool get obscure => _config.obscureText;

  /// ¿«Intro» hace un salto de línea? (si no, envía o acepta).
  bool get newline => _config.inputAction == TextInputAction.newline;

  /// ¿Se puede dictar en este campo? (hay reconocimiento de voz y no es una contraseña).
  bool get canDictate => speech != null && !obscure;

  /// ¿Está escuchando el dictado?
  bool get listening => _listening;

  /// Algo que decir en el centro del teclado (sin permiso del micrófono, nada entendido…); se borra solo a los pocos segundos.
  String? get notice => _notice;

  // ---- lo que Flutter le dice (TextInputControl) ----

  @override
  void attach(TextInputClient client, TextInputConfiguration configuration) {
    _client = client;
    _config = configuration;
    _page = _numeric(configuration.inputType) ? KeyboardPage.symbols : KeyboardPage.letters;
    _shift = KeyboardShift.off;
    _changed();
  }

  @override
  void detach(TextInputClient client) {
    if (!identical(_client, client)) return;
    stopDictation();
    _client = null;
    _shown = false;
    _changed();
  }

  @override
  void updateConfig(TextInputConfiguration configuration) {
    _config = configuration;
    _changed();
  }

  @override
  void setEditingState(TextEditingValue value) {
    _value = value;
    _autoShift();
    _changed();
  }

  @override
  void show() {
    if (_shown) return;
    _shown = true;
    _autoShift();
    _changed();
  }

  @override
  void hide() {
    if (!_shown) return;
    stopDictation();
    _shown = false;
    _changed();
  }

  @override
  Future<bool> didPopRoute() async {
    if (!visible) return false;
    close();
    return true;
  }

  bool _notifying = false;

  /// Avisa a quien lo dibuja. Flutter puede llamar a `attach`/`show` mientras construye la pantalla: entonces avisa en el siguiente
  /// fotograma.
  void _changed() {
    final phase = SchedulerBindingPhase.of();
    if (phase) {
      if (_notifying) return;
      _notifying = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _notifying = false;
        notifyListeners();
      });
      return;
    }
    notifyListeners();
  }

  // ---- lo que hace el teclado ----

  /// La selección utilizable: si el campo no tiene una válida, el final del texto.
  TextSelection get _selection {
    final s = _value.selection;
    if (s.isValid && s.start <= _value.text.length && s.end <= _value.text.length) return s;
    return TextSelection.collapsed(offset: _value.text.length);
  }

  /// Escribe `text` donde está el cursor (sustituye lo seleccionado). Las letras salen en mayúscula si toca.
  void insert(String text) {
    if (_client == null) return;
    var out = text;
    if (_shift != KeyboardShift.off && _page == KeyboardPage.letters) out = text.toUpperCase();
    final s = _selection;
    final full = _value.text.replaceRange(s.start, s.end, out);
    _apply(TextEditingValue(text: full, selection: TextSelection.collapsed(offset: s.start + out.length)));
    if (_shift == KeyboardShift.once) _shift = KeyboardShift.off;
    _autoShift();
    _changed();
  }

  /// El espacio. Dos espacios seguidos tras una palabra ponen «. » (como los teclados del teléfono).
  void space() {
    if (_client == null) return;
    final s = _selection;
    final before = _value.text.substring(0, s.start);
    if (s.isCollapsed && !obscure && before.length >= 2 && before.endsWith(' ') && RegExp(r'[\p{L}\p{N}]$', unicode: true).hasMatch(before.substring(0, before.length - 1))) {
      final full = _value.text.replaceRange(s.start - 1, s.start, '. ');
      _apply(TextEditingValue(text: full, selection: TextSelection.collapsed(offset: s.start + 1)));
      _autoShift();
      _changed();
      return;
    }
    final keep = _shift;
    _shift = KeyboardShift.off; // el espacio no gasta la mayúscula
    insert(' ');
    if (keep == KeyboardShift.lock) _shift = KeyboardShift.lock;
    _autoShift();
    _changed();
  }

  /// Borra lo seleccionado o, si no hay nada seleccionado, el carácter de antes del cursor.
  void backspace() {
    if (_client == null) return;
    final s = _selection;
    if (!s.isCollapsed) {
      _apply(TextEditingValue(text: _value.text.replaceRange(s.start, s.end, ''), selection: TextSelection.collapsed(offset: s.start)));
    } else if (s.start > 0) {
      final before = _value.text.substring(0, s.start).characters;
      final kept = before.skipLast(1).toString();
      _apply(TextEditingValue(text: kept + _value.text.substring(s.start), selection: TextSelection.collapsed(offset: kept.length)));
    } else {
      return;
    }
    _autoShift();
    _changed();
  }

  /// «Intro»: salto de línea en un campo de varias líneas; si no, la acción del campo (enviar, aceptar, siguiente…).
  void enter() {
    final client = _client;
    if (client == null) return;
    if (newline) {
      final keep = _shift;
      _shift = KeyboardShift.off;
      insert('\n');
      if (keep == KeyboardShift.lock) _shift = KeyboardShift.lock;
      _autoShift();
      _changed();
      return;
    }
    client.performAction(_config.inputAction);
  }

  /// Mueve el cursor `by` caracteres (negativo, hacia atrás).
  void moveCursor(int by) {
    if (_client == null) return;
    final s = _selection;
    final at = (by < 0 ? s.start : s.end) + by;
    setCursor(at);
  }

  /// Pone el cursor en `offset` (lo que se toca en el texto del centro).
  void setCursor(int offset) {
    if (_client == null) return;
    _apply(_value.copyWith(selection: TextSelection.collapsed(offset: offset.clamp(0, _value.text.length)), composing: TextRange.empty));
    if (_shift == KeyboardShift.once) _shift = KeyboardShift.off;
    _autoShift();
    _changed();
  }

  /// Selecciona todo el texto.
  void selectAll() {
    if (_client == null) return;
    _apply(_value.copyWith(selection: TextSelection(baseOffset: 0, extentOffset: _value.text.length), composing: TextRange.empty));
    _changed();
  }

  /// Pega lo del portapapeles donde está el cursor.
  Future<void> paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    final keep = _shift;
    _shift = KeyboardShift.off;
    insert(text);
    if (keep == KeyboardShift.lock) _shift = KeyboardShift.lock;
    _changed();
  }

  /// Copia lo seleccionado (o todo, si no hay nada seleccionado). Nunca en un campo de contraseña.
  Future<void> copy() async {
    if (obscure) return;
    final s = _selection;
    final text = s.isCollapsed ? _value.text : s.textInside(_value.text);
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
  }

  DateTime? _lastShift;

  /// ⇧: una mayúscula; otra vez, nada; dos toques seguidos, fijas; con las fijas, nada.
  void toggleShift({DateTime? now, bool lockOnDouble = true}) {
    final at = now ?? DateTime.now();
    final quick = lockOnDouble && _lastShift != null && at.difference(_lastShift!) < const Duration(milliseconds: 350);
    _lastShift = at;
    _shift = switch (_shift) {
      KeyboardShift.off => KeyboardShift.once,
      KeyboardShift.once => quick ? KeyboardShift.lock : KeyboardShift.off,
      KeyboardShift.lock => KeyboardShift.off,
    };
    _changed();
  }

  /// Cambia entre las letras y los números y signos.
  void togglePage() {
    _page = _page == KeyboardPage.letters ? KeyboardPage.symbols : KeyboardPage.letters;
    _changed();
  }

  /// Cierra el teclado: el campo pierde el foco.
  void close() {
    stopDictation();
    _shown = false;
    FocusManager.instance.primaryFocus?.unfocus();
    _changed();
  }

  void _apply(TextEditingValue next) {
    if (_listening && !_dictating) stopDictation(); // escribir a mano corta el dictado (lo ya oído se queda)
    _value = next;
    if (_client != null) TextInput.updateEditingValue(next);
  }

  // ---- el dictado ----

  bool _listening = false;
  bool _dictating = false;
  StreamSubscription<SpeechEvent>? _dictation;
  String _before = '';
  String _after = '';
  String? _notice;
  Timer? _noticeTimer;

  /// El botón de dictar: empieza a escuchar y escribe lo que oye **donde está el cursor** (sustituye lo seleccionado); otra vez, para. Se
  /// puede dictar las veces que haga falta: cada dictado sigue donde quedó el cursor.
  Future<void> toggleDictation() async {
    if (_listening) {
      stopDictation();
      return;
    }
    final input = speech;
    if (input == null || _client == null || obscure) return;
    if (!await input.isAvailable()) {
      _say('Este teléfono no tiene reconocimiento de voz.');
      return;
    }
    if (_client == null) return;
    final s = _selection;
    _before = _value.text.substring(0, s.start);
    _after = _value.text.substring(s.end);
    _listening = true;
    _changed();
    await _dictation?.cancel();
    _dictation = input.listen().listen(
      (event) {
        switch (event) {
          case SpeechPartial(:final text):
            _putHeard(text);
          case SpeechFinal(:final text):
            _putHeard(text);
            _endDictation();
          case SpeechError(:final message):
            _endDictation();
            _say(message);
          case SpeechLevel():
            break;
        }
      },
      onDone: _endDictation,
    );
  }

  /// Para de escuchar; lo que ya se oyó se queda en el campo.
  void stopDictation() {
    if (!_listening) return;
    _listening = false;
    final sub = _dictation;
    _dictation = null;
    unawaited(sub?.cancel());
    unawaited(speech?.stop());
    _changed();
  }

  void _endDictation() {
    if (!_listening) return;
    _listening = false;
    _dictation = null;
    _changed();
  }

  /// Pone lo oído entre lo que había antes y después del cursor (con un espacio de separación si hace falta).
  void _putHeard(String heard) {
    if (!_listening || _client == null) return;
    final text = heard.trim();
    final gap = text.isNotEmpty && _before.isNotEmpty && !RegExp(r'\s$').hasMatch(_before) ? ' ' : '';
    final tail = text.isNotEmpty && _after.isNotEmpty && !RegExp(r'^\s').hasMatch(_after) ? ' ' : '';
    final full = '$_before$gap$text$tail$_after';
    _dictating = true;
    _apply(TextEditingValue(text: full, selection: TextSelection.collapsed(offset: _before.length + gap.length + text.length)));
    _dictating = false;
    _changed();
  }

  void _say(String message) {
    _notice = message;
    _noticeTimer?.cancel();
    _noticeTimer = Timer(const Duration(seconds: 5), () {
      _notice = null;
      _changed();
    });
    _changed();
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    unawaited(_dictation?.cancel());
    super.dispose();
  }

  /// La mayúscula sola: al empezar el texto o una frase (según el campo pida frases, palabras o todo en mayúsculas).
  void _autoShift() {
    if (_shift == KeyboardShift.lock || _page != KeyboardPage.letters) return;
    final caps = _config.textCapitalization;
    if (caps == TextCapitalization.none || obscure) return;
    if (caps == TextCapitalization.characters) {
      _shift = KeyboardShift.once;
      return;
    }
    final before = _value.text.substring(0, _selection.start);
    final start = switch (caps) {
      TextCapitalization.words => before.isEmpty || before.endsWith(' ') || before.endsWith('\n'),
      _ => before.trim().isEmpty || RegExp(r'[.!?¡¿]\s+$|\n$').hasMatch(before),
    };
    if (start) _shift = KeyboardShift.once;
  }

  static bool _numeric(TextInputType type) => type.index == TextInputType.number.index || type.index == TextInputType.phone.index;
}

/// ¿Está Flutter construyendo o pintando la pantalla ahora mismo? (entonces no se puede avisar a los widgets en el acto).
abstract final class SchedulerBindingPhase {
  static bool of() {
    final phase = WidgetsBinding.instance.schedulerPhase;
    return phase == SchedulerPhase.persistentCallbacks || phase == SchedulerPhase.midFrameMicrotasks;
  }
}
