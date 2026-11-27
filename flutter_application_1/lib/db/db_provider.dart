import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../models/models.dart';

/// Base local del teléfono: elexis_v2.db (users, courses, students, analysis).
class DBProvider {
  DBProvider._();
  static final DBProvider db = DBProvider._();

  Database? _database;

  /// Permite usar una base en memoria en las pruebas unitarias.
  void bindDatabaseForTest(Database database) {
    _database = database;
  }

  void resetForTest() {
    _database = null;
  }

  Future<void> _ensureSchema(Database db) async {
    // Algunos dispositivos pueden tener una BD creada con versión alta pero
    // tablas antiguas (p. ej. por cambios manuales). Aseguramos columnas.
    final usersCols = await db.rawQuery("PRAGMA table_info('users')");
    final usersNames = usersCols
        .map((r) => (r['name'] as String).toLowerCase())
        .toSet();
    if (!usersNames.contains('role')) {
      await db.execute(
        "ALTER TABLE users ADD COLUMN role TEXT DEFAULT 'docente'",
      );
    }

    final studentsCols = await db.rawQuery("PRAGMA table_info('students')");
    final studentsNames = studentsCols
        .map((r) => (r['name'] as String).toLowerCase())
        .toSet();
    if (!studentsNames.contains('remotealumnoid')) {
      await db.execute(
        'ALTER TABLE students ADD COLUMN remoteAlumnoId INTEGER',
      );
    }
    if (!studentsNames.contains('apellidos')) {
      await db.execute(
        "ALTER TABLE students ADD COLUMN apellidos TEXT DEFAULT ''",
      );
    }
    if (!studentsNames.contains('gender')) {
      await db.execute(
        "ALTER TABLE students ADD COLUMN gender TEXT DEFAULT ''",
      );
    }
    if (!studentsNames.contains('firestoreid')) {
      await db.execute('ALTER TABLE students ADD COLUMN firestoreId TEXT');
    }
    if (!studentsNames.contains('sharedstudentkey')) {
      await db.execute('ALTER TABLE students ADD COLUMN sharedStudentKey TEXT');
    }

    final coursesCols = await db.rawQuery("PRAGMA table_info('courses')");
    final coursesNames = coursesCols
        .map((r) => (r['name'] as String).toLowerCase())
        .toSet();
    if (!coursesNames.contains('firestoreid')) {
      await db.execute('ALTER TABLE courses ADD COLUMN firestoreId TEXT');
    }
  }

  Future<void> initDB() async {
    if (_database != null) return;
    Directory documentsDirectory = await getApplicationDocumentsDirectory();
    final path = p.join(documentsDirectory.path, 'elexis_v2.db');

    _database = await openDatabase(
      path,
      version: 5,
      onOpen: (db) async {
        await _ensureSchema(db);
      },
      onUpgrade: (Database db, int oldVersion, int newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            "ALTER TABLE users ADD COLUMN role TEXT DEFAULT 'docente'",
          );
          await db.execute(
            'ALTER TABLE students ADD COLUMN remoteAlumnoId INTEGER',
          );
        }
        if (oldVersion < 3) {
          await db.execute(
            "ALTER TABLE students ADD COLUMN apellidos TEXT DEFAULT ''",
          );
        }
        if (oldVersion < 4) {
          await db.execute(
            "ALTER TABLE students ADD COLUMN gender TEXT DEFAULT ''",
          );
        }
        if (oldVersion < 5) {
          await db.execute('ALTER TABLE courses ADD COLUMN firestoreId TEXT');
          await db.execute('ALTER TABLE students ADD COLUMN firestoreId TEXT');
          await db.execute(
            'ALTER TABLE students ADD COLUMN sharedStudentKey TEXT',
          );
        }
      },
      onCreate: (Database db, int version) async {
        await db.execute('''
        CREATE TABLE users (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT,
          email TEXT,
          imagePath TEXT,
          role TEXT DEFAULT 'docente'
        );
      ''');

        await db.execute('''
        CREATE TABLE courses (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          userId INTEGER,
          name TEXT,
          description TEXT,
          firestoreId TEXT
        );
      ''');

        await db.execute('''
        CREATE TABLE students (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          courseId INTEGER,
          userId INTEGER,
          name TEXT,
          apellidos TEXT DEFAULT '',
          age INTEGER,
          grade TEXT,
          gender TEXT DEFAULT '',
          remoteAlumnoId INTEGER,
          firestoreId TEXT,
          sharedStudentKey TEXT,
          FOREIGN KEY(courseId) REFERENCES courses(id)
        );
      ''');

        await db.execute('''
        CREATE TABLE analysis (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          studentId INTEGER,
          userId INTEGER,
          date TEXT,
          result TEXT,
          imagePath TEXT,
          FOREIGN KEY(studentId) REFERENCES students(id)
        );
      ''');
      },
    );
  }

  // ---- USERS ----
  Future<int> insertUser(UserModel u) async {
    final db = _database!;
    final row = Map<String, dynamic>.from(u.toMap())..remove('id');
    return await db.insert('users', row);
  }

  Future<List<UserModel>> getUsers() async {
    final db = _database!;
    final res = await db.query('users', orderBy: 'id DESC');
    return res.isNotEmpty ? res.map((m) => UserModel.fromMap(m)).toList() : [];
  }

  Future<UserModel?> getUserById(int id) async {
    final db = _database!;
    final res = await db.query(
      'users',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (res.isNotEmpty) return UserModel.fromMap(res.first);
    return null;
  }

  Future<int> updateUser(UserModel u) async {
    final db = _database!;
    return await db.update(
      'users',
      u.toMap(),
      where: 'id = ?',
      whereArgs: [u.id],
    );
  }

  Future<int> deleteUser(int id) async {
    final db = _database!;
    return await db.delete('users', where: 'id = ?', whereArgs: [id]);
  }

  /// Borra usuario local y sus cursos, alumnos y análisis.
  Future<void> deleteUserAndRelatedData(int userId) async {
    final courses = await getCoursesForUser(userId);
    for (final c in courses) {
      if (c.id == null) continue;
      await deleteCourse(c.id!);
    }
    final db = _database!;
    await db.delete('analysis', where: 'userId = ?', whereArgs: [userId]);
    await db.delete('students', where: 'userId = ?', whereArgs: [userId]);
    await db.delete('courses', where: 'userId = ?', whereArgs: [userId]);
    await deleteUser(userId);
  }

  // ---- COURSES ----
  Future<int> insertCourse(CourseModel c) async {
    final db = _database!;
    return await db.insert('courses', {
      'userId': c.userId,
      'name': c.name,
      'description': c.description,
      'firestoreId': c.firestoreId,
    });
  }

  /// Conserva el id local del curso aunque la lista venga de Firebase.
  Future<CourseModel> upsertCourseFromRemote(CourseModel c) async {
    final db = _database!;
    final fsId = c.firestoreId;
    if (fsId != null && fsId.isNotEmpty && !fsId.startsWith('pending_')) {
      final existing = await db.query(
        'courses',
        where: 'userId = ? AND firestoreId = ?',
        whereArgs: [c.userId, fsId],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        final id = existing.first['id'] as int;
        await db.update(
          'courses',
          {'name': c.name, 'description': c.description},
          where: 'id = ?',
          whereArgs: [id],
        );
        return CourseModel(
          id: id,
          userId: c.userId,
          name: c.name,
          description: c.description,
          firestoreId: fsId,
        );
      }
    }
    final id = await insertCourse(c);
    return CourseModel(
      id: id,
      userId: c.userId,
      name: c.name,
      description: c.description,
      firestoreId: c.firestoreId,
    );
  }

  Future<List<CourseModel>> getCoursesForUser(int userId) async {
    final db = _database!;
    final res = await db.query(
      'courses',
      where: 'userId = ?',
      whereArgs: [userId],
      orderBy: 'id DESC',
    );
    return res.isNotEmpty
        ? res.map((c) => CourseModel.fromMap(c)).toList()
        : [];
  }

  Future<CourseModel?> getCourseById(int courseId) async {
    final db = _database!;
    final res = await db.query(
      'courses',
      where: 'id = ?',
      whereArgs: [courseId],
      limit: 1,
    );
    if (res.isEmpty) return null;
    return CourseModel.fromMap(res.first);
  }

  Future<int> deleteCourse(int courseId) async {
    final db = _database!;
    await db.delete(
      'analysis',
      where: 'studentId IN (SELECT id FROM students WHERE courseId = ?)',
      whereArgs: [courseId],
    );
    await db.delete('students', where: 'courseId = ?', whereArgs: [courseId]);
    return await db.delete('courses', where: 'id = ?', whereArgs: [courseId]);
  }

  // ---- STUDENTS ----
  Map<String, Object?> _studentRow(StudentModel s) => {
        'courseId': s.courseId,
        'userId': s.userId,
        'name': s.name,
        'apellidos': s.apellidos,
        'age': s.age,
        'grade': s.grade,
        'gender': s.gender,
        'remoteAlumnoId': s.remoteAlumnoId,
        'firestoreId': s.firestoreId,
        'sharedStudentKey': s.sharedStudentKey,
      };

  Future<int> insertStudent(StudentModel s) async {
    final db = _database!;
    return await db.insert('students', _studentRow(s));
  }

  /// Enlaza el alumno de Firebase con su fila local para historial y análisis.
  Future<StudentModel> upsertStudentFromRemote(StudentModel s) async {
    final db = _database!;
    final fsId = s.firestoreId;
    if (fsId != null && fsId.isNotEmpty && !fsId.startsWith('pending_')) {
      final existing = await db.query(
        'students',
        where: 'userId = ? AND firestoreId = ?',
        whereArgs: [s.userId, fsId],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        final id = existing.first['id'] as int;
        await db.update(
          'students',
          _studentRow(s),
          where: 'id = ?',
          whereArgs: [id],
        );
        return StudentModel.fromMap({...s.toMap(), 'id': id});
      }
    }
    final id = await insertStudent(s);
    return StudentModel.fromMap({...s.toMap(), 'id': id});
  }

  Future<List<StudentModel>> getStudentsByCourse(int courseId) async {
    final db = _database!;
    final res = await db.query(
      'students',
      where: 'courseId = ?',
      whereArgs: [courseId],
      orderBy: 'id DESC',
    );
    return res.isNotEmpty
        ? res.map((s) => StudentModel.fromMap(s)).toList()
        : [];
  }

  Future<StudentModel?> getStudentById(int studentId) async {
    final db = _database!;
    final res = await db.query(
      'students',
      where: 'id = ?',
      whereArgs: [studentId],
      limit: 1,
    );
    if (res.isEmpty) return null;
    return StudentModel.fromMap(res.first);
  }

  Future<void> updateStudentRemoteId(int studentId, int remoteAlumnoId) async {
    final db = _database!;
    await db.update(
      'students',
      {'remoteAlumnoId': remoteAlumnoId},
      where: 'id = ?',
      whereArgs: [studentId],
    );
  }

  Future<int> deleteStudent(int studentId) async {
    final db = _database!;
    await db.delete('analysis', where: 'studentId = ?', whereArgs: [studentId]);
    return await db.delete('students', where: 'id = ?', whereArgs: [studentId]);
  }

  // ---- ANALYSIS ----
  Future<int> insertAnalysis(AnalysisModel a) async {
    final db = _database!;
    final row = Map<String, dynamic>.from(a.toMap())..remove('id');
    return await db.insert('analysis', row);
  }

  Future<List<AnalysisModel>> getAnalysisByStudent(int studentId) async {
    final db = _database!;
    final res = await db.query(
      'analysis',
      where: 'studentId = ?',
      whereArgs: [studentId],
      orderBy: 'date DESC',
    );
    return res.isNotEmpty
        ? res.map((m) => AnalysisModel.fromMap(m)).toList()
        : [];
  }

  Future<List<AnalysisModel>> getAllAnalysisForUser(int userId) async {
    final db = _database!;
    final res = await db.query(
      'analysis',
      where: 'userId = ?',
      whereArgs: [userId],
      orderBy: 'date DESC',
    );
    return res.isNotEmpty
        ? res.map((m) => AnalysisModel.fromMap(m)).toList()
        : [];
  }
}
