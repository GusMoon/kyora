import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme.dart';
import 'glyph_builder.dart';
import 'holo_icons.dart';

/// El **paquete de iconos** de Mobile: 45 iconos de trazo, dibujados en la cuadrícula de 24 × 24 con el mismo estilo que el resto de la app
/// (línea fina con brillo del acento), para ponérselos a cualquier app del teléfono. Cada uno lleva su nombre, su categoría y las palabras
/// con las que se reconoce a qué apps les va (`keywords`, sobre el paquete y el nombre de la app, en minúsculas y sin acentos).
enum PackGlyph {
  phone('Teléfono', 'Comunicación', ['dialer', 'phone', 'telefono', 'llamad', 'incallui']),
  messages('Mensajes', 'Comunicación', ['messaging', 'mensaje', 'sms', 'whatsapp', 'telegram', 'signal', 'messenger', 'chat']),
  mail('Correo', 'Comunicación', ['gmail', 'mail', 'correo', 'outlook', 'proton']),
  contacts('Contactos', 'Comunicación', ['contacts', 'contacto', 'agenda']),
  social('Redes', 'Comunicación', ['facebook', 'instagram', 'twitter', 'tiktok', 'snapchat', 'linkedin', 'reddit', 'threads', 'mastodon', 'discord', 'pinterest']),
  videocall('Videollamada', 'Comunicación', ['zoom', 'meet', 'teams', 'skype', 'duo', 'facetime', 'videollamada']),
  browser('Navegador', 'Internet', ['chrome', 'browser', 'firefox', 'edge', 'brave', 'navegador', 'opera', 'duckduckgo', 'vivaldi']),
  maps('Mapas', 'Internet', ['maps', 'mapa', 'waze', 'navigation', 'gps', 'osmand']),
  camera('Cámara', 'Imagen y vídeo', ['camera', 'camara']),
  photos('Fotos', 'Imagen y vídeo', ['photos', 'fotos', 'gallery', 'galeria', 'picsart', 'snapseed']),
  streaming('Vídeo', 'Imagen y vídeo', ['youtube', 'netflix', 'primevideo', 'prime video', 'disney', 'hbo', 'video', 'twitch', 'plex', 'vlc', 'cine']),
  music('Música', 'Audio', ['music', 'musica', 'spotify', 'deezer', 'tidal', 'soundcloud', 'reproductor']),
  podcast('Podcast', 'Audio', ['podcast', 'radio', 'audible', 'pocketcasts']),
  games('Juegos', 'Juegos', ['game', 'juego', 'steam', 'minecraft', 'roblox', 'clash', 'pubg', 'fortnite', 'candy']),
  notes('Notas', 'Productividad', ['keep', 'notes', 'notas', 'notion', 'onenote', 'evernote', 'bloc', 'tareas', 'todo']),
  docs('Documentos', 'Productividad', ['docs', 'word', 'writer', 'pdf', 'sheets', 'excel', 'slides', 'powerpoint', 'office', 'documento']),
  files('Archivos', 'Productividad', ['files', 'archivos', 'drive', 'dropbox', 'onedrive', 'explorer', 'manager', 'mega', 'documentsui']),
  calendar('Calendario', 'Productividad', ['calendar', 'calendario']),
  clock('Reloj', 'Productividad', ['clock', 'reloj', 'alarm', 'cronometro', 'timer']),
  calculator('Calculadora', 'Productividad', ['calculator', 'calculadora']),
  weather('Clima', 'Internet', ['weather', 'clima', 'tiempo', 'meteo']),
  shopping('Compras', 'Dinero', ['amazon', 'aliexpress', 'temu', 'ebay', 'shop', 'compra', 'mercadolibre', 'shein', 'walmart']),
  bank('Banco', 'Dinero', ['bank', 'banco', 'bbva', 'santander', 'banorte', 'nubank', 'bancolombia', 'hsbc', 'citi']),
  pay('Pagos', 'Dinero', ['wallet', 'cartera', 'pago', 'paypal', 'mercadopago', 'googlepay', 'pay']),
  finance('Finanzas', 'Dinero', ['finance', 'finanzas', 'bolsa', 'crypto', 'binance', 'coinbase', 'trading', 'stock', 'invest']),
  health('Salud', 'Vida', ['health', 'salud', 'doctor', 'medic', 'farmacia']),
  fitness('Ejercicio', 'Vida', ['fit', 'gym', 'workout', 'strava', 'running', 'ejercicio', 'sport', 'deporte']),
  food('Comida', 'Vida', ['food', 'comida', 'restaurant', 'rappi', 'ubereats', 'recipe', 'receta', 'delivery', 'dominos', 'starbucks']),
  travel('Viajes', 'Vida', ['airline', 'vuelo', 'flight', 'booking', 'airbnb', 'travel', 'viaje', 'trip', 'skyscanner', 'despegar']),
  transport('Transporte', 'Vida', ['uber', 'didi', 'cabify', 'taxi', 'lyft', 'bus', 'metro', 'transporte', 'ride']),
  education('Estudio', 'Vida', ['duolingo', 'classroom', 'learn', 'khan', 'coursera', 'edu', 'school', 'escuela', 'udemy', 'study']),
  tools('Herramientas', 'Sistema', ['tools', 'herramienta', 'utility', 'cleaner', 'toolbox']),
  smarthome('Casa', 'Sistema', ['hogar', 'alexa', 'tuya', 'smartthings', 'hue', 'nest', 'casa', 'smarthome', 'homeassistant']),
  security('Seguridad', 'Sistema', ['security', 'seguridad', 'vpn', 'authenticator', 'password', 'bitwarden', '1password', 'lastpass', 'antivirus', 'nord']),
  news('Noticias', 'Internet', ['news', 'noticias', 'feedly', 'periodico', 'medium', 'flipboard']),
  system('Sistema', 'Sistema', ['system', 'sistema', 'samsung', 'xiaomi', 'miui']),
  settings('Ajustes', 'Sistema', ['settings', 'ajustes', 'configuracion']),
  cloud('Nube', 'Sistema', ['cloud', 'nube', 'icloud']),
  store('Tienda de apps', 'Sistema', ['vending', 'play store', 'google play', 'market', 'apkpure', 'fdroid', 'aurora']),
  terminal('Terminal', 'Sistema', ['termux', 'terminal', 'github', 'gitlab', 'git', 'ssh', 'python', 'code', 'dev']),
  translate('Traductor', 'Internet', ['translate', 'traductor', 'deepl']),
  recorder('Grabadora', 'Audio', ['recorder', 'grabadora', 'record']),
  flashlight('Linterna', 'Sistema', ['flashlight', 'linterna', 'torch']),
  assistant('Asistente', 'Sistema', ['assistant', 'gemini', 'chatgpt', 'claude', 'copilot', 'alexa', 'bixby', 'asistente']),
  generic('App', 'Sistema', []);

  const PackGlyph(this.label, this.category, this.keywords);

  /// Cómo se llama en el selector.
  final String label;

  /// En qué grupo sale en el selector.
  final String category;

  /// Con qué palabras se reconoce a qué apps les va (para «Sugerido»).
  final List<String> keywords;

  /// Su nombre guardado (el del enum).
  String get id => name;

  static PackGlyph? byId(Object? id) => PackGlyph.values.where((g) => g.name == id).firstOrNull;
}

/// El dibujo de una pieza del paquete: lo que va a trazo y lo que va relleno, en la cuadrícula de 24.
({Path stroke, Path? fill}) packShape(PackGlyph glyph) {
  final b = GlyphBuilder();
  switch (glyph) {
    case PackGlyph.phone:
      b.p
        ..moveTo(6.5, 3.5)
        ..lineTo(9.5, 3.5)
        ..lineTo(11, 8)
        ..lineTo(9, 9.8)
        ..cubicTo(10, 12.3, 11.7, 14, 14.2, 15)
        ..lineTo(16, 13)
        ..lineTo(20.5, 14.5)
        ..lineTo(20.5, 17.5)
        ..cubicTo(20.5, 19, 19.3, 20.5, 17.5, 20.5)
        ..cubicTo(10.5, 20.5, 3.5, 13.5, 3.5, 6.5)
        ..cubicTo(3.5, 4.7, 5, 3.5, 6.5, 3.5)
        ..close();
    case PackGlyph.messages:
      b.rrect(3, 4, 21, 16, 3);
      b.poly([8, 16, 8, 20.5, 12.5, 16]);
      b.dot(8, 10);
      b.dot(12, 10);
      b.dot(16, 10);
    case PackGlyph.mail:
      b.rrect(2.5, 5, 21.5, 19, 2);
      b.poly([3, 7, 12, 13.5, 21, 7]);
    case PackGlyph.contacts:
      b.rrect(4.5, 3, 20, 21, 2);
      b.circle(12.3, 10, 2.6);
      b.arc(12.3, 18.6, 4.6, 180, 180);
      for (final y in [8.0, 12.0, 16.0]) {
        b.line(2.5, y, 5.5, y);
      }
    case PackGlyph.social:
      b.circle(9, 8.5, 3);
      b.arc(9, 19, 6.5, 180, 180);
      b.circle(17.2, 9.2, 2.4);
      b.arc(17.2, 18.4, 4.2, 200, 160);
    case PackGlyph.videocall:
      b.rrect(2.5, 6.5, 15, 17.5, 2.5);
      b.poly([15, 10.5, 21.5, 7.5, 21.5, 16.5, 15, 13.5]);
      b.circle(8.7, 10.2, 1.6);
      b.arc(8.7, 16, 3, 180, 180);
    case PackGlyph.browser:
      b.circle(12, 12, 9);
      b.oval(7.5, 3, 16.5, 21);
      b.line(3, 12, 21, 12);
      b.line(4.8, 7.5, 19.2, 7.5);
      b.line(4.8, 16.5, 19.2, 16.5);
    case PackGlyph.maps:
      b.p
        ..moveTo(12, 21.5)
        ..cubicTo(8, 16.5, 5.5, 13.5, 5.5, 9.5)
        ..arcToPoint(const Offset(18.5, 9.5), radius: const Radius.circular(6.5))
        ..cubicTo(18.5, 13.5, 16, 16.5, 12, 21.5)
        ..close();
      b.circle(12, 9.5, 2.4);
    case PackGlyph.camera:
      b.rrect(2.5, 7, 21.5, 19.5, 2.5);
      b.poly([8, 7, 9.5, 4.5, 14.5, 4.5, 16, 7]);
      b.circle(12, 13.2, 3.8);
      b.dot(18.5, 10);
    case PackGlyph.photos:
      b.rrect(3, 4, 21, 20, 2.5);
      b.poly([3, 16, 8.5, 10.5, 13, 15, 15.5, 12.5, 21, 17.5]);
      b.circle(16.5, 8.5, 1.7);
    case PackGlyph.streaming:
      b.rrect(3, 5, 21, 9.5, 1.5);
      b.rrect(3, 9.5, 21, 20.5, 2);
      b.line(9, 5, 7, 9.5);
      b.line(14, 5, 12, 9.5);
      b.line(19, 5, 17, 9.5);
      b.poly([10.5, 12.5, 15.5, 15, 10.5, 17.5], close: true);
    case PackGlyph.music:
      b.circle(6.5, 17.5, 2.8);
      b.circle(17.5, 15.5, 2.8);
      b.line(9.3, 17.5, 9.3, 5.5);
      b.line(20.3, 15.5, 20.3, 3.5);
      b.poly([9.3, 5.5, 20.3, 3.5]);
      b.poly([9.3, 9, 20.3, 7]);
    case PackGlyph.podcast:
      b.rrect(9.5, 3, 14.5, 13, 2.5);
      b.arc(12, 11.5, 6.5, 0, 180);
      b.line(12, 18, 12, 21.5);
      b.line(8.5, 21.5, 15.5, 21.5);
    case PackGlyph.games:
      b.rrect(2.5, 7.5, 21.5, 17.5, 5);
      b.line(7, 10.5, 7, 14.5);
      b.line(5, 12.5, 9, 12.5);
      b.dot(16, 11.5, 1.2);
      b.dot(18.8, 13.8, 1.2);
    case PackGlyph.notes:
      b.rrect(5, 3, 19, 21, 2.5);
      b.line(8.5, 8, 15.5, 8);
      b.line(8.5, 12, 15.5, 12);
      b.line(8.5, 16, 12.5, 16);
    case PackGlyph.docs:
      b.poly([5, 2.5, 14, 2.5, 19, 7.5, 19, 21.5, 5, 21.5], close: true);
      b.poly([14, 2.5, 14, 7.5, 19, 7.5]);
      b.line(8, 12, 16, 12);
      b.line(8, 15.5, 16, 15.5);
      b.line(8, 19, 12.5, 19);
    case PackGlyph.files:
      b.poly([2.5, 19, 2.5, 5, 9, 5, 11, 7.5, 21.5, 7.5, 21.5, 19], close: true);
      b.line(2.5, 10.5, 21.5, 10.5);
    case PackGlyph.calendar:
      b.rrect(3, 5, 21, 21, 2);
      b.line(3, 9.5, 21, 9.5);
      b.line(8, 3, 8, 7);
      b.line(16, 3, 16, 7);
      for (final (x, y) in [(7.5, 13.5), (12.0, 13.5), (16.5, 13.5), (7.5, 17.5), (12.0, 17.5)]) {
        b.dot(x, y);
      }
    case PackGlyph.clock:
      b.circle(12, 12, 9);
      b.poly([12, 6.5, 12, 12, 16, 14.5]);
    case PackGlyph.calculator:
      b.rrect(5, 2.5, 19, 21.5, 2.5);
      b.rrect(7.5, 5, 16.5, 9, 1);
      for (final x in [8.8, 12.0, 15.2]) {
        b.dot(x, 13, 1.1);
        b.dot(x, 17.2, 1.1);
      }
    case PackGlyph.weather:
      b.circle(9, 8.5, 3.6);
      for (final a in [180.0, 225.0, 270.0, 315.0]) {
        final r = a * math.pi / 180;
        b.line(9 + 5.3 * math.cos(r), 8.5 + 5.3 * math.sin(r), 9 + 7 * math.cos(r), 8.5 + 7 * math.sin(r));
      }
      b.p
        ..moveTo(5.5, 20)
        ..arcToPoint(const Offset(6.5, 14.4), radius: const Radius.circular(3.3))
        ..arcToPoint(const Offset(16, 12.3), radius: const Radius.circular(5.5))
        ..arcToPoint(const Offset(19, 20), radius: const Radius.circular(4.2))
        ..close();
    case PackGlyph.shopping:
      b.poly([5, 8, 19, 8, 20, 21, 4, 21], close: true);
      b.arc(12, 8.5, 3.7, 180, 180);
    case PackGlyph.bank:
      b.poly([3, 9.5, 12, 4, 21, 9.5], close: true);
      for (final x in [6.5, 10.0, 14.0, 17.5]) {
        b.line(x, 12, x, 17);
      }
      b.line(3, 20, 21, 20);
    case PackGlyph.pay:
      b.rrect(2.5, 5.5, 21.5, 18.5, 2.5);
      b.line(2.5, 10, 21.5, 10);
      b.line(6, 15, 10, 15);
    case PackGlyph.finance:
      b.poly([4, 3.5, 4, 20, 20.5, 20]);
      b.poly([7, 15, 11, 10.5, 14.5, 13.5, 20, 6.5]);
      b.poly([16, 6.5, 20, 6.5, 20, 10.5]);
    case PackGlyph.health:
      b.p
        ..moveTo(12, 20.5)
        ..cubicTo(4, 15, 2.5, 11.5, 2.5, 8.8)
        ..cubicTo(2.5, 6, 4.7, 4.3, 7.2, 4.3)
        ..cubicTo(9.3, 4.3, 11, 5.5, 12, 7.3)
        ..cubicTo(13, 5.5, 14.7, 4.3, 16.8, 4.3)
        ..cubicTo(19.3, 4.3, 21.5, 6, 21.5, 8.8)
        ..cubicTo(21.5, 11.5, 20, 15, 12, 20.5)
        ..close();
      b.poly([5.5, 12, 9, 12, 10.5, 9, 12.5, 15, 14, 12, 18.5, 12]);
    case PackGlyph.fitness:
      b.line(7, 12, 17, 12);
      b.rrect(4, 8, 7, 16, 1);
      b.rrect(17, 8, 20, 16, 1);
      b.line(2.5, 10.5, 2.5, 13.5);
      b.line(21.5, 10.5, 21.5, 13.5);
    case PackGlyph.food:
      for (final x in [5.0, 8.0, 11.0]) {
        b.line(x, 3.5, x, 9);
      }
      b.arc(8, 9, 3, 0, 180);
      b.line(8, 12, 8, 21);
      b.p
        ..moveTo(17, 21)
        ..lineTo(17, 3.5)
        ..cubicTo(20.5, 6, 20.5, 11, 17, 13.5);
    case PackGlyph.travel:
      b.poly([12, 2.5, 13.5, 8, 21, 13, 21, 15, 13.5, 13, 13, 18.5, 15.5, 20.5, 15.5, 21.5, 12, 20.5, 8.5, 21.5, 8.5, 20.5, 11, 18.5, 10.5, 13, 3, 15, 3, 13, 10.5, 8], close: true);
    case PackGlyph.transport:
      b.poly([3.5, 17, 3.5, 12, 6, 12, 8, 7, 16, 7, 18, 12, 20.5, 12, 20.5, 17]);
      b.line(3.5, 17, 5.3, 17);
      b.line(9.7, 17, 14.3, 17);
      b.line(18.7, 17, 20.5, 17);
      b.circle(7.5, 17.5, 2.2);
      b.circle(16.5, 17.5, 2.2);
      b.line(8.8, 12, 15.2, 12);
    case PackGlyph.education:
      b.poly([12, 5, 22, 10, 12, 15, 2, 10], close: true);
      b.poly([6, 12.5, 6, 17, 12, 20, 18, 17, 18, 12.5]);
      b.line(22, 10, 22, 15);
    case PackGlyph.tools:
      // la llave: el mango sale de abajo a la izquierda y la boca de la cabeza queda en el extremo contrario (arriba a la derecha)
      b.line(4.5, 19.5, 13.3, 10.7);
      b.arc(16.5, 7.5, 4.5, 345, 300);
      b.line(18.6, 3.6, 17.4, 6.4);
      b.line(21.4, 6.4, 18.6, 7.6);
    case PackGlyph.smarthome:
      b.poly([3, 11, 12, 3.5, 21, 11]);
      b.poly([5.5, 9.5, 5.5, 20.5, 18.5, 20.5, 18.5, 9.5]);
      b.arc(12, 17.5, 2.5, 225, 90);
      b.arc(12, 17.5, 5, 225, 90);
      b.dot(12, 17.5, 1);
    case PackGlyph.security:
      b.p
        ..moveTo(12, 2.5)
        ..lineTo(20, 5.5)
        ..lineTo(20, 12)
        ..cubicTo(20, 16.5, 16.5, 19.8, 12, 21.5)
        ..cubicTo(7.5, 19.8, 4, 16.5, 4, 12)
        ..lineTo(4, 5.5)
        ..close();
      b.poly([8.5, 12, 11, 14.5, 15.5, 9.5]);
    case PackGlyph.news:
      b.rrect(3, 4, 21, 20, 2);
      b.rrect(6, 7, 12, 13, 0.5);
      b.line(14.5, 8, 18, 8);
      b.line(14.5, 11.5, 18, 11.5);
      b.line(6, 16.5, 18, 16.5);
    case PackGlyph.system:
      b.rrect(6, 6, 18, 18, 1.5);
      b.rrect(9.5, 9.5, 14.5, 14.5, 1);
      for (final k in [9.0, 12.0, 15.0]) {
        b.line(k, 3, k, 6);
        b.line(k, 18, k, 21);
        b.line(3, k, 6, k);
        b.line(18, k, 21, k);
      }
    case PackGlyph.settings:
      const teeth = 8;
      for (var i = 0; i < teeth * 2; i++) {
        final a0 = (i / (teeth * 2)) * 2 * math.pi;
        final a1 = ((i + 1) / (teeth * 2)) * 2 * math.pi;
        final r = i.isEven ? 9.5 : 7.4;
        final x0 = 12 + r * math.cos(a0), y0 = 12 + r * math.sin(a0);
        final x1 = 12 + r * math.cos(a1), y1 = 12 + r * math.sin(a1);
        if (i == 0) b.p.moveTo(x0, y0);
        b.p
          ..lineTo(x0, y0)
          ..lineTo(x1, y1);
      }
      b.p.close();
      b.circle(12, 12, 3.2);
    case PackGlyph.cloud:
      b.p
        ..moveTo(6, 19)
        ..arcToPoint(const Offset(6.8, 11.2), radius: const Radius.circular(4))
        ..arcToPoint(const Offset(17, 9.5), radius: const Radius.circular(6))
        ..arcToPoint(const Offset(18, 19), radius: const Radius.circular(4.8))
        ..close();
    case PackGlyph.store:
      b.rrect(4, 7, 20, 21, 2.5);
      b.arc(12, 7.5, 3.8, 180, 180);
      b.poly([10.5, 11.5, 15.5, 14.5, 10.5, 17.5], close: true);
    case PackGlyph.terminal:
      b.rrect(2.5, 4, 21.5, 20, 2.5);
      b.poly([6.5, 9.5, 10, 12.5, 6.5, 15.5]);
      b.line(12, 16, 17, 16);
    case PackGlyph.translate:
      b.poly([3, 19, 8, 6, 13, 19]);
      b.line(4.8, 15, 11.2, 15);
      b.line(14, 8, 21, 8);
      b.line(17.5, 5.5, 17.5, 8);
      b.poly([15.2, 8, 16.5, 12.5, 19.8, 15.5]);
      b.poly([20.2, 8, 18.5, 13.2, 14.8, 17]);
    case PackGlyph.recorder:
      b.circle(12, 12, 9);
      b.dot(12, 12, 3.8);
    case PackGlyph.flashlight:
      b.poly([8, 3, 16, 3, 15, 8, 9, 8], close: true);
      b.rrect(9, 8, 15, 21, 2);
      b.line(12, 11, 12, 14.5);
    case PackGlyph.assistant:
      b.poly([12, 3, 14, 10, 21, 12, 14, 14, 12, 21, 10, 14, 3, 12, 10, 10], close: true);
      b.dot(19.5, 4.5, 1.2);
    case PackGlyph.generic:
      // cuatro cuadrados: «una app»
      for (final (x, y) in [(4.0, 4.0), (13.5, 4.0), (4.0, 13.5), (13.5, 13.5)]) {
        b.rrect(x, y, x + 6.5, y + 6.5, 1.6);
      }
  }
  return b.build();
}

/// Una pieza del paquete de iconos. Sin [color], el acento.
class HoloPackIcon extends StatelessWidget {
  const HoloPackIcon(this.glyph, {super.key, this.size = 24, this.color, this.stroke = 1.6, this.glow = true});

  final PackGlyph glyph;
  final double size;
  final Color? color;
  final double stroke;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.colors.accent;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: HoloShapePainter(shape: packShape(glyph), color: c, stroke: stroke, glow: glow)),
    );
  }
}
