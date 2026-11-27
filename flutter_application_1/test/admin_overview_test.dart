import 'package:elexis/pages/admin_panel_page.dart';
import 'package:elexis/services/admin_overview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

AdminDiagnosticRecord _record({
  required String student,
  required String teacher,
  required String diagnosis,
  required DateTime at,
}) {
  return AdminDiagnosticRecord(
    studentKey: student.toLowerCase(),
    studentName: student,
    teacherName: teacher,
    diagnosis: diagnosis,
    confidence: 0.8,
    source: 'REGLAS',
    at: at,
    evidenceCount: 1,
    hasPhoto: true,
  );
}

void main() {
  final now = DateTime(2026, 10, 28, 15);

  test('el periodo deja fuera los diagnósticos viejos', () {
    final records = [
      _record(
        student: 'Ana',
        teacher: 'Marta',
        diagnosis: 'OMISION',
        at: now,
      ),
      _record(
        student: 'Luis',
        teacher: 'Pedro',
        diagnosis: 'SOLDADURA',
        at: now.subtract(const Duration(days: 40)),
      ),
    ];

    final today = filterAdminRecords(
      records,
      period: AdminPeriod.today,
      now: now,
    );
    expect(today.map((r) => r.studentName), ['Ana']);
    expect(
      countAdminPeriod(records, AdminPeriod.month, now: now),
      1,
    );
  });

  test('profesor y diagnóstico se pueden combinar', () {
    final records = [
      _record(
        student: 'Ana',
        teacher: 'Marta',
        diagnosis: 'OMISION',
        at: now,
      ),
      _record(
        student: 'Luis',
        teacher: 'Marta',
        diagnosis: 'SOLDADURA',
        at: now,
      ),
    ];
    final filtered = filterAdminRecords(
      records,
      teacher: 'Marta',
      diagnosisLabel: 'OMISIÓN',
      now: now,
    );
    expect(filtered, hasLength(1));
    expect(filtered.single.studentName, 'Ana');
  });

  testWidgets('elegir Hoy oculta los diagnósticos de otro día', (tester) async {
    final overview = AdminOverview.build(
      now: DateTime.now(),
      courses: const [],
      records: [
        _record(
          student: 'Ana',
          teacher: 'Marta',
          diagnosis: 'OMISION',
          at: DateTime.now(),
        ),
        _record(
          student: 'Luis',
          teacher: 'Pedro',
          diagnosis: 'SOLDADURA',
          at: DateTime.now().subtract(const Duration(days: 40)),
        ),
      ],
    );

    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AdminPanelBody(overview: overview)),
      ),
    );

    expect(find.text('Luis'), findsWidgets);
    await tester.tap(find.textContaining('Hoy ·'));
    await tester.pumpAndSettle();
    expect(find.text('Luis'), findsNothing);
    expect(find.text('Ana'), findsWidgets);
  });
}
