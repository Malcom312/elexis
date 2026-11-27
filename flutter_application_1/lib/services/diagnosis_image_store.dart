import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:path/path.dart' as p;

import 'controlled_exception.dart';
import 'package:path_provider/path_provider.dart';

/// Copia local de la foto y subida a Storage en diagnosticos/, con teacherUid.
class DiagnosisImageStore {
  DiagnosisImageStore._();
  static final DiagnosisImageStore instance = DiagnosisImageStore._();

  static bool isNetworkUrl(String? path) {
    if (path == null || path.isEmpty) return false;
    return path.startsWith('http://') || path.startsWith('https://');
  }

  /// Guarda una copia permanente (no en caché temporal) para el historial local.
  Future<String> persistLocalCopy(String sourcePath) async {
    try {
      final source = File(sourcePath);
      if (!source.existsSync()) return sourcePath;

      final dir = await getApplicationDocumentsDirectory();
      final imagesDir = Directory(p.join(dir.path, 'diagnostico_images'));
      if (!imagesDir.existsSync()) {
        await imagesDir.create(recursive: true);
      }

      final destPath = p.join(
        imagesDir.path,
        'diag_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await source.copy(destPath);
      return destPath;
    } catch (e, st) {
      noteControlled(e, st, 'copia local');
      return sourcePath;
    }
  }

  /// Sube la imagen y devuelve la URL pública de descarga.
  Future<String?> uploadToStorage(
    String localPath,
    String sharedStudentKey,
  ) async {
    try {
      final file = File(localPath);
      if (!file.existsSync()) return null;

      final safeKey = sharedStudentKey.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final fileName =
          '${DateTime.now().millisecondsSinceEpoch}_${p.basename(localPath)}';
      final ref = FirebaseStorage.instance
          .ref()
          .child('diagnosticos/$safeKey/$fileName');

      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      await ref.putFile(
        file,
        SettableMetadata(
          contentType: 'image/jpeg',
          customMetadata: {'teacherUid': uid},
        ),
      );
      return await ref.getDownloadURL();
    } catch (e, st) {
      noteControlled(e, st, 'subir foto');
      return null;
    }
  }

  /// Borra un archivo de Storage a partir de su URL de descarga.
  Future<void> deleteByDownloadUrl(String url) async {
    try {
      if (!isNetworkUrl(url)) return;
      await FirebaseStorage.instance.refFromURL(url).delete();
    } catch (e, st) {
      noteControlled(e, st, 'borrar foto');
    }
  }
}
