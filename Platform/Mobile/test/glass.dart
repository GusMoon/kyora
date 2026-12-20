import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/ui/widgets/section_motion.dart';

/// Lo visible que está [finder] en el efecto de cristal + holograma (ronda 19): lo que proyecta su `GlassReveal` más cercano (0 oculto →
/// 1 entero). Sustituye a leer la opacidad de su capa, que el cristal ya no usa.
double glassShown(WidgetTester tester, Finder finder) {
  final glass = tester.widget<GlassReveal>(find.ancestor(of: finder, matching: find.byType(GlassReveal)).first);
  return SectionMotion.glitchOpacity(glass.shown, 0);
}
