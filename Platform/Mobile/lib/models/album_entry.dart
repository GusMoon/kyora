import 'track.dart';

/// Un álbum de la música: las canciones enviadas desde la PC (`received`), la carpeta elegida del teléfono (`root`) o una de sus carpetas.
class AlbumEntry {
  const AlbumEntry({required this.id, required this.title, this.folder});

  /// `received`, `root` o la dirección de la carpeta.
  final String id;
  final String title;
  final LocalFolder? folder;

  bool get received => id == 'received';

  /// La carpeta de la que salen sus canciones (`null` = la raíz; las enviadas no tienen carpeta).
  String? get dirUri => folder?.uri;
}
