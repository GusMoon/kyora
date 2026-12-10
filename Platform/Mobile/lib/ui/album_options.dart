/// Lo que se decide al borrar un álbum que tiene canciones.
enum AlbumDeletion { moveFirst, deleteAll }

/// «0.85×» (sin ceros de más).
String _times(double value) {
  final v = (value * 100).round() / 100;
  final text = v == v.roundToDouble() ? v.round().toString() : v.toString();
  return '${text.replaceAll('.', ',')}×';
}

/// Cómo se mueve y se escribe la velocidad (y el tono) en el reactor de opciones: de 0,05 en 0,05 y como «0,85×».
abstract final class RateMeter {
  /// Lo que se mueve el valor de un paso al siguiente.
  static const step = 0.05;

  static String label(double rate) => _times(rate);
}
