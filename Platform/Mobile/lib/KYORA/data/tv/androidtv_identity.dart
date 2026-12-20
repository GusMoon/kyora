/// La «identidad» del móvil ante una Google TV: un certificado propio (autofirmado) que la tele recuerda al emparejar, y la cuenta
/// del código de 6 letras que demuestra que quien lo escribe está viendo la pantalla.
library;

import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';

/// El certificado y su clave privada, en PEM. Se guarda en la tele recordada (`TvDevice.clientKey`).
class TvIdentity {
  const TvIdentity({required this.cert, required this.key});

  final String cert;
  final String key;

  String encode() => jsonEncode({'cert': cert, 'key': key});

  static TvIdentity? decode(String? text) {
    if (text == null || text.isEmpty) return null;
    try {
      final json = jsonDecode(text);
      if (json is! Map) return null;
      final cert = json['cert'], key = json['key'];
      return cert is String && key is String ? TvIdentity(cert: cert, key: key) : null;
    } on FormatException {
      return null;
    }
  }

  /// Una identidad nueva. Generar la clave tarda unos segundos: va en otro hilo.
  static Future<TvIdentity> generate() => Isolate.run(create);

  static TvIdentity create() {
    final pair = CryptoUtils.generateRSAKeyPair();
    final private = pair.privateKey as RSAPrivateKey;
    final public = pair.publicKey as RSAPublicKey;
    final csr = X509Utils.generateRsaCsrPem({'CN': 'atvremote'}, private, public);
    return TvIdentity(
      cert: X509Utils.generateSelfSignedCertificate(private, csr, 3650),
      key: CryptoUtils.encodeRSAPrivateKeyToPem(private),
    );
  }
}

/// Los bytes DER que hay dentro de un PEM.
Uint8List derOfPem(String pem) => base64.decode(pem.split('\n').where((l) => !l.startsWith('-----')).map((l) => l.trim()).join());

/// Un trozo de DER: su etiqueta y su contenido.
({int tag, Uint8List body, int end}) _tlv(Uint8List data, int at) {
  final tag = data[at];
  var i = at + 1;
  var length = data[i++];
  if (length >= 0x80) {
    final count = length & 0x7f;
    length = 0;
    for (var k = 0; k < count; k++) {
      length = (length << 8) | data[i++];
    }
  }
  return (tag: tag, body: Uint8List.sublistView(data, i, i + length), end: i + length);
}

List<({int tag, Uint8List body, int end})> _children(Uint8List data) {
  final out = <({int tag, Uint8List body, int end})>[];
  var i = 0;
  while (i < data.length) {
    final item = _tlv(data, i);
    out.add(item);
    i = item.end;
  }
  return out;
}

/// El módulo y el exponente de la clave pública RSA de un certificado, sin ceros por delante.
({Uint8List modulus, Uint8List exponent}) rsaPublicKeyOf(Uint8List certificate) {
  try {
    final tbs = _children(_children(_tlv(certificate, 0).body).first.body);
    // la versión (etiqueta 0xA0) es opcional; después: serie, algoritmo, emisor, validez, sujeto y la clave
    final info = tbs[(tbs.first.tag == 0xa0 ? 1 : 0) + 5];
    final bits = _children(info.body)[1].body;
    final key = _children(_tlv(Uint8List.sublistView(bits, 1), 0).body);
    Uint8List trim(Uint8List v) {
      var i = 0;
      while (i < v.length - 1 && v[i] == 0) {
        i++;
      }
      return Uint8List.sublistView(v, i);
    }

    return (modulus: trim(key[0].body), exponent: trim(key[1].body));
  } on RangeError {
    throw const FormatException('Certificado ilegible');
  }
}

/// Lo que hay que contestarle a la tele con el [code] que enseña. `null` si el código no puede ser (mal escrito).
Uint8List? pairingSecret({required String code, required Uint8List clientCert, required Uint8List serverCert}) {
  final clean = code.trim().toUpperCase();
  if (!RegExp(r'^[0-9A-F]{6}$').hasMatch(clean)) return null;
  List<int> hex(String text) => [for (var i = 0; i < text.length; i += 2) int.parse(text.substring(i, i + 2), radix: 16)];
  final client = rsaPublicKeyOf(clientCert);
  final server = rsaPublicKeyOf(serverCert);
  final hash = CryptoUtils.getHashPlain(
    Uint8List.fromList([...client.modulus, ...client.exponent, ...server.modulus, ...server.exponent, ...hex(clean.substring(2))]),
    algorithmName: 'SHA-256',
  );
  // las dos primeras letras del código son el comienzo del resultado: así se sabe antes de mandar nada si está mal
  return hash.first == hex(clean.substring(0, 2)).first ? hash : null;
}
