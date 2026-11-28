import 'dart:async';

import 'package:flutter/material.dart';

import '../data/voice_reader.dart';
import '../state/dock_controller.dart';
import '../state/voice_controller.dart';
import '../theme.dart';
import '../voice/voice_commands.dart';
import 'hud/hud_button.dart';
import 'hud/hud_frame.dart';
import 'hud/hud_meters.dart';
import 'hud/hud_tokens.dart';
import 'settings_rows.dart';
import 'widgets/pixel_glyph.dart';

/// Lo de dentro de la ficha «Voz» (KyraAdmin; ronda 18, **todo lo que puede hacer el asistente**), en cinco bloques:
///
/// 1. **Escuchar «Kyra»** (se dice «Kira» o «Quira»): encenderla, solo con la pantalla encendida, lo exigente que es, el pitido y el permiso
///    de abrirse sola.
/// 2. **Comandos**: qué se puede pedir (apps, web, búsquedas, funciones de Kyra, agenda, música, teléfono, hora y agenda), con ejemplos; el
///    buscador; si confirma antes de crear o cambiar algo, y si contesta en voz alta.
/// 3. **Avisos**: leerlos en voz alta (con la pantalla apagada o siempre; de las apps elegidas o de todas), los recordatorios de Kyra,
///    **pausar lo que suena mientras habla**, el acceso a notificaciones, probar y las apps que se leen.
/// 4. **Batería**: avisar al bajar de un nivel y al llegar al máximo de carga elegido mientras se carga, decirlo en voz y avisar al conectar.
/// 5. **Cómo suena**: el motor, la voz, la velocidad y el tono.
///
/// Al volver de los ajustes de Android se vuelve a mirar todo.
class VoiceRows extends StatefulWidget {
  const VoiceRows({super.key, required this.voice, this.dock});

  final VoiceController voice;

  /// Las apps del teléfono (las del disco de Inicio). Sin esto solo sale el chat de Kyra.
  final DockController? dock;

  @override
  State<VoiceRows> createState() => _VoiceRowsState();
}

class _VoiceRowsState extends State<VoiceRows> with WidgetsBindingObserver {
  String _query = '';

  /// La lista de voces abierta.
  bool _picking = false;

  /// **Escuchar «Kyra»**: el interruptor (la primera vez descarga el modelo), solo con la pantalla encendida y el permiso de abrirse sola.
  List<Widget> _wake(BuildContext context, VoiceController voice) {
    final c = context.colors;
    final w = voice.wake;
    return [
      _header(context, 'ESCUCHAR «KYRA»'),
      SettingsRow(
        key: const Key('wake-enabled'),
        icon: Icons.hearing_rounded,
        title: 'Responder a «Kyra»',
        subtitle: voice.downloading
            ? 'Descargando el modelo de voz (unos 40 MB, una sola vez)…'
            : voice.downloadFailed
                ? 'No se pudo descargar el modelo. Revisa la conexión e inténtalo otra vez.'
                : 'Di «Kira» (o «Quira») y Kyra te escucha. Funciona sin internet, pero gasta algo más de batería.',
        subtitleColor: voice.downloadFailed ? c.warn : null,
        trailing: voice.downloading
            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2))
            : Switch(value: w.enabled, onChanged: (v) => unawaited(voice.setWake(v))),
        onTap: voice.downloading ? null : () => unawaited(voice.setWake(!w.enabled)),
      ),
      if (w.enabled) ...[
        Divider(height: 1, color: c.edge),
        SettingsRow(
          key: const Key('wake-screen-only'),
          icon: Icons.screen_lock_portrait_outlined,
          title: 'Solo con la pantalla encendida',
          subtitle: 'Con la pantalla apagada no escucha: ahorra batería.',
          trailing: Switch(value: w.screenOnly, onChanged: (v) => unawaited(voice.setWakeScreenOnly(v))),
          onTap: () => unawaited(voice.setWakeScreenOnly(!w.screenOnly)),
        ),
        Divider(height: 1, color: c.edge),
        SettingsRow(
          key: const Key('wake-overlay'),
          icon: w.overlay ? Icons.verified_user_outlined : Icons.open_in_new_rounded,
          title: w.overlay ? 'Puede abrirse sola: concedido' : 'Dejar que Kyra se abra sola',
          subtitle: w.overlay
              ? 'Al oír su nombre, Kyra aparece aunque estés en otra app.'
              : 'Android lo pide para que Kyra aparezca al oír su nombre estando en otra app. Busca «Mostrar sobre otras apps».',
          subtitleColor: w.overlay ? c.accent : c.warn,
          trailing: LcdIcon(Icons.chevron_right, color: c.dim),
          onTap: () => unawaited(voice.openOverlaySettings()),
        ),
        const SizedBox(height: 10),
        Text('QUÉ TAN FÁCIL DESPIERTA', style: Hud.mono(color: c.dim, spacing: 1.6)),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final (i, label) in const [(0, 'Estricta'), (1, 'Normal'), (2, 'Sensible')]) ...[
              Expanded(
                child: HudButton(
                  key: Key('wake-sensitivity-$i'),
                  label: label,
                  state: voice.assist.wakeSensitivity == i ? HudButtonState.active : HudButtonState.normal,
                  onTap: () => unawaited(voice.setAssist(voice.assist.copyWith(wakeSensitivity: i))),
                ),
              ),
              if (i < 2) const SizedBox(width: 8),
            ],
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            switch (voice.assist.wakeSensitivity) {
              0 => 'Solo si dices su nombre solo («Kira»). Casi no se equivoca.',
              2 => 'Despierta en cuanto oye algo parecido. Más rápida, pero se equivoca más.',
              _ => 'Despierta al oír su nombre en lo que dices.',
            },
            style: TextStyle(fontFamily: bodyFont, color: c.dim, fontSize: 15),
          ),
        ),
        _toggle(
          context,
          key: const Key('wake-beep'),
          icon: Icons.notifications_active_outlined,
          title: 'Pitido al oír su nombre',
          subtitle: 'Para saber que ya te escucha.',
          value: voice.assist.wakeBeep,
          onChanged: (v) => unawaited(voice.setAssist(voice.assist.copyWith(wakeBeep: v))),
        ),
      ],
    ];
  }


  /// **Cómo suena**: el motor (si hay más de uno), la voz (una lista que se abre, cada una con su botón para escucharla), la velocidad, el
  /// tono y la descarga de más voces.
  List<Widget> _sound(BuildContext context, VoiceController voice) {
    final c = context.colors;
    final current = voice.voices.indexWhere((v) => v.name == voice.voice);
    final engineLabel = [
      for (final e in voice.engines)
        if (e.name == (voice.engine ?? voice.systemEngine)) e.label,
    ].firstOrNull;
    final kyra = voice.engine == kyraVoiceEngine;
    return [
      _header(context, 'CÓMO SUENA'),
      if (voice.engines.length > 1) ...[
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final e in voice.engines)
              ChoiceChip(
                key: Key('voice-engine-${e.name}'),
                label: Text(e.label),
                selected: e.name == (voice.engine ?? voice.systemEngine),
                onSelected: (_) => unawaited(voice.selectEngine(e.name == voice.systemEngine ? null : e.name)),
              ),
          ],
        ),
      ],
      if (kyra)
        const SettingsRow(
          key: Key('voice-kyra'),
          icon: Icons.graphic_eq_rounded,
          title: 'Voz de Kyra',
          subtitle: 'La voz grabada para Kyra. Funciona sin internet, en el teléfono.',
        )
      else
        SettingsRow(
          key: const Key('voice-pick'),
          icon: Icons.graphic_eq_rounded,
          title: 'Voz',
          subtitle: current < 0
              ? 'La de siempre del teléfono${engineLabel == null ? '' : ' ($engineLabel)'}. Elige otra: las «naturales» suenan más humanas.'
              : VoiceController.describe(voice.voices[current], current),
          trailing: LcdIcon(_picking ? Icons.expand_less : Icons.expand_more, color: c.dim),
          onTap: () => setState(() => _picking = !_picking),
        ),
      if (_picking && !kyra) ...[
        _VoiceTile(
          key: const Key('voice-option-default'),
          title: 'La de siempre del teléfono',
          selected: current < 0,
          onTap: () => unawaited(voice.selectVoice(null)),
        ),
        if (voice.voices.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text('No hay voces en español en este motor. Descárgalas abajo.', style: TextStyle(color: c.warn)),
          ),
        for (var i = 0; i < voice.voices.length; i++)
          _VoiceTile(
            key: Key('voice-option-${voice.voices[i].name}'),
            title: VoiceController.describe(voice.voices[i], i),
            subtitle: voice.voices[i].name,
            selected: i == current,
            onTap: () => unawaited(voice.selectVoice(voice.voices[i].name)),
            onPreview: () => unawaited(voice.preview(voice.voices[i].name)),
            previewKey: Key('voice-preview-${voice.voices[i].name}'),
          ),
      ],
      _ToneSlider(
        key: const Key('voice-rate'),
        label: 'Velocidad',
        value: voice.rate,
        min: VoiceConfig.minRate,
        max: VoiceConfig.maxRate,
        onChanged: voice.setRate,
        onChangeEnd: (_) => unawaited(voice.commit()),
      ),
      if (!kyra) ...[
        _ToneSlider(
          key: const Key('voice-pitch'),
          label: 'Tono',
          value: voice.pitch,
          min: VoiceConfig.minPitch,
          max: VoiceConfig.maxPitch,
          onChanged: voice.setPitch,
          onChangeEnd: (_) => unawaited(voice.commit()),
        ),
        SettingsRow(
          key: const Key('voice-install'),
          icon: Icons.download_outlined,
          title: 'Descargar más voces',
          subtitle: 'Abre las voces del motor: las de alta calidad en español suelen descargarse aparte.',
          trailing: LcdIcon(Icons.chevron_right, color: c.dim),
          onTap: () => unawaited(voice.installVoices()),
        ),
      ],
    ];
  }

  /// El título de un bloque, como los de la referencia: mayúsculas delgadas y separadas, del acento.
  Widget _header(BuildContext context, String text, {Key? key}) => Padding(
    key: key,
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Row(
      children: [
        Text(text, style: Hud.title(context, size: 15)),
        const SizedBox(width: 10),
        Expanded(child: Container(height: 1, color: Hud.line)),
      ],
    ),
  );

  Widget _toggle(BuildContext context, {required Key key, required IconData icon, required String title, String? subtitle, required bool value, required ValueChanged<bool> onChanged}) => SettingsRow(
    key: key,
    icon: icon,
    title: title,
    subtitle: subtitle,
    trailing: Switch(value: value, onChanged: onChanged),
    onTap: () => onChanged(!value),
  );

  /// **Comandos**: lo que se puede pedir, cada cosa con su interruptor y ejemplos, y cómo contesta.
  List<Widget> _commands(BuildContext context, VoiceCommands commands) {
    final c = context.colors;
    return [
      _header(context, 'COMANDOS', key: const Key('voice-commands')),
      Text('Mantén dos dedos quietos sobre la pantalla o di «Kira» y pide lo que necesites.', style: TextStyle(fontFamily: bodyFont, color: c.dim, fontSize: 15)),
      const SizedBox(height: 6),
      for (final skill in VoiceSkill.values)
        _toggle(
          context,
          key: Key('voice-skill-${skill.name}'),
          icon: switch (skill) {
            VoiceSkill.apps => Icons.apps_rounded,
            VoiceSkill.web => Icons.public_rounded,
            VoiceSkill.search => Icons.search_rounded,
            VoiceSkill.sections => Icons.dashboard_outlined,
            VoiceSkill.agenda => Icons.event_note_outlined,
            VoiceSkill.music => Icons.music_note_outlined,
            VoiceSkill.system => Icons.phone_android_rounded,
            VoiceSkill.info => Icons.schedule_rounded,
          },
          title: skill.label,
          subtitle: skill.examples.join('  ·  '),
          value: commands.allows(skill),
          onChanged: (v) => unawaited(commands.setSkill(skill, v)),
        ),
      const SizedBox(height: 10),
      Text('BUSCAR CON', style: Hud.mono(color: c.dim, spacing: 1.6)),
      const SizedBox(height: 6),
      Row(
        children: [
          for (final e in SearchEngine.values) ...[
            Expanded(
              child: HudButton(
                key: Key('voice-engine-search-${e.name}'),
                label: e.label,
                state: commands.engine == e ? HudButtonState.active : HudButtonState.normal,
                onTap: () => unawaited(commands.setEngine(e)),
              ),
            ),
            if (e != SearchEngine.values.last) const SizedBox(width: 8),
          ],
        ],
      ),
      const SizedBox(height: 6),
      _toggle(
        context,
        key: const Key('voice-confirm'),
        icon: Icons.fact_check_outlined,
        title: 'Preguntar antes de crear o cambiar',
        subtitle: 'Kyra lo repite y espera tu «sí». Borrar siempre se pregunta.',
        value: commands.confirm,
        onChanged: (v) => unawaited(commands.setConfirm(v)),
      ),
      _toggle(
        context,
        key: const Key('voice-spoken'),
        icon: Icons.campaign_outlined,
        title: 'Contestar en voz alta',
        subtitle: 'Si no, la respuesta solo se ve en la pantalla.',
        value: commands.spoken,
        onChanged: (v) => unawaited(commands.setSpoken(v)),
      ),
    ];
  }

  /// **Batería**: el aviso de batería baja y el de máximo de carga, con su nivel.
  List<Widget> _battery(BuildContext context, VoiceController voice) {
    final c = context.colors;
    final a = voice.assist;
    return [
      _header(context, 'BATERÍA', key: const Key('voice-battery')),
      if (a.level >= 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Text('${a.level}', style: Hud.number(size: 40, color: c.ink)),
              Text(' %', style: Hud.mono(color: c.dim)),
              const SizedBox(width: 12),
              if (a.charging) const HudTag('CARGANDO'),
              const SizedBox(width: 12),
              Expanded(child: HudBar(value: a.level / 100, mark: a.batteryFullOn ? a.batteryFull / 100 : null)),
            ],
          ),
        ),
      _toggle(
        context,
        key: const Key('battery-low-on'),
        icon: Icons.battery_alert_rounded,
        title: 'Avisar con batería baja',
        subtitle: 'Cuando baje del nivel sin estar cargando.',
        value: a.batteryLowOn,
        onChanged: (v) => unawaited(voice.setAssist(a.copyWith(batteryLowOn: v))),
      ),
      if (a.batteryLowOn)
        HudSlider(
          key: const Key('battery-low'),
          label: 'Batería baja',
          value: a.batteryLow.toDouble(),
          min: AssistConfig.minLow.toDouble(),
          max: AssistConfig.maxLow.toDouble(),
          format: (v) => '${v.round()} %',
          onChanged: (v) => unawaited(voice.setAssist(voice.assist.copyWith(batteryLow: v.round()), save: false)),
          onChangeEnd: (v) => unawaited(voice.setAssist(voice.assist.copyWith(batteryLow: v.round()))),
        ),
      _toggle(
        context,
        key: const Key('battery-full-on'),
        icon: Icons.battery_charging_full_rounded,
        title: 'Avisar al llegar a la carga máxima',
        subtitle: 'Mientras se carga: para desconectarlo a tiempo y cuidar la batería.',
        value: a.batteryFullOn,
        onChanged: (v) => unawaited(voice.setAssist(a.copyWith(batteryFullOn: v))),
      ),
      if (a.batteryFullOn)
        HudSlider(
          key: const Key('battery-full'),
          label: 'Carga máxima',
          value: a.batteryFull.toDouble(),
          min: AssistConfig.minFull.toDouble(),
          max: AssistConfig.maxFull.toDouble(),
          format: (v) => '${v.round()} %',
          onChanged: (v) => unawaited(voice.setAssist(voice.assist.copyWith(batteryFull: v.round()), save: false)),
          onChangeEnd: (v) => unawaited(voice.setAssist(voice.assist.copyWith(batteryFull: v.round()))),
        ),
      _toggle(
        context,
        key: const Key('battery-speak'),
        icon: Icons.record_voice_over_outlined,
        title: 'Decir los avisos en voz alta',
        subtitle: 'Además de la notificación.',
        value: a.batterySpeak,
        onChanged: (v) => unawaited(voice.setAssist(a.copyWith(batterySpeak: v))),
      ),
      _toggle(
        context,
        key: const Key('battery-plug'),
        icon: Icons.power_outlined,
        title: 'Avisar al conectar y desconectar',
        subtitle: '«Cargando. Batería al 45 %».',
        value: a.batteryPlug,
        onChanged: (v) => unawaited(voice.setAssist(a.copyWith(batteryPlug: v))),
      ),
      SettingsRow(key: const Key('battery-test'), icon: Icons.volume_up_outlined, title: 'Probar', subtitle: 'Dice cuánta batería queda.', onTap: () => unawaited(voice.testBattery())),
    ];
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(widget.voice.refresh());
    final dock = widget.dock;
    if (dock != null && !dock.loaded) unawaited(dock.refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(widget.voice.refresh()); // al volver de dar el permiso
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final voice = widget.voice;
    return ListenableBuilder(
      // también a los comandos: son otro notificador y, si no, sus interruptores cambiaban lo guardado pero no se movían en pantalla
      listenable: Listenable.merge([voice, voice.commands, ?widget.dock]),
      builder: (context, _) {
        final q = _query.trim().toLowerCase();
        final apps = [for (final a in widget.dock?.alphabetical ?? const []) if (q.isEmpty || a.label.toLowerCase().contains(q)) a];
        final a = voice.assist;
        final rest = <Widget>[
            if (voice.wake.available) ..._wake(context, voice),
            ..._commands(context, voice.commands),
            _header(context, 'AVISOS'),
            SettingsRow(
              key: const Key('voice-enabled'),
              icon: Icons.record_voice_over_outlined,
              title: 'Leer mensajes en voz alta',
              subtitle: a.readAlways
                  ? 'Kyra dice quién te escribió, desde qué app y qué dice, también con la pantalla encendida.'
                  : 'Con la pantalla apagada, Kyra dice quién te escribió, desde qué app y qué dice. Al encender la pantalla se calla.',
              trailing: Switch(value: voice.enabled, onChanged: (v) => unawaited(voice.setEnabled(v))),
              onTap: () => unawaited(voice.setEnabled(!voice.enabled)),
            ),
            Divider(height: 1, color: c.edge),
            SettingsRow(
              key: const Key('voice-access'),
              icon: voice.granted == true ? Icons.verified_user_outlined : Icons.notifications_off_outlined,
              title: voice.granted == true ? 'Acceso a notificaciones: concedido' : 'Dar acceso a notificaciones',
              subtitle: voice.granted == true ? 'Kyra puede leer los avisos que lleguen.' : 'Android lo pide para poder leer los avisos. Busca «Voz de Kyra» y actívalo.',
              subtitleColor: voice.granted == true ? c.accent : c.warn,
              trailing: LcdIcon(Icons.chevron_right, color: c.dim),
              onTap: () => unawaited(voice.openAccessSettings()),
            ),
            _toggle(
              context,
              key: const Key('voice-read-always'),
              icon: Icons.screenshot_monitor_outlined,
              title: 'Leer también con la pantalla encendida',
              subtitle: 'Si no, solo con la pantalla apagada.',
              value: a.readAlways,
              onChanged: (v) => unawaited(voice.setAssist(a.copyWith(readAlways: v))),
            ),
            _toggle(
              context,
              key: const Key('voice-read-all'),
              icon: Icons.select_all_rounded,
              title: 'Leer los avisos de todas las apps',
              subtitle: 'Si no, solo los de las apps que marques abajo.',
              value: a.readAllApps,
              onChanged: (v) => unawaited(voice.setAssist(a.copyWith(readAllApps: v))),
            ),
            _toggle(
              context,
              key: const Key('voice-read-reminders'),
              icon: Icons.alarm_rounded,
              title: 'Leer mis recordatorios',
              subtitle: 'Cuando llegue un recordatorio o un hábito de Kyra, lo dice.',
              value: a.readReminders,
              onChanged: (v) => unawaited(voice.setAssist(a.copyWith(readReminders: v))),
            ),
            _toggle(
              context,
              key: const Key('voice-pause-audio'),
              icon: Icons.pause_circle_outline_rounded,
              title: 'Pausar lo que suena mientras habla',
              subtitle: 'La música o el video se pausan para escuchar bien a Kyra y siguen al terminar.',
              value: a.pauseAudio,
              onChanged: (v) => unawaited(voice.setAssist(a.copyWith(pauseAudio: v))),
            ),
            Divider(height: 1, color: c.edge),
            SettingsRow(key: const Key('voice-test'), icon: Icons.volume_up_outlined, title: 'Probar voz', subtitle: 'Dice un mensaje de ejemplo.', onTap: () => unawaited(voice.test())),
            ..._battery(context, voice),
            ..._sound(context, voice),
            _header(context, 'APPS QUE SE LEEN'),
            CheckboxListTile(
              key: const Key('voice-app-kyra'),
              contentPadding: EdgeInsets.zero,
              value: voice.reads(kyraChatPackage),
              onChanged: (_) => unawaited(voice.toggle(kyraChatPackage)),
              secondary: LcdIcon(Icons.forum_outlined, color: c.accent),
              title: Text('Chat de Kyra', style: TextStyle(color: c.ink)),
              subtitle: Text('Los mensajes privados de Kyra', style: TextStyle(color: c.dim)),
            ),
            if (widget.dock != null) ...[
              TextField(
                key: const Key('voice-search'),
                onChanged: (v) => setState(() => _query = v),
                decoration: const InputDecoration(hintText: 'Buscar app', prefixIcon: Icon(Icons.search_rounded)),
              ),
              const SizedBox(height: 6),
              if (!widget.dock!.loaded) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(strokeWidth: 2.4))),
              for (final app in apps)
                CheckboxListTile(
                  key: Key('voice-app-${app.package}'),
                  contentPadding: EdgeInsets.zero,
                  value: voice.reads(app.package),
                  onChanged: (_) => unawaited(voice.toggle(app.package)),
                  secondary: Image.memory(app.icon, width: 32, height: 32, gaplessPlayback: true),
                  title: Text(app.label, style: TextStyle(color: c.ink)),
                ),
            ],
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _master(context, voice),
            // apagada, todo lo demás se ve atenuado y no responde (lo elegido se conserva)
            IgnorePointer(
              key: const Key('voice-body'),
              ignoring: !voice.active,
              child: Opacity(opacity: voice.active ? 1 : 0.38, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rest)),
            ),
          ],
        );
      },
    );
  }

  /// **El botón general** (arriba de todo): enciende o apaga la voz de Kyra entera.
  Widget _master(BuildContext context, VoiceController voice) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: HudFrame(
        key: const Key('voice-master'),
        active: voice.active,
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
        child: SettingsRow(
          key: const Key('voice-master-row'),
          icon: Icons.power_settings_new_rounded,
          title: 'Comandos de voz de Kyra',
          subtitle: voice.active
              ? 'Encendidos: Kyra escucha «Kira», hace lo que le pidas, lee tus avisos y vigila la batería, según lo que elijas abajo.'
              : 'Apagados: Kyra no hace nada de voz. Lo que elegiste abajo se conserva.',
          subtitleColor: voice.active ? c.accent : c.dim,
          trailing: Switch(value: voice.active, onChanged: (v) => unawaited(voice.setActive(v))),
          onTap: () => unawaited(voice.setActive(!voice.active)),
        ),
      ),
    );
  }
}

/// Una voz de la lista: marcada si es la elegida, con un botón para escucharla sin elegirla.
class _VoiceTile extends StatelessWidget {
  const _VoiceTile({super.key, required this.title, this.subtitle, required this.selected, required this.onTap, this.onPreview, this.previewKey});

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onPreview;
  final Key? previewKey;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 8),
      dense: true,
      onTap: onTap,
      leading: LcdIcon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: selected ? c.accent : c.dim),
      title: Text(title, style: TextStyle(color: selected ? c.accent : c.ink)),
      subtitle: subtitle == null ? null : Text(subtitle!, style: TextStyle(color: c.dim, fontSize: 11)),
      trailing: onPreview == null
          ? null
          : IconButton(key: previewKey, tooltip: 'Escuchar', icon: LcdIcon(Icons.play_arrow_rounded, color: c.accent), onPressed: onPreview),
    );
  }
}

/// Un deslizador de la voz (velocidad o tono) con su valor: se oye al soltarlo.
class _ToneSlider extends StatelessWidget {
  const _ToneSlider({super.key, required this.label, required this.value, required this.min, required this.max, required this.onChanged, required this.onChangeEnd});

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      children: [
        SizedBox(width: 84, child: Text(label, style: TextStyle(color: c.ink))),
        Expanded(
          child: Slider(value: value.clamp(min, max), min: min, max: max, divisions: ((max - min) * 20).round(), onChanged: onChanged, onChangeEnd: onChangeEnd),
        ),
        SizedBox(width: 44, child: Text('${value.toStringAsFixed(2)}×', textAlign: TextAlign.end, style: TextStyle(fontFamily: monoFont, fontSize: 12, color: c.dim))),
      ],
    );
  }
}
