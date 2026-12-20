/// Buscar televisiones en la Wi-Fi con SSDP (el «¿quién hay ahí?» de UPnP): un paquete UDP multicast y cada tele contesta con su dirección.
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
