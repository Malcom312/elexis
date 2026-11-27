import 'dart:convert';

import 'package:flutter/services.dart';

import 'controlled_exception.dart';

/// Lee el Web client ID (`client_type`: 3) de `google-services.json` cuando Firebase
/// ya tiene OAuth configurado (p. ej. tras añadir SHA-1 y volver a descargar el JSON).
class GoogleServicesReader {
  GoogleServicesReader._();

  static String? _cached;

  /// `null` si el archivo no existe, falla el parseo o `oauth_client` está vacío.
  static Future<String?> webClientId() async {
    if (_cached != null) return _cached;
    try {
      final raw =
          await rootBundle.loadString('android/app/google-services.json');
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final clients = map['client'] as List<dynamic>?;
      if (clients == null) return null;
      for (final client in clients) {
        final oauth = (client as Map<String, dynamic>)['oauth_client']
            as List<dynamic>?;
        if (oauth == null) continue;
        for (final o in oauth) {
          final om = o as Map<String, dynamic>;
          if (om['client_type'] == 3) {
            final id = om['client_id'] as String?;
            if (id != null && id.isNotEmpty) {
              _cached = id;
              return _cached;
            }
          }
        }
      }
    } catch (e, st) {
      noteControlled(e, st, 'google-services');
    }
    return null;
  }
}
