import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// Error previsto. [message] es lo que ve la docente, sin rutas ni códigos.
class ElexisException implements Exception {
  final String message;

  const ElexisException(this.message);

  @override
  String toString() => message;
}

/// Traduce un fallo conocido a un texto corto, sin rutas ni datos internos.
String controlledErrorMessage(Object error) {
  if (error is ElexisException) return error.message;
  if (error is FormatException) {
    final text = error.message.trim();
    if (text.isEmpty) return 'El archivo no tiene el formato esperado.';
    return text;
  }
  if (error is FirebaseAuthException) {
    return switch (error.code) {
      'wrong-password' || 'invalid-credential' => 'La contraseña no es correcta.',
      'user-not-found' => 'No hay una cuenta con ese correo.',
      'email-already-in-use' => 'Ese correo ya está registrado.',
      'network-request-failed' => 'Sin conexión. Inténtalo de nuevo.',
      'requires-recent-login' => 'Vuelve a entrar para confirmar esta acción.',
      _ => 'No se pudo completar el acceso.',
    };
  }
  if (error is FirebaseException) {
    return switch (error.code) {
      'permission-denied' => 'No tienes permiso para esta acción.',
      'unavailable' || 'network-request-failed' || 'deadline-exceeded' =>
        'Sin conexión. Inténtalo de nuevo.',
      'not-found' => 'No se encontró el dato.',
      'cancelled' => 'La acción se canceló.',
      _ => 'No se pudo completar la acción en la nube.',
    };
  }
  if (error is FileSystemException) {
    return 'No se pudo usar el archivo.';
  }
  if (error is SocketException) {
    return 'Sin conexión. Inténtalo de nuevo.';
  }
  return 'No se pudo completar la acción.';
}

/// Deja constancia del fallo en depuración, sin mostrar el detalle al usuario.
void noteControlled(Object error, [StackTrace? stack, String? where]) {
  final place = where == null ? '' : ' ($where)';
  debugPrint('Excepción controlada$place: ${controlledErrorMessage(error)}');
  if (stack != null) {
    debugPrint('$stack');
  }
}
