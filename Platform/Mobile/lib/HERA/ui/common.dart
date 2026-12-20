/// Lo que comparten varias pantallas: textos de fecha y de ruta, el icono de cada archivo y la miniatura.
library;

import 'dart:io';

import 'package:flutter/material.dart';

import '../../KYORA/util/format.dart';
import '../data/phone_library.dart';
import '../theme/widgets.dart';

const _months = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
const _weekdays = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];

/// «Hoy», «Ayer», «10 dic».
String shortDay(DateTime moment, [DateTime? now]) {
  final today = now ?? DateTime.now();
  if (sameDay(moment, today)) return 'Hoy';
  if (sameDay(moment, DateTime(today.year, today.month, today.day - 1))) return 'Ayer';
  return '${moment.day.toString().padLeft(2, '0')} ${_months[moment.month - 1]}';
}

String hourText(DateTime moment) => '${moment.hour.toString().padLeft(2, '0')}:${moment.minute.toString().padLeft(2, '0')}';

/// En las listas de mensajes: la hora si es de hoy; si no, «Ayer», «Lun» o la fecha.
String whenText(DateTime moment, [DateTime? now]) {
  final today = now ?? DateTime.now();
  if (sameDay(moment, today)) return hourText(moment);
  final days = DateTime(today.year, today.month, today.day).difference(DateTime(moment.year, moment.month, moment.day)).inDays;
  if (days > 1 && days < 7) return _weekdays[moment.weekday - 1];
  return shortDay(moment, today);
}

/// El icono de un archivo según su clase, con los colores de los bocetos.
Widget fileIconBox(FileKind kind, {double size = 40}) => switch (kind) {
  FileKind.pdf => HeraIconBox(Icons.picture_as_pdf_rounded, size: size),
  FileKind.document => HeraIconBox.dark(Icons.description_rounded, size: size),
  FileKind.archive => HeraIconBox.sand(Icons.folder_zip_rounded, size: size),
  FileKind.image => HeraIconBox.sand(Icons.image_rounded, size: size),
};

/// La miniatura cuadrada de una imagen del teléfono.
class PhoneThumb extends StatelessWidget {
  const PhoneThumb(this.path, {super.key, this.size = 40, this.radius = 10});

  final String path;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: Image.file(
      File(path),
      width: size,
      height: size,
      fit: BoxFit.cover,
      cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
      errorBuilder: (_, _, _) => HeraIconBox.sand(Icons.image_rounded, size: size),
    ),
  );
}
