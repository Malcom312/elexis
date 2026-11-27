import 'package:elexis/config/admin_config.dart';
import 'package:elexis/models/models.dart';
import 'package:elexis/services/elexis_cloud_repository.dart';
import 'package:elexis/services/stats_aggregator.dart';
import 'package:elexis/theme/diagnosis_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

AnalysisModel _a(String result) {
  return AnalysisModel(
    studentId: 1,
    userId: 1,
    date: '2026-01-01',
    result: result,
  );
}

void main() {
  group('StatsAggregator', () {
    test('cuenta las cuatro clases y descarta vacíos', () {
      final counts = StatsAggregator.countByError([
        _a('OMISION (automatico)'),
        _a('OMISIÓN 70%'),
        _a('SOLDADURA [REGLAS]'),
        _a('CORRECTO / NO CLASIFICADO'),
      ]);
      expect(counts['Omisión'], 2);
      expect(counts['Soldadura'], 1);
      expect(counts.containsKey('Contaminación'), isFalse);
    });
  });

  group('ElexisCloudRepository keys', () {
    test('arma una clave estable del alumno', () {
      expect(
        ElexisCloudRepository.buildSharedStudentKey(
          name: 'María',
          apellidos: 'López-Díaz',
          grade: '1°',
        ),
        'mara_lpezdaz_1',
      );
    });

    test('limpia un guion de apellidos vacíos', () {
      final keys = ElexisCloudRepository.historyKeys(
        name: 'Ana',
        apellidos: '—',
        grade: 'preescolar',
      );
      expect(keys, contains('ana__preescolar'));
    });

    test('reconoce a la misma persona ignorando mayúsculas', () {
      final a = StudentModel(
        courseId: 1,
        userId: 1,
        name: 'Pedro',
        apellidos: 'Ruiz',
      );
      final b = StudentModel(
        courseId: 2,
        userId: 9,
        name: 'pedro',
        apellidos: 'ruiz',
      );
      expect(ElexisCloudRepository.samePerson(a, b), isTrue);
    });
  });

  group('AdminConfig', () {
    test('acepta el correo de administración', () {
      final user = UserModel(name: 'A', email: 'Admin@elexis.local');
      expect(AdminConfig.isAdminUser(user), isTrue);
    });

    test('acepta el correo de amgellopes', () {
      final user = UserModel(name: 'A', email: 'Amgellopes420@gmail.com');
      expect(AdminConfig.isAdminUser(user), isTrue);
    });

    test('acepta el rol admin aunque el correo sea otro', () {
      final user = UserModel(
        name: 'A',
        email: 'docente@colegio.edu',
        role: 'admin',
      );
      expect(AdminConfig.isAdminUser(user), isTrue);
    });

    test('un docente no entra al panel', () {
      final user = UserModel(name: 'A', email: 'ana@colegio.edu');
      expect(AdminConfig.isAdminUser(user), isFalse);
    });
  });

  group('DiagnosisColors', () {
    test('devuelve etiqueta corta y color distinto por clase', () {
      expect(DiagnosisColors.shortLabel('OMISION (80%)'), 'OMISIÓN');
      expect(
        DiagnosisColors.shortLabel('REVISION MANUAL REQUERIDA'),
        'REVISIÓN',
      );
      expect(
        DiagnosisColors.shortLabel('SIN ESCRITURA DETECTADA'),
        'Sin escritura',
      );
      expect(
        DiagnosisColors.shortLabel('ACERCATE AL PARRAFO'),
        'Acércate al párrafo',
      );
      expect(
        DiagnosisColors.colorFor('OMISION'),
        isNot(DiagnosisColors.colorFor('SOLDADURA')),
      );
      expect(DiagnosisColors.colorFor('OMISION'), const Color(0xFFE07240));
    });
  });
}
