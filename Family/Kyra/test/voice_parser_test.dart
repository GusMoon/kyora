import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/util/agenda.dart' show AgendaKind;
import 'package:kyora_chat/voice/spanish_time.dart';
import 'package:kyora_chat/voice/voice_intent.dart';

void main() {
  // martes 24 de noviembre de 2026, 10:00
  final now = DateTime(2026, 11, 24, 10);
  final today = DateTime(2026, 11, 24);

  group('fechas y horas habladas', () {
    DateTime at(String text, {int def = 9 * 60}) => parseSpokenWhen(text, now).resolve(now, defaultMinutes: def);

    test('mañana, pasado mañana, hoy', () {
      expect(at('manana a las 9'), DateTime(2026, 11, 25, 9));
      expect(at('pasado manana a las 5 de la tarde'), DateTime(2026, 11, 26, 17));
      expect(at('hoy a las 18 30'), DateTime(2026, 11, 24, 18, 30));
      expect(at('manana en la manana'), DateTime(2026, 11, 25, 9));
      expect(at('manana en la noche'), DateTime(2026, 11, 25, 20));
    });

    test('«de la mañana» no es «mañana»', () {
      final w = parseSpokenWhen('a las 7 de la manana', now);
      expect(w.day, isNull);
      expect(w.minutes, 7 * 60);
      // ya pasaron las 7 de hoy: mañana
      expect(w.resolve(now), DateTime(2026, 11, 25, 7));
    });

    test('una hora sin «de la tarde» es la próxima que llegue', () {
      expect(at('a las 9'), DateTime(2026, 11, 24, 21)); // las 9 de la mañana ya pasaron
      expect(at('a las 11'), DateTime(2026, 11, 24, 11));
      expect(at('manana a las 5'), DateTime(2026, 11, 25, 17)); // otro día, muy temprano: de tarde
      expect(at('manana a las 8'), DateTime(2026, 11, 25, 8));
    });

    test('y media, y cuarto, menos cuarto, la una, mediodía', () {
      expect(at('manana a las 4 y media de la tarde'), DateTime(2026, 11, 25, 16, 30));
      expect(at('manana a las 10 y cuarto'), DateTime(2026, 11, 25, 10, 15));
      expect(at('manana a las 6 menos cuarto de la tarde'), DateTime(2026, 11, 25, 17, 45));
      expect(at('manana a la una'), DateTime(2026, 11, 25, 13));
      expect(at('manana al mediodia'), DateTime(2026, 11, 25, 12));
      expect(at('manana a las cinco de la tarde'), DateTime(2026, 11, 25, 17));
    });

    test('días de la semana y fechas', () {
      expect(parseSpokenWhen('el viernes', now).day, DateTime(2026, 11, 27));
      expect(parseSpokenWhen('el martes', now).day, DateTime(2026, 12, 1)); // hoy es martes: el que viene
      expect(parseSpokenWhen('el 3 de diciembre', now).day, DateTime(2026, 12, 3));
      expect(parseSpokenWhen('el 2 de enero', now).day, DateTime(2027, 1, 2));
      expect(parseSpokenWhen('el dia 30', now).day, DateTime(2026, 11, 30));
    });

    test('en un rato', () {
      expect(at('en 20 minutos'), now.add(const Duration(minutes: 20)));
      expect(at('dentro de 2 horas'), now.add(const Duration(hours: 2)));
      expect(at('en media hora'), now.add(const Duration(minutes: 30)));
    });

    test('lo que queda es el título', () {
      expect(parseSpokenWhen('pagar la luz manana a las 9', now).rest, 'pagar la luz');
      expect(parseSpokenWhen('el viernes a las 5 dentista', now).rest, 'dentista');
      expect(parseSpokenWhen('llamar a mama en 20 minutos', now).rest, 'llamar a mama');
      expect(parseSpokenWhen('sacar la basura', now).isEmpty, isTrue);
      expect(today.day, 24);
    });
  });

  group('lo que se pide', () {
    VoiceIntent p(String s) => parseCommand(s, now);

    test('el nombre de Kyra delante no cuenta', () {
      expect(stripWake('Oye Kira, abre WhatsApp por favor'), 'abre whatsapp');
      expect(stripWake('Quira pausa'), 'pausa');
      expect(stripWake('Kyra'), '');
    });

    test('abrir apps, funciones y páginas', () {
      expect((p('abre WhatsApp') as OpenTarget).target, 'whatsapp');
      expect((p('ábreme la aplicación de Spotify') as OpenTarget).target, 'spotify');
      expect((p('abre finanzas') as OpenTarget).target, 'finanzas');
      expect((p('abre la configuración de voz') as OpenTarget).target, 'configuracion de voz');
      final web = p('abre youtube punto com') as OpenWeb;
      expect(web.url.toString(), 'https://youtube.com');
      expect((p('abre google.com.mx') as OpenWeb).url.toString(), 'https://google.com.mx');
      expect((p('abre la página de amazon') as OpenWeb).url.host, 'www.amazon.com');
    });

    test('buscar', () {
      final a = p('busca recetas de pozole') as WebSearch;
      expect(a.query, 'recetas de pozole');
      expect(a.site, isNull);
      final b = p('busca en YouTube música para estudiar') as WebSearch;
      expect(b.site, SearchSite.youtube);
      expect(b.query, 'musica para estudiar');
      final c = p('busca tacos cerca de mí en maps') as WebSearch;
      expect(c.site, SearchSite.maps);
      expect((p('busca la app de mapas') as FindApp).query, 'mapas');
      expect((p('busca en internet el clima en Mérida') as WebSearch).query, 'el clima en merida');
    });

    test('crear en la agenda', () {
      final r = p('Kira, recuérdame mañana a las 9 pagar la luz') as CreateItem;
      expect(r.kind, AgendaKind.reminder);
      expect(r.title, 'pagar la luz');
      expect(r.when.resolve(now), DateTime(2026, 11, 25, 9));
      final r2 = p('recuérdame que tengo que llamar a mamá en 20 minutos') as CreateItem;
      expect(r2.title, 'tengo que llamar a mama');
      final e = p('agenda el viernes a las 5 dentista') as CreateItem;
      expect(e.kind, AgendaKind.event);
      expect(e.title, 'dentista');
      expect(e.when.resolve(now), DateTime(2026, 11, 27, 17));
      final e2 = p('anota en el calendario junta con Pedro el 3 de diciembre a las 10') as CreateItem;
      expect(e2.kind, AgendaKind.event);
      expect(e2.title, 'junta con pedro');
      final t = p('crea una tarea de comprar pilas') as CreateItem;
      expect(t.kind, AgendaKind.task);
      expect(t.title, 'comprar pilas');
      expect(t.when.isEmpty, isTrue);
      final h = p('nuevo hábito de leer 20 minutos') as CreateItem;
      expect(h.kind, AgendaKind.habit);
    });

    test('editar la agenda', () {
      final m = p('mueve dentista al lunes') as MoveItem;
      expect(m.target, 'dentista');
      expect(m.when.day, DateTime(2026, 11, 30));
      final m2 = p('cambia la tarea de comprar pilas para mañana a las 6 de la tarde') as MoveItem;
      expect(m2.kind, AgendaKind.task);
      expect(m2.target, 'comprar pilas');
      final d = p('marca pagar la luz como hecha') as CompleteItem;
      expect(d.target, 'pagar la luz');
      expect((p('ya hice la tarea de comprar pilas') as CompleteItem).kind, AgendaKind.task);
      final x = p('borra el recordatorio de pagar la luz') as DeleteItem;
      expect(x.kind, AgendaKind.reminder);
      expect(x.target, 'pagar la luz');
      expect((p('cancela la cita del dentista') as DeleteItem).target, 'dentista');
    });

    test('preguntar', () {
      expect(p('¿Qué hora es?'), isA<QueryTime>());
      expect((p('qué día es hoy') as QueryTime).date, isTrue);
      expect((p('¿qué tengo mañana?') as QueryAgenda).when.day, DateTime(2026, 11, 25));
      expect((p('qué tengo hoy') as QueryAgenda).when.day, today);
      expect(p('¿cuánta batería tengo?'), isA<QueryBattery>());
      expect(p('recuérdame cargar la batería a las 8 de la noche'), isA<CreateItem>());
      expect(p('cambia la hora de dentista a las 5'), isA<MoveItem>());
    });

    test('música', () {
      expect((p('pausa') as MusicControl).action, MusicAction.pause);
      expect((p('quita la música') as MusicControl).action, MusicAction.pause);
      expect((p('siguiente canción') as MusicControl).action, MusicAction.next);
      expect((p('la anterior') as MusicControl).action, MusicAction.previous);
      expect((p('continúa') as MusicControl).action, MusicAction.resume);
      expect((p('modo aleatorio') as MusicControl).action, MusicAction.shuffle);
      expect((p('pon música') as PlayMusic).query, '');
      expect((p('reproduce Soda Stereo') as PlayMusic).query, 'soda stereo');
      expect((p('pon la canción de luz de día') as PlayMusic).query, 'luz de dia');
      expect((p('quiero escuchar Café Tacvba') as PlayMusic).query, 'cafe tacvba');
    });

    test('el teléfono', () {
      expect((p('apaga la pantalla') as SystemAction).kind, SystemKind.lock);
      expect((p('abre el wifi') as SystemAction).kind, SystemKind.wifi);
      expect((p('bluetooth') as SystemAction).kind, SystemKind.bluetooth);
    });

    test('cancelar y lo que no se entiende', () {
      expect(p('nada'), isA<Cancel>());
      expect(p('cancela'), isA<Cancel>());
      expect((p('WhatsApp') as Unknown).text, 'whatsapp');
      expect((p('') as Unknown).text, '');
    });
  });
}
