import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/db_provider.dart';
import '../models/models.dart';
import 'admin_overview.dart';
import 'controlled_exception.dart';
import 'diagnosis_image_store.dart';

/// Datos educativos (cursos, alumnos, análisis) en Firestore bajo `users/{uid}/…`.
/// Sustituye la API Node/MySQL para la mayoría de operaciones en la app.
class ElexisCloudRepository {
  ElexisCloudRepository._();
  static final ElexisCloudRepository instance = ElexisCloudRepository._();

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  String get _uid {
    final u = FirebaseAuth.instance.currentUser;
    if (u == null) {
      throw StateError('Se requiere sesión Firebase para datos en la nube');
    }
    return u.uid;
  }

  DocumentReference<Map<String, dynamic>> get _userDoc =>
      _db.collection('users').doc(_uid);

  CollectionReference<Map<String, dynamic>> _coursesCol() =>
      _userDoc.collection('courses');

  CollectionReference<Map<String, dynamic>> _analysisEventsCol() =>
      _userDoc.collection('analysis_events');

  static String _normalizeToken(String raw) {
    return raw
        .toLowerCase()
        .trim()
        .replaceAll(RegExp(r'[^a-z0-9]'), '');
  }

  /// El formulario llegó a guardar un guion cuando no había apellidos.
  static String _cleanApellidos(String? raw) {
    final value = (raw ?? '').trim();
    if (value == '—' || value == '-' || value == '–') return '';
    return value;
  }

  /// Clave estable para identificar al mismo estudiante entre profesores.
  static String buildSharedStudentKey({
    required String name,
    required String apellidos,
    required String grade,
  }) {
    final n = _normalizeToken(name);
    final a = _normalizeToken(apellidos);
    final g = _normalizeToken(grade);
    return '${n}_${a}_$g';
  }

  /// Claves con las que pudo guardarse una foto anterior del mismo alumno.
  static Set<String> historyKeys({
    String? storedKey,
    required String name,
    required String apellidos,
    required String grade,
  }) {
    final keys = <String>{};
    void add(String? raw) {
      final value = (raw ?? '').trim();
      if (value.isNotEmpty) keys.add(value);
    }

    add(storedKey);
    add(buildSharedStudentKey(name: name, apellidos: apellidos, grade: grade));
    add(buildSharedStudentKey(name: name, apellidos: apellidos, grade: ''));
    add(buildSharedStudentKey(name: name, apellidos: '', grade: grade));
    add(buildSharedStudentKey(name: name, apellidos: '', grade: ''));
    return keys;
  }

  static bool samePerson(StudentModel a, StudentModel b) {
    return _normalizeToken(a.name) == _normalizeToken(b.name) &&
        _normalizeToken(a.apellidos) == _normalizeToken(b.apellidos);
  }

  /// Migra una sola vez desde SQLite local → Firestore (login).
  static Future<void> migrateSqliteToFirestoreIfNeeded({
    required int localUserId,
  }) async {
    try {
      final u = FirebaseAuth.instance.currentUser;
      if (u == null) return;

      final prefs = await SharedPreferences.getInstance();
      final key = 'elexis_cloud_seed_v1_${u.uid}';
      if (prefs.getBool(key) == true) return;

      final coursesSnap = await FirebaseFirestore.instance
          .collection('users')
          .doc(u.uid)
          .collection('courses')
          .limit(1)
          .get();
      final localCursos = await DBProvider.db.getCoursesForUser(localUserId);

      if (coursesSnap.docs.isNotEmpty) {
        await prefs.setBool(key, true);
        return;
      }

      if (localCursos.isEmpty) {
        await prefs.setBool(key, true);
        return;
      }

      final repo = ElexisCloudRepository.instance;

      for (final c in localCursos) {
        if (c.id == null) continue;
        final courseFsId = await repo.createCourse(
          name: c.name,
          description: c.description,
          localUserId: localUserId,
        );
        final students = await DBProvider.db.getStudentsByCourse(c.id!);
        for (final s in students) {
          if (s.id == null) continue;
          final studentFsId = await repo.createStudent(
            courseFsId: courseFsId,
            localUserId: localUserId,
            name: s.name,
            apellidos: s.apellidos,
            age: s.age,
            grade: s.grade,
            gender: s.gender,
          );
          final analyses = await DBProvider.db.getAnalysisByStudent(s.id!);
          await repo._writeAnalysesBatch(
            courseFsId: courseFsId,
            studentFsId: studentFsId,
            analyses: analyses,
          );
          for (final a in analyses) {
            await repo._analysisEventsCol().add(<String, dynamic>{
              'date': a.date,
              'result': a.result,
              'localUserId': a.userId,
              'source': 'sqlite_migrate',
            });
          }
        }
      }

      await prefs.setBool(key, true);
    } catch (e, st) {
      noteControlled(e, st, 'migrar datos locales');
    }
  }

  Future<void> _writeAnalysesBatch({
    required String courseFsId,
    required String studentFsId,
    required List<AnalysisModel> analyses,
  }) async {
    if (analyses.isEmpty) return;
    final col = _coursesCol()
        .doc(courseFsId)
        .collection('students')
        .doc(studentFsId)
        .collection('analyses');
    WriteBatch batch = _db.batch();
    var n = 0;
    for (final a in analyses) {
      final ref = col.doc();
      batch.set(ref, <String, dynamic>{
        'date': a.date,
        'result': a.result,
        'imagePath': a.imagePath,
        'localUserId': a.userId,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      n++;
      if (n >= 400) {
        await batch.commit();
        batch = _db.batch();
        n = 0;
      }
    }
    await batch.commit();
  }

  Future<List<CourseModel>> fetchCourses(int localUserId) async {
    final snap = await _coursesCol().get();
    int updatedMs(QueryDocumentSnapshot<Map<String, dynamic>> d) {
      final t = d.data()['updatedAt'];
      return t is Timestamp ? t.millisecondsSinceEpoch : 0;
    }

    final docs = snap.docs.toList()
      ..sort((a, b) => updatedMs(b).compareTo(updatedMs(a)));
    return docs
        .map(
          (d) => CourseModel(
            id: null,
            userId: localUserId,
            name: (d.data()['name'] as String?) ?? '',
            description: (d.data()['description'] as String?) ?? '',
            firestoreId: d.id,
          ),
        )
        .toList();
  }

  Future<String> createCourse({
    required String name,
    required String description,
    required int localUserId,
  }) async {
    final doc = await _coursesCol().add(<String, dynamic>{
      'name': name,
      'description': description,
      'localUserId': localUserId,
      'updatedAt': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
    });
    return doc.id;
  }

  Future<void> deleteCourse(String courseFsId) async {
    final courseRef = _coursesCol().doc(courseFsId);
    final studentsSnap = await courseRef.collection('students').get();
    for (final sdoc in studentsSnap.docs) {
      final analyses = await sdoc.reference.collection('analyses').get();
      WriteBatch batch = _db.batch();
      var n = 0;
      for (final adoc in analyses.docs) {
        batch.delete(adoc.reference);
        n++;
        if (n >= 400) {
          await batch.commit();
          batch = _db.batch();
          n = 0;
        }
      }
      await batch.commit();
      await sdoc.reference.delete();
    }
    await courseRef.delete();
  }

  Future<List<StudentModel>> fetchStudents({
    required String courseFsId,
    required int localUserId,
  }) async {
    final snap =
        await _coursesCol().doc(courseFsId).collection('students').get();
    int updatedMs(QueryDocumentSnapshot<Map<String, dynamic>> d) {
      final t = d.data()['updatedAt'];
      return t is Timestamp ? t.millisecondsSinceEpoch : 0;
    }

    final docs = snap.docs.toList()
      ..sort((a, b) => updatedMs(b).compareTo(updatedMs(a)));
    return docs
        .map(
          (d) => StudentModel(
            id: null,
            courseId: 0,
            courseFirestoreId: courseFsId,
            userId: localUserId,
            name: (d.data()['name'] as String?) ?? '',
            apellidos: _cleanApellidos(d.data()['apellidos'] as String?),
            age: (d.data()['age'] as num?)?.toInt(),
            grade: (d.data()['grade'] as String?) ?? '',
            gender: (d.data()['gender'] as String?) ?? '',
            firestoreId: d.id,
            sharedStudentKey: d.data()['sharedStudentKey'] as String?,
          ),
        )
        .toList();
  }

  Future<String> createStudent({
    required String courseFsId,
    required int localUserId,
    required String name,
    required String apellidos,
    int? age,
    required String grade,
    String gender = '',
  }) async {
    final col = _coursesCol().doc(courseFsId).collection('students');
    final sharedKey = buildSharedStudentKey(
      name: name,
      apellidos: apellidos,
      grade: grade,
    );
    final doc = await col.add(<String, dynamic>{
      'name': name,
      'apellidos': apellidos,
      'age': age,
      'grade': grade,
      'gender': gender,
      'sharedStudentKey': sharedKey,
      'localUserId': localUserId,
      'updatedAt': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
    });
    return doc.id;
  }

  CollectionReference<Map<String, dynamic>> _sharedDiagnosticsCol(
    String sharedStudentKey,
  ) {
    return _db
        .collection('shared_students')
        .doc(sharedStudentKey)
        .collection('diagnostics');
  }

  Future<void> recordSharedStudentDiagnosis({
    required String sharedStudentKey,
    required String studentName,
    required String teacherUid,
    required String teacherName,
    required String finalDiagnosis,
    required double confidence,
    required String source,
    required List<String> evidences,
    String? imagePath,
    String? imageUrl,
    DateTime? diagnosedAt,
  }) async {
    final at = diagnosedAt ?? DateTime.now();
    final payload = <String, dynamic>{
      'sharedStudentKey': sharedStudentKey,
      'studentName': studentName,
      'teacherUid': teacherUid,
      'teacherName': teacherName,
      'finalDiagnosis': finalDiagnosis,
      'confidence': confidence,
      'source': source,
      'evidences': evidences,
      'imagePath': imagePath,
      if (imageUrl != null && imageUrl.isNotEmpty) 'imageUrl': imageUrl,
      'diagnosedAt': Timestamp.fromDate(at),
      'createdAt': FieldValue.serverTimestamp(),
    };
    await _db.collection('shared_students').doc(sharedStudentKey).set(
      <String, dynamic>{
        'sharedStudentKey': sharedStudentKey,
        'studentName': studentName,
        'teacherUids': FieldValue.arrayUnion([teacherUid]),
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    await _sharedDiagnosticsCol(sharedStudentKey).add(payload);
    // Mantener sincronizado el feed plano que usan calendario/estadísticas.
    await _analysisEventsCol().add(<String, dynamic>{
      'date': at.toIso8601String(),
      'result':
          '$finalDiagnosis (${(confidence * 100).toStringAsFixed(0)}%) · $teacherName',
      'imagePath': imagePath,
      if (imageUrl != null && imageUrl.isNotEmpty) 'imageUrl': imageUrl,
      'localUserId': null,
      'teacherUid': teacherUid,
      'source': 'shared_diagnostic',
      'sharedStudentKey': sharedStudentKey,
      'studentName': studentName,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<Map<String, dynamic>> getSharedStudentDiagnosisSummary(
    String sharedStudentKey,
  ) async {
    final snap = await _sharedDiagnosticsCol(sharedStudentKey)
        .where('teacherUid', isEqualTo: _uid)
        .get();
    if (snap.docs.isEmpty) {
      return <String, dynamic>{
        'total': 0,
        'latest': null,
        'totalsByTeacher': <String, int>{},
      };
    }

    final docs = snap.docs.toList()
      ..sort((a, b) {
        final ta = (a.data()['diagnosedAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
        final tb = (b.data()['diagnosedAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
        return tb.compareTo(ta);
      });
    final latest = docs.first.data();
    final totalsByTeacher = <String, int>{};
    for (final d in docs) {
      final teacher = (d.data()['teacherName'] as String?)?.trim();
      final key = (teacher == null || teacher.isEmpty) ? 'Profesor' : teacher;
      totalsByTeacher[key] = (totalsByTeacher[key] ?? 0) + 1;
    }
    return <String, dynamic>{
      'total': docs.length,
      'latest': latest,
      'totalsByTeacher': totalsByTeacher,
    };
  }

  /// Historial compartido de diagnósticos para un estudiante (todos los profesores).
  Future<List<AnalysisModel>> fetchSharedStudentDiagnosticsAsAnalysis({
    required String sharedStudentKey,
    required int localUserId,
  }) async {
    final snap = await _sharedDiagnosticsCol(sharedStudentKey)
        .where('teacherUid', isEqualTo: _uid)
        .get();
    final list = snap.docs.map((d) {
      final m = d.data();
      final diagnosedAt = m['diagnosedAt'] as Timestamp?;
      final date = diagnosedAt?.toDate().toIso8601String() ??
          (m['createdAt'] is Timestamp
              ? (m['createdAt'] as Timestamp).toDate().toIso8601String()
              : DateTime.now().toIso8601String());
      final teacher = (m['teacherName'] as String?)?.trim();
      final diagnosis = (m['finalDiagnosis'] as String?) ?? '-';
      final confidence = ((m['confidence'] as num?) ?? 0).toDouble();
      final result = teacher == null || teacher.isEmpty
          ? '$diagnosis (${(confidence * 100).toStringAsFixed(0)}%)'
          : '$diagnosis (${(confidence * 100).toStringAsFixed(0)}%) · $teacher';
      final imageUrl = (m['imageUrl'] as String?)?.trim();
      final localPath = (m['imagePath'] as String?)?.trim();
      final hasUrl = imageUrl != null && imageUrl.isNotEmpty;
      return AnalysisModel(
        id: null,
        studentId: 0,
        userId: localUserId,
        date: date,
        result: result,
        imagePath: hasUrl ? imageUrl : localPath,
        fallbackImagePath: hasUrl ? localPath : null,
      );
    }).toList();
    list.sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  Future<Map<String, int>> getGlobalDiagnosisTotalsByTeacher() async {
    final diag = await _db
        .collectionGroup('diagnostics')
        .where('teacherUid', isEqualTo: _uid)
        .get();
    final totals = <String, int>{};
    for (final d in diag.docs) {
      final teacher = (d.data()['teacherName'] as String?)?.trim();
      final key = (teacher == null || teacher.isEmpty) ? 'Profesor' : teacher;
      totals[key] = (totals[key] ?? 0) + 1;
    }
    return totals;
  }

  Future<void> deleteStudent({
    required String courseFsId,
    required String studentFsId,
  }) async {
    final studentRef =
        _coursesCol().doc(courseFsId).collection('students').doc(studentFsId);
    final analyses = await studentRef.collection('analyses').get();
    WriteBatch batch = _db.batch();
    var n = 0;
    for (final d in analyses.docs) {
      batch.delete(d.reference);
      n++;
      if (n >= 400) {
        await batch.commit();
        batch = _db.batch();
        n = 0;
      }
    }
    await batch.commit();
    await studentRef.delete();
  }

  Future<List<AnalysisModel>> fetchAnalysesForStudent({
    required String courseFsId,
    required String studentFsId,
    required int localUserId,
    required int legacyStudentIdForModel,
  }) async {
    final snap = await _coursesCol()
        .doc(courseFsId)
        .collection('students')
        .doc(studentFsId)
        .collection('analyses')
        .get();
    final list = snap.docs.map((d) {
      final m = d.data();
      return AnalysisModel(
        id: null,
        studentId: legacyStudentIdForModel,
        userId: (m['localUserId'] as num?)?.toInt() ?? localUserId,
        date: (m['date'] as String?) ?? '',
        result: (m['result'] as String?) ?? '',
        imagePath: (m['imageUrl'] as String?)?.trim().isNotEmpty == true
            ? (m['imageUrl'] as String).trim()
            : m['imagePath'] as String?,
        fallbackImagePath: (m['imageUrl'] as String?)?.trim().isNotEmpty == true
            ? m['imagePath'] as String?
            : null,
      );
    }).toList();
    list.sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  Future<void> appendStudentAnalysis({
    required String courseFsId,
    required String studentFsId,
    required String dateIso,
    required String result,
    required int localUserId,
    String? imagePath,
    String? imageUrl,
    String? sharedStudentKey,
  }) async {
    await _coursesCol()
        .doc(courseFsId)
        .collection('students')
        .doc(studentFsId)
        .collection('analyses')
        .add(<String, dynamic>{
      'date': dateIso,
      'result': result,
      'imagePath': imagePath,
      if (imageUrl != null && imageUrl.isNotEmpty) 'imageUrl': imageUrl,
      'localUserId': localUserId,
      if (sharedStudentKey != null && sharedStudentKey.isNotEmpty)
        'sharedStudentKey': sharedStudentKey,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  AnalysisModel _modelFromStoredImage({
    required int localUserId,
    required String date,
    required String result,
    String? imagePath,
    String? imageUrl,
  }) {
    final url = imageUrl?.trim() ?? '';
    final local = imagePath?.trim();
    final hasUrl = url.isNotEmpty;
    return AnalysisModel(
      id: null,
      studentId: 0,
      userId: localUserId,
      date: date,
      result: result,
      imagePath: hasUrl ? url : local,
      fallbackImagePath: hasUrl ? local : null,
    );
  }

  /// Junta el historial del alumno aunque las fotos viejas estén en otra colección.
  Future<List<AnalysisModel>> fetchStudentHistory({
    required int localUserId,
    required String name,
    required String apellidos,
    required String grade,
    String? storedSharedKey,
    String? courseFsId,
    String? studentFsId,
  }) async {
    final keys = historyKeys(
      storedKey: storedSharedKey,
      name: name,
      apellidos: apellidos,
      grade: grade,
    );
    final merged = <AnalysisModel>[];

    final courseOk = courseFsId != null &&
        courseFsId.isNotEmpty &&
        !courseFsId.startsWith('pending_');
    final studentOk = studentFsId != null &&
        studentFsId.isNotEmpty &&
        !studentFsId.startsWith('pending_');
    if (courseOk && studentOk) {
      try {
        merged.addAll(
          await fetchAnalysesForStudent(
            courseFsId: courseFsId,
            studentFsId: studentFsId,
            localUserId: localUserId,
            legacyStudentIdForModel: 0,
          ),
        );
      } catch (e, st) {
        noteControlled(e, st, 'historial del curso');
      }
    }

    for (final key in keys) {
      try {
        merged.addAll(
          await fetchSharedStudentDiagnosticsAsAnalysis(
            sharedStudentKey: key,
            localUserId: localUserId,
          ),
        );
      } catch (e, st) {
        noteControlled(e, st, 'historial compartido');
      }
    }

    try {
      final events = await _analysisEventsCol().get();
      for (final doc in events.docs) {
        final data = doc.data();
        final eventKey = (data['sharedStudentKey'] as String?)?.trim() ?? '';
        final eventStudent = (data['studentFsId'] as String?)?.trim() ?? '';
        final matchesKey = eventKey.isNotEmpty && keys.contains(eventKey);
        final matchesStudent = studentOk && eventStudent == studentFsId;
        if (!matchesKey && !matchesStudent) continue;
        merged.add(
          _modelFromStoredImage(
            localUserId: localUserId,
            date: (data['date'] as String?) ?? '',
            result: (data['result'] as String?) ?? '',
            imagePath: data['imagePath'] as String?,
            imageUrl: data['imageUrl'] as String?,
          ),
        );
      }
    } catch (e, st) {
      noteControlled(e, st, 'eventos de análisis');
    }

    return _dedupeHistory(merged);
  }

  List<AnalysisModel> _dedupeHistory(List<AnalysisModel> items) {
    final seen = <String>{};
    final unique = <AnalysisModel>[];
    for (final item in items) {
      final image = (item.imagePath ?? item.fallbackImagePath ?? '').trim();
      final stamp =
          item.date.length >= 16 ? item.date.substring(0, 16) : item.date;
      final key = image.isNotEmpty ? 'img:$image' : 'd:$stamp|${item.result}';
      if (!seen.add(key)) continue;
      unique.add(item);
    }
    unique.sort((a, b) => b.date.compareTo(a.date));
    return unique;
  }

  /// Para estadísticas / calendario: eventos planos por usuario.
  Future<List<AnalysisModel>> fetchAnalysisEventsForUser(int localUserId) async {
    final snap = await _analysisEventsCol().get();
    final out = <AnalysisModel>[];
    final seen = <String>{};
    void addUnique(AnalysisModel model) {
      final key = '${model.date}|${model.result}|${model.imagePath ?? ''}';
      if (seen.contains(key)) return;
      seen.add(key);
      out.add(model);
    }
    for (final d in snap.docs) {
      final m = d.data();
      final uid = (m['localUserId'] as num?)?.toInt();
      final teacherUid = (m['teacherUid'] as String?)?.trim();
      final isCurrentTeacher = teacherUid != null && teacherUid == _uid;
      if (uid != null && uid != localUserId && !isCurrentTeacher) continue;
      addUnique(
        AnalysisModel(
          id: null,
          studentId: 0,
          userId: localUserId,
          date: (m['date'] as String?) ?? '',
          result: (m['result'] as String?) ?? '',
          imagePath: (m['imageUrl'] as String?)?.trim().isNotEmpty == true
              ? (m['imageUrl'] as String).trim()
              : m['imagePath'] as String?,
          fallbackImagePath:
              (m['imageUrl'] as String?)?.trim().isNotEmpty == true
                  ? m['imagePath'] as String?
                  : null,
        ),
      );
    }
    final sharedDiagnostics = await _db
        .collectionGroup('diagnostics')
        .where('teacherUid', isEqualTo: _uid)
        .get();
    for (final d in sharedDiagnostics.docs) {
      final m = d.data();
      final teacherUid = (m['teacherUid'] as String?)?.trim();
      if (teacherUid == null || teacherUid != _uid) continue;
        final diagnosedAt = m['diagnosedAt'] as Timestamp?;
        final createdAt = m['createdAt'] as Timestamp?;
        final date = diagnosedAt?.toDate().toIso8601String() ??
            createdAt?.toDate().toIso8601String() ??
            DateTime.now().toIso8601String();
        final diagnosis = (m['finalDiagnosis'] as String?) ?? '';
        final confidence = ((m['confidence'] as num?) ?? 0).toDouble();
        final teacher = (m['teacherName'] as String?)?.trim() ?? 'Profesor';
        final result = diagnosis.isEmpty
            ? '-'
            : '$diagnosis (${(confidence * 100).toStringAsFixed(0)}%) · $teacher';
        final imageUrl = (m['imageUrl'] as String?)?.trim();
        final localPath = (m['imagePath'] as String?)?.trim();
        final hasUrl = imageUrl != null && imageUrl.isNotEmpty;
        out.add(
          AnalysisModel(
            id: null,
            studentId: 0,
            userId: localUserId,
            date: date,
            result: result,
            imagePath: hasUrl ? imageUrl : localPath,
            fallbackImagePath: hasUrl ? localPath : null,
        ),
      );
    }
    out.sort((a, b) => b.date.compareTo(a.date));
    return out;
  }

  /// Lectura global para el panel: diagnósticos de todos los profesores
  /// y los cursos de la cuenta que está viendo la pantalla.
  Future<AdminOverview> fetchAdminOverview() async {
    final courses = await _courseRows(await _coursesCol().get());
    final root = await _db.collection('shared_students').get();
    final records = <AdminDiagnosticRecord>[];
    for (final student in root.docs) {
      final diagnostics = await student.reference.collection('diagnostics').get();
      for (final doc in diagnostics.docs) {
        records.add(_adminRecord(student.id, doc.data()));
      }
    }
    return AdminOverview.build(records: records, courses: courses);
  }

  /// Se actualiza solo cuando entra un diagnóstico o cambia un curso.
  Stream<AdminOverview> watchAdminOverview() {
    final hub = _AdminLiveHub(this);
    return hub.stream;
  }

  Future<List<AdminCourseRow>> _courseRows(
    QuerySnapshot<Map<String, dynamic>> snap,
  ) async {
    final courses = <AdminCourseRow>[];
    for (final course in snap.docs) {
      final students = await course.reference.collection('students').get();
      final data = course.data();
      final name = (data['name'] as String?)?.trim();
      courses.add(
        AdminCourseRow(
          name: (name == null || name.isEmpty) ? 'Curso sin nombre' : name,
          detail: (data['description'] as String?)?.trim() ?? '',
          students: students.docs.length,
        ),
      );
    }
    courses.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    return courses;
  }

  AdminDiagnosticRecord _adminRecord(
    String studentKey,
    Map<String, dynamic> data,
  ) {
    final name = (data['studentName'] as String?)?.trim() ?? '';
    final teacher = (data['teacherName'] as String?)?.trim();
    final teacherUid = (data['teacherUid'] as String?)?.trim() ?? '';
    final diagnosis = (data['finalDiagnosis'] as String?)?.trim() ?? '';
    final imageUrl = (data['imageUrl'] as String?)?.trim() ?? '';
    final imagePath = (data['imagePath'] as String?)?.trim() ?? '';
    final evidences = data['evidences'];
    return AdminDiagnosticRecord(
      studentKey: (data['sharedStudentKey'] as String?)?.trim().isNotEmpty == true
          ? (data['sharedStudentKey'] as String).trim()
          : studentKey,
      studentName: name.isEmpty ? 'Estudiante' : name,
      teacherName: (teacher == null || teacher.isEmpty) ? 'Profesor' : teacher,
      teacherUid: teacherUid,
      diagnosis: diagnosis.isEmpty ? 'Sin diagnóstico' : diagnosis,
      confidence: ((data['confidence'] as num?) ?? 0).toDouble(),
      source: (data['source'] as String?)?.trim() ?? '',
      at: _adminDate(data['diagnosedAt']) ?? _adminDate(data['createdAt']),
      evidenceCount: evidences is List ? evidences.length : 0,
      hasPhoto: imageUrl.isNotEmpty || imagePath.isNotEmpty,
    );
  }

  DateTime? _adminDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  Future<Map<String, int>> countCloudSummary() async {
    final courses = await _coursesCol().get();
    var students = 0;
    for (final c in courses.docs) {
      final s = await c.reference.collection('students').get();
      students += s.docs.length;
    }
    final ev = await _analysisEventsCol().get();
    return {
      'courses': courses.docs.length,
      'students': students,
      'analysis_events': ev.docs.length,
    };
  }

  Future<void> _deleteQueryInBatches(Query<Map<String, dynamic>> query) async {
    while (true) {
      final snap = await query.limit(400).get();
      if (snap.docs.isEmpty) break;
      final batch = _db.batch();
      for (final d in snap.docs) {
        batch.delete(d.reference);
      }
      await batch.commit();
    }
  }

  Future<void> _deleteSharedDiagnosticsForTeacher(String uid) async {
    final diagnostics = await _db
        .collectionGroup('diagnostics')
        .where('teacherUid', isEqualTo: uid)
        .get();
    for (final d in diagnostics.docs) {
      final m = d.data();
      final imageUrl = (m['imageUrl'] as String?)?.trim();
      if (imageUrl != null && imageUrl.isNotEmpty) {
        await DiagnosisImageStore.instance.deleteByDownloadUrl(imageUrl);
      }
      await d.reference.delete();
    }
  }

  Future<void> _deleteUserSubtree() async {
    final courses = await _coursesCol().get();
    for (final course in courses.docs) {
      final students = await course.reference.collection('students').get();
      for (final student in students.docs) {
        await _deleteQueryInBatches(student.reference.collection('analyses'));
        await student.reference.delete();
      }
      await course.reference.delete();
    }
    await _deleteQueryInBatches(_analysisEventsCol());
    final userSnap = await _userDoc.get();
    if (userSnap.exists) {
      await _userDoc.delete();
    }
  }

  /// Borra cursos, alumnos, diagnósticos y fotos de este profesor en la nube.
  /// Debe llamarse **antes** de `User.delete()` mientras la sesión sigue activa.
  Future<void> deleteCurrentTeacherAccount() async {
    final uid = _uid;
    await _deleteSharedDiagnosticsForTeacher(uid);
    await _deleteUserSubtree();
  }
}

/// Escucha cursos de esta cuenta y cada historial compartido.
class _AdminLiveHub {
  _AdminLiveHub(this._repo);

  final ElexisCloudRepository _repo;
  final StreamController<AdminOverview> _controller =
      StreamController<AdminOverview>.broadcast();
  final Map<String, List<AdminDiagnosticRecord>> _byStudent = {};
  final Map<String, StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>
      _diagSubs = {};
  final Set<String> _pending = {};
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _rootSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _courseSub;
  List<AdminCourseRow> _courses = const [];
  var _coursesReady = false;
  var _rootReady = false;
  var _closed = false;
  var _courseTicket = 0;
  var _started = false;

  Stream<AdminOverview> get stream {
    if (!_started) {
      _started = true;
      _start();
    }
    return _controller.stream;
  }

  void _start() {
    _controller.onCancel = _close;
    _courseSub = _repo._coursesCol().snapshots().listen((snap) async {
      final ticket = ++_courseTicket;
      try {
        final rows = await _repo._courseRows(snap);
        if (_closed || ticket != _courseTicket) return;
        _courses = rows;
        _coursesReady = true;
        _emit();
      } catch (e, st) {
        _fail(e, st);
      }
    }, onError: _fail);

    _rootSub = _repo._db.collection('shared_students').snapshots().listen((snap) {
      _rootReady = true;
      final ids = snap.docs.map((d) => d.id).toSet();
      for (final id in _diagSubs.keys.toList()) {
        if (ids.contains(id)) continue;
        _diagSubs.remove(id)?.cancel();
        _byStudent.remove(id);
        _pending.remove(id);
      }
      for (final doc in snap.docs) {
        if (_diagSubs.containsKey(doc.id)) continue;
        _pending.add(doc.id);
        _diagSubs[doc.id] =
            doc.reference.collection('diagnostics').snapshots().listen((dSnap) {
          _byStudent[doc.id] = [
            for (final item in dSnap.docs) _repo._adminRecord(doc.id, item.data()),
          ];
          _pending.remove(doc.id);
          _emit();
        }, onError: _fail);
      }
      _emit();
    }, onError: _fail);
  }

  void _emit() {
    if (_closed || !_coursesReady || !_rootReady || _pending.isNotEmpty) return;
    if (_controller.isClosed) return;
    final records = [for (final list in _byStudent.values) ...list];
    _controller.add(AdminOverview.build(records: records, courses: _courses));
  }

  void _fail(Object error, [StackTrace? stack]) {
    if (_closed || _controller.isClosed) return;
    _controller.addError(error, stack ?? StackTrace.current);
  }

  Future<void> _close() async {
    if (_closed) return;
    _closed = true;
    await _rootSub?.cancel();
    await _courseSub?.cancel();
    for (final sub in _diagSubs.values) {
      await sub.cancel();
    }
    _diagSubs.clear();
  }
}
