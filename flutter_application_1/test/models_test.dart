import 'package:elexis/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('UserModel', () {
    test('usa rol docente por defecto y lo recupera del mapa', () {
      final user = UserModel(name: 'Ana', email: 'ana@colegio.edu');
      expect(user.role, 'docente');
      expect(UserModel.fromMap(user.toMap()).role, 'docente');
    });

    test('conserva el rol admin', () {
      final user = UserModel(
        id: 1,
        name: 'Admin',
        email: 'admin@elexis.local',
        role: 'admin',
      );
      expect(UserModel.fromMap(user.toMap()).role, 'admin');
    });
  });

  group('StudentModel', () {
    test('arma el nombre completo', () {
      final student = StudentModel(
        courseId: 1,
        userId: 1,
        name: 'Lucía',
        apellidos: 'Pérez',
      );
      expect(student.fullDisplayName, 'Lucía Pérez');
    });

    test('usa Sin nombre si ambos campos están vacíos', () {
      final student = StudentModel(courseId: 1, userId: 1, name: '  ');
      expect(student.fullDisplayName, 'Sin nombre');
    });

    test('traduce género antiguo y actual', () {
      expect(
        StudentModel(courseId: 1, userId: 1, name: 'A', gender: 'nina')
            .genderLabel,
        'Femenino',
      );
      expect(
        StudentModel(courseId: 1, userId: 1, name: 'A', gender: 'masculino')
            .genderLabel,
        'Masculino',
      );
      expect(
        StudentModel(courseId: 1, userId: 1, name: 'A', gender: 'otro')
            .genderLabel,
        '',
      );
    });

    test('round-trip del mapa incluye clave compartida', () {
      final student = StudentModel(
        id: 4,
        courseId: 2,
        userId: 9,
        name: 'Mario',
        apellidos: 'López',
        age: 7,
        grade: '1',
        gender: 'masculino',
        sharedStudentKey: 'mario_lopez_1',
      );
      final copy = StudentModel.fromMap(student.toMap());
      expect(copy.sharedStudentKey, 'mario_lopez_1');
      expect(copy.age, 7);
      expect(copy.grade, '1');
    });
  });

  group('CourseModel y AnalysisModel', () {
    test('serializan curso con firestoreId', () {
      final course = CourseModel(
        id: 3,
        userId: 1,
        name: 'Primero A',
        description: 'Grupo mañana',
        firestoreId: 'abc',
      );
      expect(CourseModel.fromMap(course.toMap()).firestoreId, 'abc');
    });

    test('serializa un análisis', () {
      final analysis = AnalysisModel(
        studentId: 1,
        userId: 1,
        date: '2026-10-18T10:00:00.000',
        result: 'OMISION (automatico)',
        imagePath: '/tmp/foto.jpg',
      );
      final copy = AnalysisModel.fromMap(analysis.toMap());
      expect(copy.result, contains('OMISION'));
      expect(copy.imagePath, '/tmp/foto.jpg');
    });
  });
}
