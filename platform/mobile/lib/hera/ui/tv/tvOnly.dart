/// **Solo control**: el mando a pantalla completa, sin nada más.
library;

import 'package:flutter/material.dart';

import '../../../kyora/state/tvController.dart';
import '../shell.dart';
import 'tvWidgets.dart';

class TvOnlyScreen extends StatelessWidget {
  const TvOnlyScreen(this.control, {super.key});

  final TvController control;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: control,
    builder: (context, _) => HeraScaffold(
      bottom: false,
      header: HeraBackHeader(tvLabel(control.device), caption: tvOriginal(control.device), trailing: TvPowerButton(control, size: 38)),
      body: LayoutBuilder(
        builder: (context, box) {
          // en pantallas bajas se desliza; en las altas se reparte y las teclas crecen
          final keyHeight = (box.maxHeight * 0.11).clamp(68.0, 100.0);
          return SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight - 28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(children: [TvStatusCard(control), TvShortcuts(control)]),
                  Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: TvDpad(control, keyHeight: keyHeight)),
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
