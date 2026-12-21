/// **Clima**: la ficha del Inicio y su pantalla (ahora, por hora y los próximos días). La ciudad la escribe la persona.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../kyora/data/weatherService.dart';
import '../../kyora/state/weatherController.dart';
import '../state/heraState.dart';
import '../theme/widgets.dart';
import 'shell.dart';

IconData weatherIcon(int code, {bool day = true}) {
  if (code <= 1) return day ? Icons.wb_sunny_rounded : Icons.nightlight_round;
  if (code == 2) return day ? Icons.wb_cloudy_rounded : Icons.nights_stay_rounded;
  if (code == 3) return Icons.cloud_rounded;
  if (code == 45 || code == 48) return Icons.foggy;
  if ((code >= 71 && code <= 77) || code == 85 || code == 86) return Icons.ac_unit_rounded;
  if (code >= 95) return Icons.thunderstorm_rounded;
  if (code >= 51) return Icons.water_drop_rounded;
  return Icons.wb_cloudy_rounded;
}

const _weekdays = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];

String _degrees(double value) => '${value.round()}°';

Future<void> _askCity(BuildContext context, WeatherController weather) async {
  final city = await heraAskText(context, title: 'Tu ciudad', initial: weather.city ?? '', hint: 'Por ejemplo, Puebla');
  if (city != null) await weather.setCity(city);
}

/// Lo que se dice cuando no hay dato que enseñar.
String _problem(HeraState state, WeatherController weather) => switch (weather.status) {
  WeatherStatus.noCity => 'Toca para agregar tu ciudad',
  WeatherStatus.unknownCity => 'No encuentro «${weather.city}». Toca para cambiarla',
  WeatherStatus.offline => 'Sin conexión: todavía no hay datos',
  _ => state.network.online ? 'Consultando…' : 'Sin conexión: todavía no hay datos',
};

/// Las horas que vienen, desde la de la lectura.
List<HourlyForecast> _upcoming(Weather now) {
  final from = now.time ?? DateTime.now();
  final start = DateTime(from.year, from.month, from.day, from.hour);
  return [for (final h in now.hourly) if (!h.time.isBefore(start)) h];
}

String _hour(DateTime time) => '${time.hour.toString().padLeft(2, '0')}:00';

/// La ficha del Inicio: el panel grande, con lo de ahora y las próximas horas.
class WeatherCard extends StatelessWidget {
  const WeatherCard({super.key});

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    final weather = state.weather!;
    return ListenableBuilder(
      listenable: Listenable.merge([weather, state.network]),
      builder: (context, _) {
        final now = weather.weather;
        final hours = now == null ? const <HourlyForecast>[] : _upcoming(now).take(5).toList();
        return HeraCard(
          key: const Key('home-weather'),
          radius: 22,
          padding: const EdgeInsets.all(16),
          onTap: weather.city == null ? () => unawaited(_askCity(context, weather)) : () => heraPush<void>(context, const WeatherScreen(), name: 'weather'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.place_rounded, size: 16, color: Hc.wine),
                  const SizedBox(width: 6),
                  Expanded(child: Text(now == null ? 'Clima' : 'Clima · ${now.city}', maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(13, weight: 800))),
                  Icon(Icons.chevron_right_rounded, size: 18, color: Hc.muted),
                ],
              ),
              const SizedBox(height: 12),
              if (now == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Row(
                    children: [
                      const HeraIconBox(Icons.wb_sunny_rounded, size: 56),
                      const SizedBox(width: 14),
                      Expanded(child: Text(_problem(state, weather), style: hBody(14, color: Hc.muted))),
                    ],
                  ),
                )
              else
                Row(
                  children: [
                    Icon(weatherIcon(now.code), size: 56, color: Hc.wine),
                    const SizedBox(width: 12),
                    Text(_degrees(now.temperature), style: hTitle(46, height: 1.05)),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(weatherLabel(now.code), maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(14, weight: 700)),
                          Text(
                            [if (now.high != null) 'Máx ${_degrees(now.high!)}', if (now.low != null) 'Mín ${_degrees(now.low!)}'].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: hBody(12, color: Hc.muted),
                          ),
                          Text(
                            [if (now.humidity != null) 'Humedad ${now.humidity}%', if (now.wind != null) '${now.wind!.round()} km/h'].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: hBody(12, color: Hc.muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              if (hours.isNotEmpty) ...[
                const SizedBox(height: 12),
                Divider(height: 1, color: Hc.line),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (final h in hours)
                      Expanded(
                        child: Column(
                          children: [
                            Text(_hour(h.time), style: hMono(10)),
                            const SizedBox(height: 4),
                            Icon(weatherIcon(h.code, day: h.isDay), size: 18, color: Hc.wine),
                            const SizedBox(height: 4),
                            Text(_degrees(h.temperature), style: hTitle(13)),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class WeatherScreen extends StatelessWidget {
  const WeatherScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    final weather = state.weather!;
    return ListenableBuilder(
      listenable: Listenable.merge([weather, state.network]),
      builder: (context, _) {
        final now = weather.weather;
        return HeraScaffold(
          header: HeraBackHeader(
            'Clima',
            trailing: HeraRoundButton(
              key: const Key('weather-refresh'),
              icon: Icons.refresh_rounded,
              size: 38,
              tooltip: 'Actualizar',
              onTap: () => unawaited(weather.refresh(force: true)),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              HeraCard(
                key: const Key('weather-city'),
                sand: true,
                onTap: () => unawaited(_askCity(context, weather)),
                child: Row(
                  children: [
                    Icon(Icons.location_city_rounded, color: Hc.wine),
                    const SizedBox(width: 10),
                    Expanded(child: Text(now?.city ?? weather.city ?? 'Elige tu ciudad', maxLines: 1, overflow: TextOverflow.ellipsis, style: hTitle(16))),
                    Icon(Icons.edit_rounded, size: 16, color: Hc.muted),
                  ],
                ),
              ),
              if (weather.stale)
                Padding(padding: const EdgeInsets.only(top: 8), child: Text('Sin conexión: es el dato de la última vez.', style: hBody(12, color: Hc.muted))),
              if (now == null)
                Padding(padding: const EdgeInsets.only(top: 24), child: Text(_problem(state, weather), textAlign: TextAlign.center, style: hBody(14, color: Hc.muted)))
              else
                ..._forecast(now),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _forecast(Weather now) {
    Widget tile(IconData icon, String value, String label) => Expanded(
      child: HeraCard(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Column(
          children: [
            Icon(icon, size: 20, color: Hc.wine),
            const SizedBox(height: 4),
            Text(value, style: hTitle(16)),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(11, color: Hc.muted)),
          ],
        ),
      ),
    );

    final hours = _upcoming(now).take(24).toList();
    final days = now.daily;
    final coldest = days.isEmpty ? 0.0 : days.map((d) => d.low).reduce((a, b) => a < b ? a : b);
    final hottest = days.isEmpty ? 1.0 : days.map((d) => d.high).reduce((a, b) => a > b ? a : b);
    final span = hottest - coldest <= 0 ? 1.0 : hottest - coldest;

    return [
      const SizedBox(height: 10),
      HeraCard(
        padding: const EdgeInsets.all(18),
        radius: 22,
        child: Row(
          children: [
            Icon(weatherIcon(now.code), size: 58, color: Hc.wine),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_degrees(now.temperature), key: const Key('weather-temperature'), style: hTitle(46, height: 1.05)),
                  Text(weatherLabel(now.code), style: hBody(15, weight: 700)),
                  Text(
                    [
                      if (now.feelsLike != null) 'Sensación ${_degrees(now.feelsLike!)}',
                      if (now.high != null) 'Máx ${_degrees(now.high!)}',
                      if (now.low != null) 'Mín ${_degrees(now.low!)}',
                    ].join(' · '),
                    style: hBody(12, color: Hc.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          tile(Icons.water_drop_rounded, now.humidity == null ? '–' : '${now.humidity}%', 'Humedad'),
          const SizedBox(width: 8),
          tile(Icons.air_rounded, now.wind == null ? '–' : '${now.wind!.round()} km/h', 'Viento'),
          const SizedBox(width: 8),
          tile(Icons.wb_sunny_rounded, now.uv == null ? '–' : '${now.uv!.round()}', 'Índice UV'),
        ],
      ),
      if (hours.isNotEmpty) ...[
        const HeraSection('Por hora'),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final h in hours)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: HeraCard(
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                    child: Column(
                      children: [
                        Text(_hour(h.time), style: hMono(11)),
                        const SizedBox(height: 6),
                        Icon(weatherIcon(h.code, day: h.isDay), size: 20, color: Hc.wine),
                        const SizedBox(height: 6),
                        Text(_degrees(h.temperature), style: hTitle(14)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
      if (days.isNotEmpty) ...[
        const HeraSection('Próximos días'),
        HeraList(
          children: [
            for (final (i, d) in days.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    SizedBox(width: 40, child: Text(i == 0 ? 'Hoy' : _weekdays[d.date.weekday - 1], style: hBody(13, weight: 700))),
                    Icon(weatherIcon(d.code), size: 18, color: Hc.wine),
                    SizedBox(width: 42, child: Text(d.rainChance == null ? '' : '${d.rainChance}%', textAlign: TextAlign.right, style: hMono(11))),
                    const SizedBox(width: 10),
                    SizedBox(width: 30, child: Text(_degrees(d.low), textAlign: TextAlign.right, style: hBody(12, color: Hc.muted))),
                    const SizedBox(width: 6),
                    Expanded(child: _Range(from: (d.low - coldest) / span, to: (d.high - coldest) / span)),
                    const SizedBox(width: 6),
                    SizedBox(width: 30, child: Text(_degrees(d.high), style: hBody(12, weight: 700))),
                  ],
                ),
              ),
          ],
        ),
      ],
    ];
  }
}

/// La barra que va del mínimo al máximo del día, sobre lo que abarca la semana.
class _Range extends StatelessWidget {
  const _Range({required this.from, required this.to});

  final double from;
  final double to;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Stack(
      children: [
        Container(height: 6, decoration: ShapeDecoration(color: Hc.sand, shape: const StadiumBorder())),
        Positioned(
          left: box.maxWidth * from,
          width: (box.maxWidth * (to - from)).clamp(6.0, box.maxWidth),
          child: Container(height: 6, decoration: ShapeDecoration(color: Hc.wine, shape: const StadiumBorder())),
        ),
      ],
    ),
  );
}
