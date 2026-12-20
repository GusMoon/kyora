/// Buscar televisiones en la Wi-Fi: las LG con SSDP (el «¿quién hay ahí?» de UPnP) y las Google TV (TCL) con mDNS. En los dos casos es
/// un paquete UDP multicast y cada tele contesta con su dirección.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'tv_device.dart';
import 'tv_network.dart';

abstract class TvDiscovery {
  /// Va soltando las teles que contestan durante [timeout]; cada una una sola vez.
  Stream<TvDevice> search({Duration timeout = const Duration(seconds: 5)});
}

/// Las cabeceras de una respuesta SSDP (en minúsculas).
Map<String, String> parseSsdp(String text) {
  final headers = <String, String>{};
  for (final line in const LineSplitter().convert(text).skip(1)) {
    final i = line.indexOf(':');
    if (i <= 0) continue;
    headers[line.substring(0, i).trim().toLowerCase()] = line.substring(i + 1).trim();
  }
  return headers;
}

/// ¿De qué marca es lo que contestó? `null` si no es una tele que sepamos manejar.
String? ssdpBrand(Map<String, String> headers) {
  final text = '${headers['st'] ?? ''} ${headers['usn'] ?? ''} ${headers['server'] ?? ''}'.toLowerCase();
  if (text.contains('lge') || text.contains('webos')) return 'lg';
  return null;
}

/// La tele que describe esa respuesta (`null` si no lo es). [sender] es quien mandó el paquete: sirve si la respuesta no trae dirección.
TvDevice? tvFromSsdp(Map<String, String> headers, {String? sender, String? friendlyName}) {
  final brand = ssdpBrand(headers);
  if (brand == null) return null;
  final host = Uri.tryParse(headers['location'] ?? '')?.host;
  final address = host != null && host.isNotEmpty ? host : sender;
  if (address == null || address.isEmpty) return null;
  final uuid = RegExp('uuid:([0-9a-fA-F-]+)').firstMatch(headers['usn'] ?? '')?.group(1);
  final name = friendlyName?.trim();
  return TvDevice(id: '$brand:${uuid ?? address}', name: name == null || name.isEmpty ? 'LG webOS TV' : name, host: address, brand: brand);
}

/// El nombre que la tele da en su descripción (`<friendlyName>`).
String? friendlyNameOf(String xml) {
  final name = RegExp('<friendlyName>(.*?)</friendlyName>', dotAll: true).firstMatch(xml)?.group(1)?.trim();
  return name == null || name.isEmpty ? null : name;
}

/// No busca nada (pruebas y plataformas sin red local).
class NoTvDiscovery implements TvDiscovery {
  const NoTvDiscovery();

  @override
  Stream<TvDevice> search({Duration timeout = const Duration(seconds: 5)}) => const Stream.empty();
}

class SsdpTvDiscovery implements TvDiscovery {
  SsdpTvDiscovery({this.network = const NoTvNetwork(), InternetAddress? group, this.port = 1900, this.describe = _describe}) : group = group ?? InternetAddress('239.255.255.250');

  final TvNetwork network;

  /// Adónde se pregunta (en las pruebas, una dirección local).
  final InternetAddress group;
  final int port;

  /// Cómo se lee la descripción de la tele (en las pruebas, una falsa).
  final Future<String?> Function(String location) describe;

  static const targets = ['urn:lge-com:service:webos-second-screen:1', 'urn:dial-multiscreen-org:service:dial:1', 'ssdp:all'];

  static Future<String?> _describe(String location) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final request = await client.getUrl(Uri.parse(location)).timeout(const Duration(seconds: 2));
      final response = await request.close().timeout(const Duration(seconds: 2));
      return await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 2));
    } on Object {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  @override
  Stream<TvDevice> search({Duration timeout = const Duration(seconds: 5)}) {
    final out = StreamController<TvDevice>();
    RawDatagramSocket? socket;
    Timer? stop;
    final seen = <String>{};
    var closed = false;

    Future<void> finish() async {
      if (closed) return;
      closed = true;
      stop?.cancel();
      socket?.close();
      await network.multicast(false);
      await out.close();
    }

    Future<void> run() async {
      await network.multicast(true);
      try {
        final udp = socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        stop = Timer(timeout, finish);
        udp.listen((event) async {
          if (event != RawSocketEvent.read) return;
          final datagram = udp.receive();
          if (datagram == null) return;
          final headers = parseSsdp(utf8.decode(datagram.data, allowMalformed: true));
          var tv = tvFromSsdp(headers, sender: datagram.address.address);
          if (tv == null || !seen.add(tv.id)) return;
          final location = headers['location'];
          final xml = location == null ? null : await describe(location);
          if (xml != null) tv = tvFromSsdp(headers, sender: datagram.address.address, friendlyName: friendlyNameOf(xml)) ?? tv;
          if (!closed) out.add(tv);
        });
        // tres rondas, por si la primera se pierde
        for (var round = 0; round < 3 && !closed; round++) {
          for (final st in targets) {
            final message = 'M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: "ssdp:discover"\r\nMX: 2\r\nST: $st\r\n\r\n';
            udp.send(utf8.encode(message), group, port);
          }
          await Future<void>.delayed(const Duration(milliseconds: 700));
        }
      } on Object {
        await finish();
      }
    }

    out.onListen = () => unawaited(run());
    out.onCancel = finish;
    return out.stream;
  }
}

// ── Google TV (mDNS) ──────────────────────────────────────────────────────────

/// El servicio con que una Google TV anuncia su mando.
const androidTvService = '_androidtvremote2._tcp.local';

/// La pregunta «¿quién ofrece [service]?». Pide que contesten directamente a quien pregunta.
List<int> mdnsQuery(String service) => [
  0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0,
  for (final label in service.split('.')) ...[utf8.encode(label).length, ...utf8.encode(label)],
  0, 0, 12, 0x80, 1,
];

/// Lee un nombre DNS (con sus atajos a nombres ya escritos). Devuelve el nombre y dónde sigue el paquete.
(List<String>, int) _dnsName(List<int> data, int at) {
  final labels = <String>[];
  var i = at, end = -1, jumps = 0;
  while (true) {
    final length = data[i];
    if (length == 0) {
      i++;
      break;
    }
    if (length & 0xc0 == 0xc0) {
      if (end < 0) end = i + 2;
      i = ((length & 0x3f) << 8) | data[i + 1];
      if (++jumps > 20) throw const FormatException('Nombre DNS en bucle');
      continue;
    }
    labels.add(utf8.decode(data.sublist(i + 1, i + 1 + length), allowMalformed: true));
    i += 1 + length;
  }
  return (labels, end < 0 ? i : end);
}

/// Las Google TV que aparecen en una respuesta mDNS. [sender] es quien la mandó: sirve si no trae la dirección.
List<TvDevice> tvsFromMdns(List<int> data, {required String sender}) {
  try {
    int u16(int at) => (data[at] << 8) | data[at + 1];
    if (data.length < 12 || data[2] & 0x80 == 0) return const []; // no es una respuesta
    var i = 12;
    for (var q = 0; q < u16(4); q++) {
      i = _dnsName(data, i).$2 + 4;
    }
    final instances = <String, List<String>>{};
    final targets = <String, String>{};
    final addresses = <String, String>{};
    final records = u16(6) + u16(8) + u16(10);
    for (var r = 0; r < records; r++) {
      final (name, afterName) = _dnsName(data, i);
      final type = u16(afterName);
      final length = u16(afterName + 8);
      final start = afterName + 10;
      final key = name.join('.').toLowerCase();
      if (type == 12 && key == androidTvService) {
        final instance = _dnsName(data, start).$1;
        if (instance.isNotEmpty) instances[instance.join('.').toLowerCase()] = instance;
      } else if (type == 33) {
        targets[key] = _dnsName(data, start + 6).$1.join('.').toLowerCase();
      } else if (type == 1 && length == 4) {
        addresses[key] = data.sublist(start, start + 4).join('.');
      }
      i = start + length;
    }
    return [
      for (final MapEntry(:key, :value) in instances.entries)
        TvDevice(id: 'androidtv:${value.first.toLowerCase()}', name: value.first, host: addresses[targets[key]] ?? sender, brand: 'androidtv'),
    ];
  } on RangeError {
    return const [];
  } on FormatException {
    return const [];
  }
}

class MdnsTvDiscovery implements TvDiscovery {
  MdnsTvDiscovery({this.network = const NoTvNetwork(), InternetAddress? group, this.port = 5353}) : group = group ?? InternetAddress('224.0.0.251');

  final TvNetwork network;
  final InternetAddress group;
  final int port;

  @override
  Stream<TvDevice> search({Duration timeout = const Duration(seconds: 5)}) {
    final out = StreamController<TvDevice>();
    RawDatagramSocket? socket;
    Timer? stop;
    final seen = <String>{};
    var closed = false;

    Future<void> finish() async {
      if (closed) return;
      closed = true;
      stop?.cancel();
      socket?.close();
      await network.multicast(false);
      await out.close();
    }

    Future<void> run() async {
      await network.multicast(true);
      try {
        final udp = socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        stop = Timer(timeout, finish);
        udp.listen((event) {
          if (event != RawSocketEvent.read) return;
          final datagram = udp.receive();
          if (datagram == null) return;
          for (final tv in tvsFromMdns(datagram.data, sender: datagram.address.address)) {
            if (!closed && seen.add(tv.id)) out.add(tv);
          }
        });
        for (var round = 0; round < 3 && !closed; round++) {
          udp.send(mdnsQuery(androidTvService), group, port);
          await Future<void>.delayed(const Duration(milliseconds: 900));
        }
      } on Object {
        await finish();
      }
    }

    out.onListen = () => unawaited(run());
    out.onCancel = finish;
    return out.stream;
  }
}

/// Varias formas de buscar a la vez.
class CombinedTvDiscovery implements TvDiscovery {
  const CombinedTvDiscovery(this.searches);

  final List<TvDiscovery> searches;

  @override
  Stream<TvDevice> search({Duration timeout = const Duration(seconds: 5)}) {
    final out = StreamController<TvDevice>();
    final subs = <StreamSubscription<TvDevice>>[];
    var pending = searches.length;
    out.onListen = () {
      if (pending == 0) unawaited(out.close());
      for (final search in searches) {
        subs.add(
          search.search(timeout: timeout).listen(
            out.add,
            onError: (Object _) {},
            onDone: () {
              if (--pending == 0) unawaited(out.close());
            },
          ),
        );
      }
    };
    out.onCancel = () async {
      for (final sub in subs) {
        await sub.cancel();
      }
    };
    return out.stream;
  }
}

/// ¿Qué tele hay en esa dirección? (para «Vincular IP»). `null` si no contesta ninguna de las que sabemos manejar.
Future<TvDevice?> probeTv(String host, {Duration timeout = const Duration(seconds: 3), int androidPort = 6466, List<int> lgPorts = const [3001, 3000]}) async {
  Future<bool> open(int port) async {
    try {
      final socket = await Socket.connect(host, port, timeout: timeout);
      socket.destroy();
      return true;
    } on Object {
      return false;
    }
  }

  if (await open(androidPort)) return TvDevice(id: 'androidtv:$host', name: 'Google TV', host: host, brand: 'androidtv');
  for (final port in lgPorts) {
    if (await open(port)) return TvDevice(id: 'lg:$host', name: 'LG webOS TV', host: host);
  }
  return null;
}
