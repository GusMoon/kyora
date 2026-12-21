/// Lo que el móvil sabe de una televisión: quién es, dónde está y cómo se le habla.
library;

/// Una tele de la casa. Se recuerda en el teléfono ([TvStore]): con la `clientKey` no vuelve a preguntar «¿Permitir?» y con la `mac`
/// se puede encender (Wake-on-LAN) cuando está apagada.
class TvDevice {
  const TvDevice({required this.id, required this.name, required this.host, this.brand = 'lg', this.mac, this.clientKey, this.favorites = const [], this.renamed = false, this.originalName});

  /// Estable entre búsquedas (el UDN de la tele o, si no lo dice, su dirección).
  final String id;
  final String name;
  final String host;

  /// El controlador que la maneja: `lg` (webOS) o `androidtv` (Google TV: TCL y otras).
  final String brand;

  /// La MAC (aa:bb:cc:dd:ee:ff) para encenderla. La tele la dice al conectar.
  final String? mac;

  /// Lo que demuestra que ya se emparejó: la clave que dio la LG, o el certificado del móvil para una Google TV.
  final String? clientKey;

  /// Los ids de las apps favoritas (salen primero).
  final List<String> favorites;

  /// ¿El nombre lo puso la persona? Entonces una búsqueda no lo pisa.
  final bool renamed;

  /// Cómo dice la tele que se llama (se guarda aparte: ponerle otro nombre no lo borra).
  final String? originalName;

  /// El nombre original, si se sabe.
  String? get original => originalName ?? (renamed ? null : name);

  /// La misma tele con el nombre que le pone la persona.
  TvDevice renamedTo(String name) => copyWith(name: name, renamed: true, originalName: original);

  /// La misma tele sin la clave guardada (para volver a emparejarla).
  TvDevice withoutKey() => TvDevice(id: id, name: name, host: host, brand: brand, mac: mac, favorites: favorites, renamed: renamed, originalName: originalName);

  TvDevice copyWith({String? name, String? host, String? mac, String? clientKey, List<String>? favorites, bool? renamed, String? originalName}) => TvDevice(
    id: id,
    name: name ?? this.name,
    host: host ?? this.host,
    brand: brand,
    mac: mac ?? this.mac,
    clientKey: clientKey ?? this.clientKey,
    favorites: favorites ?? this.favorites,
    renamed: renamed ?? this.renamed,
    originalName: originalName ?? this.originalName,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'host': host,
    'brand': brand,
    'mac': ?mac,
    'clientKey': ?clientKey,
    'favorites': favorites,
    if (renamed) 'renamed': true,
    'originalName': ?originalName,
  };

  static TvDevice? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'], host = json['host'];
    if (id is! String || id.isEmpty || host is! String || host.isEmpty) return null;
    final name = json['name'];
    final mac = json['mac'], key = json['clientKey'], favorites = json['favorites'], original = json['originalName'];
    return TvDevice(
      id: id,
      name: name is String && name.trim().isNotEmpty ? name : 'Televisión',
      host: host,
      brand: json['brand'] is String ? json['brand']! as String : 'lg',
      mac: mac is String && mac.isNotEmpty ? mac : null,
      clientKey: key is String && key.isNotEmpty ? key : null,
      favorites: [if (favorites is List) for (final f in favorites) if (f is String) f],
      renamed: json['renamed'] == true,
      originalName: original is String && original.isNotEmpty ? original : null,
    );
  }
}

/// Una app de la tele (Netflix, YouTube…).
class TvApp {
  const TvApp({required this.id, required this.name});

  final String id;
  final String name;
}

/// Un canal de la lista de la tele.
class TvChannel {
  const TvChannel({required this.id, required this.number, required this.name});

  final String id;
  final String number;
  final String name;
}

/// Una entrada de vídeo (HDMI 1, HDMI 2…).
class TvInput {
  const TvInput({required this.id, required this.label});

  final String id;
  final String label;
}

/// Las teclas del mando que se mandan tal cual.
enum TvButton {
  up('UP'),
  down('DOWN'),
  left('LEFT'),
  right('RIGHT'),
  enter('ENTER'),
  back('BACK'),
  home('HOME'),
  menu('MENU'),
  exit('EXIT'),
  info('INFO');

  const TvButton(this.lgName);

  /// Cómo la llama una LG webOS.
  final String lgName;
}

/// Lo del reproductor: pausar, seguir, saltar.
enum TvMedia { play, pause, stop, rewind, forward }

/// Cómo está la conexión con la tele.
enum TvLink {
  idle,
  connecting,

  /// La tele está preguntando «¿Permitir?»: hay que aceptar en su pantalla con su mando.
  pairing,

  /// La tele está enseñando un código que hay que escribir en el móvil (Google TV).
  code,
  online,

  /// No contesta (apagada, otra red).
  offline,

  /// La tele no aceptó al móvil.
  refused,
}

/// Lo que se sabe de la tele ahora mismo.
class TvSnapshot {
  const TvSnapshot({this.link = TvLink.idle, this.volume, this.muted = false, this.appId = '', this.mac, this.clientKey, this.detail = ''});

  final TvLink link;
  final int? volume;
  final bool muted;

  /// La app que tiene delante (vacío si no se sabe).
  final String appId;

  /// Si la tele la dijo en esta conexión.
  final String? mac;

  /// Si la tele dio una clave nueva en esta conexión.
  final String? clientKey;

  /// Qué pasó, si algo falló.
  final String detail;

  TvSnapshot copyWith({TvLink? link, int? volume, bool? muted, String? appId, String? mac, String? clientKey, String? detail}) => TvSnapshot(
    link: link ?? this.link,
    volume: volume ?? this.volume,
    muted: muted ?? this.muted,
    appId: appId ?? this.appId,
    mac: mac ?? this.mac,
    clientKey: clientKey ?? this.clientKey,
    detail: detail ?? this.detail,
  );
}
