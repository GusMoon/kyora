import 'dart:convert';
import 'dart:typed_data';

import 'package:kyora_mobile/KYORA/data/installed_apps.dart';

/// Un PNG de un punto: lo justo para que las apps tengan un icono que pintar.
final onePixelPng = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

/// Una app de mentira con ese paquete y ese nombre.
InstalledApp app(String package, String label) => InstalledApp(package: package, label: label, icon: Uint8List.fromList(onePixelPng));
