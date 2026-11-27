import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../config/admin_config.dart';
import 'admin_overview.dart';

/// Un docente que ya aparece en los diagnósticos del colegio.
class TeacherIdentity {
  final String uid;
  final String name;

  const TeacherIdentity({required this.uid, required this.name});
}

List<TeacherIdentity> teachersFromRecords(List<AdminDiagnosticRecord> records) {
  final byUid = <String, String>{};
  for (final record in records) {
    final uid = record.teacherUid.trim();
    if (uid.isEmpty || uid == 'anonimo') continue;
    final name = record.teacherName.trim();
    byUid.putIfAbsent(uid, () => name.isEmpty ? 'Docente' : name);
  }
  final list = byUid.entries
      .map((entry) => TeacherIdentity(uid: entry.key, name: entry.value))
      .toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return list;
}

/// El administrador marca docentes para que no puedan usar la app.
class TeacherAccess {
  TeacherAccess._();

  static const collection = 'teacher_restrictions';

  static String? get currentUid {
    if (Firebase.apps.isEmpty) return null;
    return FirebaseAuth.instance.currentUser?.uid;
  }

  static bool isAdminEmail(String? email) {
    final value = (email ?? '').trim().toLowerCase();
    return AdminConfig.adminEmailsLowercase.contains(value);
  }

  static Stream<bool> watchRestricted(User user) {
    if (Firebase.apps.isEmpty || isAdminEmail(user.email)) {
      return Stream<bool>.value(false);
    }
    return FirebaseFirestore.instance
        .collection(collection)
        .doc(user.uid)
        .snapshots()
        .map((snap) => snap.data()?['restricted'] == true);
  }

  static Stream<Set<String>> watchRestrictedUids() {
    if (Firebase.apps.isEmpty) {
      return Stream<Set<String>>.value(<String>{});
    }
    return FirebaseFirestore.instance.collection(collection).snapshots().map(
      (snap) => snap.docs
          .where((doc) => doc.data()['restricted'] == true)
          .map((doc) => doc.id)
          .toSet(),
    );
  }

  static Future<void> setRestricted({
    required String uid,
    required String name,
    required bool restricted,
  }) async {
    await FirebaseFirestore.instance.collection(collection).doc(uid).set(
      <String, dynamic>{
        'restricted': restricted,
        'teacherName': name,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }
}
