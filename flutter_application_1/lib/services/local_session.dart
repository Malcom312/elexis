import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/db_provider.dart';
import '../models/models.dart';

/// Identidad local (SQLite) amarrada al uid de Firebase Auth.
class LocalSession {
  LocalSession._();

  static const userIdKey = 'currentUserId';
  static const firebaseUidKey = 'currentFirebaseUid';

  static Future<void> persist({
    required String uid,
    required int localId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(userIdKey, localId);
    await prefs.setString(firebaseUidKey, uid);
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(userIdKey);
    await prefs.remove(firebaseUidKey);
  }

  static String emailFor(User u) {
    final email = (u.email ?? '').trim();
    if (email.isEmpty) return '${u.uid}@firebase.local';
    return email;
  }

  static String displayNameFor(User u) {
    final name = (u.displayName ?? '').trim();
    return name.isEmpty ? 'Usuario' : name;
  }

  /// Reutiliza la fila SQLite de este uid/email; nunca un `currentUserId` de otra cuenta.
  static Future<int> ensureLocalUser(User u) async {
    final prefs = await SharedPreferences.getInstance();
    final cachedUid = prefs.getString(firebaseUidKey);
    final cachedId = prefs.getInt(userIdKey);
    if (cachedUid == u.uid && cachedId != null) {
      final row = await DBProvider.db.getUserById(cachedId);
      if (row != null) return cachedId;
    }

    final email = emailFor(u);
    final users = await DBProvider.db.getUsers();
    for (final lu in users) {
      if (lu.email.toLowerCase() == email.toLowerCase()) {
        await persist(uid: u.uid, localId: lu.id!);
        return lu.id!;
      }
    }

    final createdId = await DBProvider.db.insertUser(
      UserModel(name: displayNameFor(u), email: email, imagePath: null),
    );
    await persist(uid: u.uid, localId: createdId);
    return createdId;
  }
}
