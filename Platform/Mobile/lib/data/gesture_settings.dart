import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Cada gesto de la app que se puede apagar (Configuración > Gestos). Todos vienen encendidos.
enum Gesture {
  // ----- Inicio -----
  homeDoubleTapOff('Tocar dos veces para apagar la pantalla', 'En el inicio, fuera del estado y de las fichas.', 'Inicio'),
  homeSwipeUp('Deslizar hacia arriba: todas las apps', 'Desde el inicio, abre la lista de apps.', 'Inicio'),
  dockSwipeUp('Deslizar hacia arriba sobre la barra de abajo: apps', 'Desde cualquier pantalla, abre la lista de apps al instante (hacia abajo la cierra).', 'Inicio'),
  reactorHold('Mantener la barra de abajo: reactor', 'Brillo, volumen, Wi‑Fi y la telemetría.', 'Inicio'),
  cornerButtons('Esquinas de abajo: atrás y regresar', 'Los toques invisibles de las dos esquinas.', 'Inicio'),

  // ----- Cuadrícula de apps -----
  appHold('Mantener una app: menú o moverla', 'Su menú (icono y demás) o arrastrarla a una división.', 'Apps'),
  divisionHold('Mantener una división: menú', 'Renombrar o borrar la división.', 'Apps'),
  divisionDoubleTap('Dos toques en zona vacía: nueva división', 'Crea una división con el nombre que quieras.', 'Apps'),
  letterRail('Deslizar el riel A–Z', 'Filtra la cuadrícula por letra.', 'Apps'),

  // ----- Calendar -----
  calendarSwipe('Deslizar entre pestañas', 'Agenda, hábitos, recordatorios y tareas.', 'Calendar'),

  // ----- Music -----
  ringSwipe('Girar la ruleta de discos', 'Deslizando el anillo de álbumes.', 'Music'),
  discTaps('Tocar el disco: poner, pausar, anterior y siguiente', 'Centro: poner o pausar. Costados: anterior y siguiente.', 'Music'),
  discHold('Mantener el disco: opciones del álbum', 'Aleatorio, repetir, velocidad, portada…', 'Music'),
  songHold('Mantener una canción: sus opciones', 'Poner ahora, favorita, mover, borrar.', 'Music'),
  musicMultiSelect('Dos dedos: selección múltiple de canciones', 'Pasa dos dedos por las canciones para elegirlas.', 'Music'),

  // ----- Notes -----
  noteHold('Mantener una cápsula, página o versión', 'Su menú, o borrarla.', 'Notes'),
  notesMultiSelect('Dos dedos: selección múltiple de notas', 'Pasa dos dedos por las notas para elegirlas.', 'Notes'),

  // ----- Archivos y Servidor -----
  sourceHold('Mantener una carpeta de la izquierda', 'Las carpetas de la columna de la izquierda (las favoritas: orden o quitar).', 'Archivos'),
  fileHold('Mantener un archivo: su información', 'Se ve en el centro, con sus acciones.', 'Archivos'),
  filesMultiSelect('Dos dedos: selección múltiple de archivos', 'Pasa dos dedos por los archivos para elegirlos.', 'Archivos'),

  // ----- Chat -----
  chatHold('Mantener un mensaje o un contacto: menú', 'Copiar, borrar o llamar.', 'Chat'),

  // ----- Avisos -----
  noticeSwipe('Deslizar un aviso para quitarlo', 'Las tarjetas que salen arriba.', 'Avisos'),

  // ----- Control -----
  controlLetterSlide('Deslizar sobre las letras', 'Salta a la letra donde está el dedo.', 'Control'),

  // ----- Teclado -----
  keyAccentHold('Mantener una vocal: acentos', 'á, é, í… y la ñ.', 'Teclado'),
  keyDoubleShift('Dos toques en ⇧: mayúsculas fijas', 'Con uno, solo la siguiente letra.', 'Teclado'),
  keyDoubleTapSelectAll('Dos toques en el texto: seleccionar todo', 'Elige todo lo que hay escrito.', 'Teclado');

  const Gesture(this.label, this.hint, this.group);

  final String label;
  final String hint;
  final String group;

  /// La clave con la que se guarda en el teléfono (el doble toque del inicio conserva la de antes).
  String get key => this == homeDoubleTapOff ? 'gesture.double_tap_off' : 'gesture.$name';
}

/// Los ajustes de los gestos (Configuración > Gestos): un interruptor por gesto, encendidos de serie. Se guardan en el teléfono.
class GestureSettings extends ChangeNotifier {
  GestureSettings._(this._prefs) : _on = {for (final g in Gesture.values) g: _prefs?.getBool(g.key) ?? true};

  /// Los ajustes guardados en el teléfono.
  static Future<GestureSettings> open() async => GestureSettings._(await SharedPreferences.getInstance());

  /// En memoria (las pruebas). `doubleTapOff` deja el doble toque del inicio como se quiera.
  factory GestureSettings.memory({bool doubleTapOff = true}) => GestureSettings._(null).._on[Gesture.homeDoubleTapOff] = doubleTapOff;

  final SharedPreferences? _prefs;
  final Map<Gesture, bool> _on;

  /// Si el gesto está encendido.
  bool isOn(Gesture gesture) => _on[gesture] ?? true;

  /// Cuántos gestos están encendidos (para el resumen de Configuración).
  int get onCount => Gesture.values.where(isOn).length;

  /// Enciende o apaga un gesto (avisa solo si cambia).
  Future<void> set(Gesture gesture, bool value) async {
    if (value == isOn(gesture)) return;
    _on[gesture] = value;
    notifyListeners();
    await _prefs?.setBool(gesture.key, value);
  }

  /// Tocar dos veces el fondo de Inicio apaga la pantalla.
  bool get doubleTapOff => isOn(Gesture.homeDoubleTapOff);

  Future<void> setDoubleTapOff(bool value) => set(Gesture.homeDoubleTapOff, value);
}

/// Pone los ajustes al alcance de toda la app: cada gesto mira aquí si está encendido. Sin él (las pruebas de una pantalla suelta) todo
/// está encendido.
class GestureScope extends InheritedNotifier<GestureSettings> {
  const GestureScope({super.key, required GestureSettings settings, required super.child}) : super(notifier: settings);

  static final GestureSettings _all = GestureSettings.memory();

  /// Los ajustes, avisando al cambiar (para construir con ellos).
  static GestureSettings of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<GestureScope>()?.notifier ?? _all;

  /// Los ajustes sin engancharse (para decidir dentro de un toque).
  static GestureSettings read(BuildContext context) => context.getInheritedWidgetOfExactType<GestureScope>()?.notifier ?? _all;
}
