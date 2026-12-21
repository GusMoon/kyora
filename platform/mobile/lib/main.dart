/// El arranque por defecto es el de Kyora (el clásico). HERA arranca aparte: `-t lib/hera/main.dart` con el flavor `hera`.
library;

import 'kyora/main.dart' as kyora;

Future<void> main() => kyora.main();
