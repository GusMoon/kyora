/// Lo justo de protobuf para hablar con una Google TV: escribir y leer números, textos y mensajes anidados, y los marcos
/// «longitud + mensaje» que van por el socket. No hace falta el generador de código para una docena de mensajes.
library;

import 'dart:convert';
import 'dart:typed_data';

List<int> _varint(int value) {
  final out = <int>[];
  var v = value;
  while (v >= 0x80) {
    out.add((v & 0x7f) | 0x80);
    v >>= 7;
  }
  out.add(v);
  return out;
}

/// Un mensaje que se va armando campo a campo.
class Proto {
  final _bytes = BytesBuilder(copy: false);

  void number(int field, int value) {
    _bytes.add(_varint(field << 3));
    _bytes.add(_varint(value));
  }

  void bytes(int field, List<int> value) {
    _bytes.add(_varint((field << 3) | 2));
    _bytes.add(_varint(value.length));
    _bytes.add(value);
  }

  void text(int field, String value) => bytes(field, utf8.encode(value));

  void message(int field, Proto value) => bytes(field, value.build());

  Uint8List build() => _bytes.toBytes();
}

/// Un mensaje ya leído: por número de campo, sus valores (`int` o `Uint8List`).
class ProtoRead {
  ProtoRead(Uint8List data) {
    var i = 0;
    int varint() {
      var value = 0, shift = 0;
      while (i < data.length) {
        final byte = data[i++];
        value |= (byte & 0x7f) << shift;
        if (byte < 0x80) break;
        shift += 7;
      }
      return value;
    }

    while (i < data.length) {
      final tag = varint();
      final field = tag >> 3;
      switch (tag & 7) {
        case 0:
          (_fields[field] ??= []).add(varint());
        case 2:
          final length = varint();
          if (length < 0 || i + length > data.length) return;
          (_fields[field] ??= []).add(Uint8List.sublistView(data, i, i + length));
          i += length;
        case 1:
          i += 8;
        case 5:
          i += 4;
        default:
          return;
      }
    }
  }

  final _fields = <int, List<Object>>{};

  bool has(int field) => _fields.containsKey(field);

  int number(int field, [int fallback = 0]) {
    final value = _fields[field]?.last;
    return value is int ? value : fallback;
  }

  String text(int field) {
    final value = _fields[field]?.last;
    return value is Uint8List ? utf8.decode(value, allowMalformed: true) : '';
  }

  Uint8List bytes(int field) {
    final value = _fields[field]?.last;
    return value is Uint8List ? value : Uint8List(0);
  }

  /// El mensaje anidado del campo (vacío si no vino).
  ProtoRead message(int field) => ProtoRead(bytes(field));
}

/// El mensaje con su longitud delante, como viaja por el socket.
Uint8List frame(Proto message) {
  final body = message.build();
  return (BytesBuilder()
        ..add(_varint(body.length))
        ..add(body))
      .toBytes();
}

/// Va juntando lo que llega por el socket y devuelve los mensajes completos.
class FrameReader {
  final _pending = <int>[];

  List<Uint8List> add(List<int> data) {
    _pending.addAll(data);
    final out = <Uint8List>[];
    while (true) {
      var length = 0, shift = 0, i = 0;
      var complete = false;
      while (i < _pending.length && shift < 35) {
        final byte = _pending[i++];
        length |= (byte & 0x7f) << shift;
        shift += 7;
        if (byte < 0x80) {
          complete = true;
          break;
        }
      }
      if (!complete || _pending.length < i + length) return out;
      out.add(Uint8List.fromList(_pending.sublist(i, i + length)));
      _pending.removeRange(0, i + length);
    }
  }
}
