/// La plantilla de emparejamiento que una LG webOS acepta para un «mando» (el manifiesto firmado de la app «LG Remote» de prueba, el mismo
/// que usan las librerías abiertas de control de webOS, p. ej. `lgtv2`, licencia MIT). Pide los permisos de volumen, canales, apps,
/// encendido y entradas; la tele los concede al aceptar «¿Permitir?» en pantalla.
///
/// Si una tele rechaza la firma («blacklisted certificate»), se reintenta sin `signed` (ver [lgPairingUnsigned]).
library;

import 'dart:convert';

const _template = r'''{"forcePairing":false,"pairingType":"PROMPT","manifest":{"manifestVersion":1,"appVersion":"1.1","signed":{"created":"20140509","appId":"com.lge.test","vendorId":"com.lge","localizedAppNames":{"":"LG Remote App","ko-KR":"\ub9ac\ubaa8\ucee8 \uc571","zxx-XX":"\u041b\u0413 R\u044d\u043cot\u044d A\u041f\u041f"},"localizedVendorNames":{"":"LG Electronics"},"permissions":["TEST_SECURE","CONTROL_INPUT_TEXT","CONTROL_MOUSE_AND_KEYBOARD","READ_INSTALLED_APPS","READ_LGE_SDX","READ_NOTIFICATIONS","SEARCH","WRITE_SETTINGS","WRITE_NOTIFICATION_ALERT","CONTROL_POWER","READ_CURRENT_CHANNEL","READ_RUNNING_APPS","READ_UPDATE_INFO","UPDATE_FROM_REMOTE_APP","READ_LGE_TV_INPUT_EVENTS","READ_TV_CURRENT_TIME"],"serial":"2f930e2d2cfe083771f68e4fe7bb07"},"permissions":["LAUNCH","LAUNCH_WEBAPP","APP_TO_APP","CLOSE","TEST_OPEN","TEST_PROTECTED","CONTROL_AUDIO","CONTROL_DISPLAY","CONTROL_INPUT_JOYSTICK","CONTROL_INPUT_MEDIA_RECORDING","CONTROL_INPUT_MEDIA_PLAYBACK","CONTROL_INPUT_TV","CONTROL_POWER","READ_APP_STATUS","READ_CURRENT_CHANNEL","READ_INPUT_DEVICE_LIST","READ_NETWORK_STATE","READ_RUNNING_APPS","READ_TV_CHANNEL_LIST","WRITE_NOTIFICATION_TOAST","READ_POWER_STATE","READ_COUNTRY_INFO","READ_SETTINGS","CONTROL_TV_SCREEN","CONTROL_TV_STANBY","CONTROL_FAVORITE_GROUP","CONTROL_USER_INFO","CHECK_BLUETOOTH_DEVICE","CONTROL_BLUETOOTH","CONTROL_TIMER_INFO","STB_INTERNAL_CONNECTION","CONTROL_RECORDING","READ_RECORDING_STATE","WRITE_RECORDING_LIST","READ_RECORDING_LIST","READ_RECORDING_SCHEDULE","WRITE_RECORDING_SCHEDULE","READ_STORAGE_DEVICE_LIST","READ_TV_PROGRAM_INFO","CONTROL_BOX_CHANNEL","READ_TV_ACR_AUTH_TOKEN","READ_TV_CONTENT_STATE","READ_TV_CURRENT_TIME","ADD_LAUNCHER_CHANNEL","SET_CHANNEL_SKIP","RELEASE_CHANNEL_SKIP","CONTROL_CHANNEL_BLOCK","DELETE_SELECT_CHANNEL","CONTROL_CHANNEL_GROUP","SCAN_TV_CHANNELS","CONTROL_TV_POWER","CONTROL_WOL"],"signatures":[{"signatureVersion":1,"signature":"eyJhbGdvcml0aG0iOiJSU0EtU0hBMjU2Iiwia2V5SWQiOiJ0ZXN0LXNpZ25pbmctY2VydCIsInNpZ25hdHVyZVZlcnNpb24iOjF9.hrVRgjCwXVvE2OOSpDZ58hR+59aFNwYDyjQgKk3auukd7pcegmE2CzPCa0bJ0ZsRAcKkCTJrWo5iDzNhMBWRyaMOv5zWSrthlf7G128qvIlpMT0YNY+n/FaOHE73uLrS/g7swl3/qH/BGFG2Hu4RlL48eb3lLKqTt2xKHdCs6Cd4RMfJPYnzgvI4BNrFUKsjkcu+WD4OO2A27Pq1n50cMchmcaXadJhGrOqH5YmHdOCj5NSHzJYrsW0HPlpuAx/ECMeIZYDh6RMqaFM2DXzdKX9NmmyqzJ3o/0lkk/N97gfVRLW5hA29yeAwaCViZNCP8iC9aO0q9fQojoa7NQnAtw=="}]}}''';

/// El mensaje `payload` de `register` (copia nueva cada vez, para poder cambiarla).
Map<String, Object?> lgPairing({String? clientKey}) {
  final map = jsonDecode(_template) as Map<String, Object?>;
  if (clientKey != null && clientKey.isNotEmpty) map['client-key'] = clientKey;
  return map;
}

/// Sin la parte firmada, para las teles que rechazan el certificado de pruebas; pide además escribir texto y mover el puntero.
Map<String, Object?> lgPairingUnsigned({String? clientKey}) {
  final map = lgPairing(clientKey: clientKey);
  final manifest = map['manifest']! as Map<String, Object?>;
  manifest.remove('signed');
  manifest['appVersion'] = '1.0';
  // Sin firma la tele solo concede lo que se pide aquí fuera: se pide también todo lo de la parte firmada (leer las apps instaladas,
  // por ejemplo), o la tele contesta «401 insufficient permissions» a esas órdenes.
  final signed = (jsonDecode(_template) as Map)['manifest']['signed']['permissions'] as List<Object?>;
  final all = <Object?>{...(manifest['permissions']! as List<Object?>), ...signed, 'CONTROL_INPUT_TEXT', 'CONTROL_MOUSE_AND_KEYBOARD'};
  manifest['permissions'] = all.toList();
  return map;
}
