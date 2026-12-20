/// **Solo control**: el mando a pantalla completa, sin nada más.
library;

import 'package:flutter/material.dart';

import '../../../KYORA/state/tv_controller.dart';
import '../shell.dart';
import 'tv_widgets.dart';

class TvOnlyScreen extends StatelessWidget {
  const TvOnlyScreen(this.control, {super.key});

  final TvController control;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: control,
    builder: (context, _) => HeraScaffold(
      bottom: false,
      header: HeraBackHeader(control.device.name, trailing: TvPowerButton(control, size: 38)),
      body: LayoutBuilder(
        builder: (context, box) {
          // en pantallas bajas se desliza; en las altas se reparte
          final dpad = (box.maxWidth * 0.66).clamp(180.0, 280.0);
          return SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight - 28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(children: [TvStatusCard(control), TvShortcuts(control)]),
                  Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: TvDpad(control, size: dpad)),
                  Column(children: [TvDials(control), const SizedBox(height: 14), TvMediaRow(control)]),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}
