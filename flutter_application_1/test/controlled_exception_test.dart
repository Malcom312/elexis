import 'dart:io';

import 'package:elexis/services/controlled_exception.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('el mensaje controlado no incluye la ruta del archivo', () {
    final error = FileSystemException(
      'Cannot open',
      r'C:\Users\secreto\elexis_export_1.json',
    );
    final message = controlledErrorMessage(error);
    expect(message, 'No se pudo usar el archivo.');
    expect(message.contains(r'C:\'), isFalse);
    expect(message.contains('elexis_export'), isFalse);
  });

  test('traduce permiso de Firebase y conserva el texto propio', () {
    expect(
      controlledErrorMessage(
        FirebaseException(plugin: 'firestore', code: 'permission-denied'),
      ),
      'No tienes permiso para esta acción.',
    );
    expect(
      controlledErrorMessage(const ElexisException('Curso sin identificador')),
      'Curso sin identificador',
    );
  });
}
