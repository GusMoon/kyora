/// El arranque por defecto es el de Kyora (el clásico). HERA arranca aparte: `-t lib/HERA/main.dart` con el flavor `hera`.
library;

import 'KYORA/main.dart' as kyora;

Future<void> main() => kyora.main();
