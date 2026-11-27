import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../config/google_sign_in_config.dart';
import '../db/db_provider.dart';
import '../models/models.dart';
import 'controlled_exception.dart';
import 'google_services_reader.dart';

/// Inicia sesión con Google, crea o reutiliza el usuario en SQLite local.
/// Usa Firebase Auth para soportar multi-dispositivo (idToken) y backend protegido.
class GoogleLocalAccount {
  GoogleLocalAccount._();

  static GoogleSignIn? _googleSignIn;
  static String? _configuredServerClientId;

  static Future<String> _requireServerClientId() async {
    if (kGoogleWebClientId.isNotEmpty) return kGoogleWebClientId;
    final fromJson = await GoogleServicesReader.webClientId();
    if (fromJson != null && fromJson.isNotEmpty) return fromJson;
    throw Exception(
      'No se encontró Web client ID (OAuth client_type 3).\n'
      'Añade en pubspec el asset android/app/google-services.json actualizado desde Firebase, '
      'o compila con:\nflutter run --dart-define=GOOGLE_WEB_CLIENT_ID=tu-id.apps.googleusercontent.com',
    );
  }

  static Future<GoogleSignIn> _client() async {
    final serverId = await _requireServerClientId();
    if (_googleSignIn != null && _configuredServerClientId != serverId) {
      try {
        await _googleSignIn!.disconnect();
      } catch (e, st) {
        noteControlled(e, st, 'desconectar Google');
        try {
          await _googleSignIn!.signOut();
        } catch (e2, st2) {
          noteControlled(e2, st2, 'cerrar Google');
        }
      }
      _googleSignIn = null;
    }
    if (_googleSignIn != null) return _googleSignIn!;
    _configuredServerClientId = serverId;
    _googleSignIn = GoogleSignIn(
      scopes: const ['email', 'profile'],
      serverClientId: serverId,
      forceCodeForRefreshToken: true,
    );
    return _googleSignIn!;
  }

  static Future<String?> _downloadAndSaveImage(String url) async {
    try {
      final uri = Uri.parse(url);
      final client = HttpClient();
      final request = await client.getUrl(uri);
      final response = await request.close();
      if (response.statusCode != 200) return null;
      final bytes = await consolidateHttpClientResponseBytes(response);
      final dir = await getApplicationDocumentsDirectory();
      final fname =
          'google_${DateTime.now().millisecondsSinceEpoch}${p.extension(uri.path)}';
      final f = File(p.join(dir.path, fname));
      await f.writeAsBytes(bytes);
      return f.path;
    } catch (e, st) {
      noteControlled(e, st, 'foto de Google');
      return null;
    }
  }

  static String _mapGoogleError(Object e) {
    if (e is PlatformException) {
      final msg = '${e.message ?? ''} ${e.details ?? ''}'.toLowerCase();
      if (e.code == 'sign_in_failed' ||
          msg.contains('10') ||
          msg.contains('developer_error')) {
        return 'Google Sign-In no está configurado para esta compilación.\n\n'
            '1) Firebase Console → Configuración del proyecto → tu app Android '
            '(com.example.elexis).\n'
            '2) Añade la huella SHA-1 de depuración:\n   $kAndroidDebugSha1ForFirebase\n'
            '3) Autenticación → Método de acceso → Google → Activar.\n'
            '4) Descarga el nuevo google-services.json y sustituye android/app/google-services.json\n'
            '5) Ejecuta flutter clean y vuelve a compilar.\n\n'
            'Mientras tanto puedes usar: flutter run --dart-define=GOOGLE_WEB_CLIENT_ID=tu_web_client_id.apps.googleusercontent.com '
            '(el Web client ID aparece en Autenticación → Google).';
      }
      return controlledErrorMessage(e);
    }
    return controlledErrorMessage(e);
  }

  /// `null` si el usuario cancela el selector de Google.
  static Future<int?> signInAndEnsureLocalUser() async {
    try {
      final gsi = await _client();
      // Evita que signIn() reutilice currentUser sin UI (canSkipCall) con tokens viejos.
      await gsi.signOut();
      final googleUser = await gsi.signIn();
      if (googleUser == null) return null;

      final googleAuth = await googleUser.authentication;
      if (googleAuth.idToken == null || googleAuth.idToken!.isEmpty) {
        throw Exception(
          'Google no devolvió idToken. Revisa en Firebase la huella SHA-1 de esta compilación '
          'y el Web client ID (client_type 3) en google-services.json.',
        );
      }
      final credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );
      final userCred =
          await FirebaseAuth.instance.signInWithCredential(credential);
      final firebaseUser = userCred.user;
      if (firebaseUser == null) {
        throw const ElexisException('No se pudo completar el login.');
      }

      final email = (firebaseUser.email ?? '').trim();
      if (email.isEmpty) {
        throw const ElexisException(
          'No se pudo leer el correo de Google. Prueba otra cuenta o revisa los permisos de la app.',
        );
      }
      final name = (firebaseUser.displayName ?? '').trim().isEmpty
          ? 'Sin nombre'
          : firebaseUser.displayName!.trim();
      final photoUrl = firebaseUser.photoURL;

      final localUsers = await DBProvider.db.getUsers();
      UserModel? existing;
      for (final u in localUsers) {
        if (u.email.toLowerCase() == email.toLowerCase()) {
          existing = u;
          break;
        }
      }

      int userId;
      if (existing == null) {
        String? savedPath;
        if (photoUrl != null && photoUrl.isNotEmpty) {
          savedPath = await _downloadAndSaveImage(photoUrl);
        }
        final newUser = UserModel(
          name: name,
          email: email,
          imagePath: savedPath,
        );
        userId = await DBProvider.db.insertUser(newUser);
      } else {
        userId = existing.id!;
        if ((existing.imagePath == null || existing.imagePath!.isEmpty) &&
            photoUrl != null &&
            photoUrl.isNotEmpty) {
          final savedPath = await _downloadAndSaveImage(photoUrl);
          if (savedPath != null) {
            existing.imagePath = savedPath;
            await DBProvider.db.updateUser(existing);
          }
        }
      }

      return userId;
    } on PlatformException catch (e, st) {
      noteControlled(e, st, 'Google');
      Error.throwWithStackTrace(ElexisException(_mapGoogleError(e)), st);
    }
  }

  /// Reautentica la sesión actual con Google (necesario para borrar la cuenta).
  static Future<bool> reauthenticateCurrentUser() async {
    final current = FirebaseAuth.instance.currentUser;
    if (current == null) return false;
    try {
      final gsi = await _client();
      await gsi.signOut();
      final googleUser = await gsi.signIn();
      if (googleUser == null) return false;
      final googleAuth = await googleUser.authentication;
      if (googleAuth.idToken == null || googleAuth.idToken!.isEmpty) {
        return false;
      }
      final credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );
      await current.reauthenticateWithCredential(credential);
      return true;
    } catch (e, st) {
      noteControlled(e, st, 'reautenticar Google');
      return false;
    }
  }

  /// Cierra la sesión del selector de Google (p. ej. al cerrar sesión en la app).
  static Future<void> signOutGoogle() async {
    try {
      await _googleSignIn?.signOut();
    } catch (e, st) {
      noteControlled(e, st, 'cerrar Google');
    }
  }
}
