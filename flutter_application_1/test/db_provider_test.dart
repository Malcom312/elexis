import 'package:elexis/db/db_provider.dart';
import 'package:elexis/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> _createSchema(Database db) async {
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
}

void main() {
  late Database db;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 5,
      onCreate: (database, _) => _createSchema(database),
    );
    DBProvider.db.bindDatabaseForTest(db);
  });

  tearDown(() async {
    DBProvider.db.resetForTest();
    await db.close();
  });

  test('guarda usuario, curso, alumno y análisis', () async {
    final userId = await DBProvider.db.insertUser(
      UserModel(name: 'Ana', email: 'ana@colegio.edu'),
    );
    final courseId = await DBProvider.db.insertCourse(
      CourseModel(userId: userId, name: 'Primero A'),
    );
    final studentId = await DBProvider.db.insertStudent(
      StudentModel(
        courseId: courseId,
        userId: userId,
        name: 'Luis',
        apellidos: 'Gómez',
        grade: '1',
        sharedStudentKey: 'luis_gomez_1',
      ),
    );
    await DBProvider.db.insertAnalysis(
      AnalysisModel(
        studentId: studentId,
        userId: userId,
        date: '2026-10-18',
        result: 'DISGREGACION (automatico)',
      ),
    );

    final students = await DBProvider.db.getStudentsByCourse(courseId);
    final analyses = await DBProvider.db.getAllAnalysisForUser(userId);
    expect(students.single.name, 'Luis');
    expect(students.single.sharedStudentKey, 'luis_gomez_1');
    expect(analyses.single.result, contains('DISGREGACION'));
  });

  test('upsert no duplica un curso con el mismo firestoreId', () async {
    final userId = await DBProvider.db.insertUser(
      UserModel(name: 'Ana', email: 'ana@colegio.edu'),
    );
    final first = await DBProvider.db.upsertCourseFromRemote(
      CourseModel(userId: userId, name: 'A', firestoreId: 'fs1'),
    );
    final second = await DBProvider.db.upsertCourseFromRemote(
      CourseModel(userId: userId, name: 'A actualizado', firestoreId: 'fs1'),
    );
    final courses = await DBProvider.db.getCoursesForUser(userId);
    expect(courses, hasLength(1));
    expect(first.id, second.id);
    expect(courses.single.name, 'A actualizado');
  });

  test('borrar un curso elimina alumnos y análisis', () async {
    final userId = await DBProvider.db.insertUser(
      UserModel(name: 'Ana', email: 'ana@colegio.edu'),
    );
    final courseId = await DBProvider.db.insertCourse(
      CourseModel(userId: userId, name: 'Grupo'),
    );
    final studentId = await DBProvider.db.insertStudent(
      StudentModel(courseId: courseId, userId: userId, name: 'Luis'),
    );
    await DBProvider.db.insertAnalysis(
      AnalysisModel(
        studentId: studentId,
        userId: userId,
        date: '2026-10-18',
        result: 'OMISION',
      ),
    );
    await DBProvider.db.deleteCourse(courseId);
    expect(await DBProvider.db.getCoursesForUser(userId), isEmpty);
    expect(await DBProvider.db.getAllAnalysisForUser(userId), isEmpty);
  });
}
