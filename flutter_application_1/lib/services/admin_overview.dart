import '../theme/diagnosis_colors.dart';

/// Un diagnóstico compartido, ya sin tipos de Firestore.
class AdminDiagnosticRecord {
  final String studentKey;
  final String studentName;
  final String teacherName;
  final String teacherUid;
  final String diagnosis;
  final double confidence;
  final String source;
  final DateTime? at;
  final int evidenceCount;
  final bool hasPhoto;

  const AdminDiagnosticRecord({
    required this.studentKey,
    required this.studentName,
    required this.teacherName,
    this.teacherUid = '',
    required this.diagnosis,
    required this.confidence,
    required this.source,
    required this.at,
    required this.evidenceCount,
    required this.hasPhoto,
  });

  String get diagnosisLabel => DiagnosisColors.shortLabel(diagnosis);

  String get sourceLabel {
    final raw = source.trim();
    if (raw.isEmpty) return 'Sin fuente';
    return raw.toUpperCase();
  }
}

class AdminTeacherRow {
  final String name;
  final int diagnoses;
  final int students;
  final DateTime? lastAt;
  final double avgConfidence;
  final String topDiagnosis;

  const AdminTeacherRow({
    required this.name,
    required this.diagnoses,
    required this.students,
    required this.lastAt,
    required this.avgConfidence,
    required this.topDiagnosis,
  });
}

class AdminStudentRow {
  final String key;
  final String name;
  final int diagnoses;
  final int teachers;
  final DateTime? lastAt;
  final String latestDiagnosis;
  final double latestConfidence;
  final String latestTeacher;
  final bool latestHasPhoto;

  const AdminStudentRow({
    required this.key,
    required this.name,
    required this.diagnoses,
    required this.teachers,
    required this.lastAt,
    required this.latestDiagnosis,
    required this.latestConfidence,
    required this.latestTeacher,
    required this.latestHasPhoto,
  });
}

class AdminCourseRow {
  final String name;
  final String detail;
  final int students;

  const AdminCourseRow({
    required this.name,
    required this.detail,
    required this.students,
  });
}

enum AdminPeriod { all, today, week, month }

/// Recorta la lista según periodo, profesor y tipo de diagnóstico.
List<AdminDiagnosticRecord> filterAdminRecords(
  List<AdminDiagnosticRecord> records, {
  AdminPeriod period = AdminPeriod.all,
  String? teacher,
  String? diagnosisLabel,
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final todayStart = DateTime(clock.year, clock.month, clock.day);
  DateTime? from;
  switch (period) {
    case AdminPeriod.all:
      from = null;
    case AdminPeriod.today:
      from = todayStart;
    case AdminPeriod.week:
      from = todayStart.subtract(const Duration(days: 6));
    case AdminPeriod.month:
      from = todayStart.subtract(const Duration(days: 29));
  }
  final teacherQuery = teacher?.trim();
  final diagnosisQuery = diagnosisLabel?.trim();
  return records.where((record) {
    if (teacherQuery != null &&
        teacherQuery.isNotEmpty &&
        record.teacherName != teacherQuery) {
      return false;
    }
    if (diagnosisQuery != null &&
        diagnosisQuery.isNotEmpty &&
        record.diagnosisLabel != diagnosisQuery) {
      return false;
    }
    if (from == null) return true;
    final at = record.at?.toLocal();
    if (at == null) return false;
    return !at.isBefore(from);
  }).toList();
}

int countAdminPeriod(
  List<AdminDiagnosticRecord> records,
  AdminPeriod period, {
  DateTime? now,
}) {
  return filterAdminRecords(records, period: period, now: now).length;
}

/// Resumen del colegio a partir de los diagnósticos compartidos.
class AdminOverview {
  final List<AdminDiagnosticRecord> records;
  final List<AdminTeacherRow> teachers;
  final List<AdminStudentRow> students;
  final List<AdminCourseRow> courses;
  final Map<String, int> byDiagnosis;
  final Map<String, int> bySource;
  final int today;
  final int last7Days;
  final int previous7Days;
  final int withPhoto;
  final double avgConfidence;

  const AdminOverview({
    required this.records,
    required this.teachers,
    required this.students,
    required this.courses,
    required this.byDiagnosis,
    required this.bySource,
    required this.today,
    required this.last7Days,
    required this.previous7Days,
    required this.withPhoto,
    required this.avgConfidence,
  });

  int get diagnoses => records.length;
  int get teacherCount => teachers.length;
  int get studentCount => students.length;
  int get rosterStudents =>
      courses.fold<int>(0, (sum, course) => sum + course.students);

  String get topDiagnosis {
    if (byDiagnosis.isEmpty) return 'Sin diagnósticos';
    return byDiagnosis.entries.first.key;
  }

  factory AdminOverview.build({
    required List<AdminDiagnosticRecord> records,
    required List<AdminCourseRow> courses,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final sorted = List<AdminDiagnosticRecord>.from(records)
      ..sort((a, b) {
        final ta = a.at?.millisecondsSinceEpoch ?? 0;
        final tb = b.at?.millisecondsSinceEpoch ?? 0;
        return tb.compareTo(ta);
      });

    final byDiagnosis = <String, int>{};
    final bySource = <String, int>{};
    var today = 0;
    var last7 = 0;
    var previous7 = 0;
    var withPhoto = 0;
    var confidenceSum = 0.0;

    final todayStart = DateTime(clock.year, clock.month, clock.day);
    final last7Start = todayStart.subtract(const Duration(days: 6));
    final previous7Start = todayStart.subtract(const Duration(days: 13));

    for (final record in sorted) {
      final label = record.diagnosisLabel;
      byDiagnosis[label] = (byDiagnosis[label] ?? 0) + 1;
      bySource[record.sourceLabel] = (bySource[record.sourceLabel] ?? 0) + 1;
      if (record.hasPhoto) withPhoto++;
      confidenceSum += _unitConfidence(record.confidence);
      final at = record.at?.toLocal();
      if (at == null) continue;
      if (!at.isBefore(todayStart)) {
        today++;
      }
      if (!at.isBefore(last7Start)) {
        last7++;
      } else if (!at.isBefore(previous7Start)) {
        previous7++;
      }
    }

    final diagnosisEntries = byDiagnosis.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final sourceEntries = bySource.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return AdminOverview(
      records: sorted,
      teachers: _teachersOf(sorted),
      students: _studentsOf(sorted),
      courses: courses,
      byDiagnosis: Map<String, int>.fromEntries(diagnosisEntries),
      bySource: Map<String, int>.fromEntries(sourceEntries),
      today: today,
      last7Days: last7,
      previous7Days: previous7,
      withPhoto: withPhoto,
      avgConfidence: sorted.isEmpty ? 0 : confidenceSum / sorted.length,
    );
  }

  static List<AdminTeacherRow> _teachersOf(List<AdminDiagnosticRecord> records) {
    final grouped = <String, List<AdminDiagnosticRecord>>{};
    for (final record in records) {
      grouped.putIfAbsent(record.teacherName, () => []).add(record);
    }
    final rows = grouped.entries.map((entry) {
      final items = entry.value;
      final students = items.map((e) => e.studentKey).toSet().length;
      final labels = <String, int>{};
      var sum = 0.0;
      for (final item in items) {
        labels[item.diagnosisLabel] = (labels[item.diagnosisLabel] ?? 0) + 1;
        sum += _unitConfidence(item.confidence);
      }
      final top = labels.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      return AdminTeacherRow(
        name: entry.key,
        diagnoses: items.length,
        students: students,
        lastAt: items.first.at,
        avgConfidence: sum / items.length,
        topDiagnosis: top.first.key,
      );
    }).toList()
      ..sort((a, b) {
        final byCount = b.diagnoses.compareTo(a.diagnoses);
        if (byCount != 0) return byCount;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return rows;
  }

  static List<AdminStudentRow> _studentsOf(List<AdminDiagnosticRecord> records) {
    final grouped = <String, List<AdminDiagnosticRecord>>{};
    for (final record in records) {
      final key = record.studentKey.trim().isEmpty
          ? record.studentName
          : record.studentKey;
      grouped.putIfAbsent(key, () => []).add(record);
    }
    final rows = grouped.entries.map((entry) {
      final items = entry.value;
      final latest = items.first;
      final teachers = items.map((e) => e.teacherName).toSet().length;
      final name = items
          .map((e) => e.studentName.trim())
          .firstWhere((n) => n.isNotEmpty, orElse: () => entry.key);
      return AdminStudentRow(
        key: entry.key,
        name: name,
        diagnoses: items.length,
        teachers: teachers,
        lastAt: latest.at,
        latestDiagnosis: latest.diagnosisLabel,
        latestConfidence: _unitConfidence(latest.confidence),
        latestTeacher: latest.teacherName,
        latestHasPhoto: latest.hasPhoto,
      );
    }).toList()
      ..sort((a, b) {
        final ta = a.lastAt?.millisecondsSinceEpoch ?? 0;
        final tb = b.lastAt?.millisecondsSinceEpoch ?? 0;
        return tb.compareTo(ta);
      });
    return rows;
  }
}

class AdminLists {
  final List<AdminTeacherRow> teachers;
  final List<AdminStudentRow> students;
  final List<AdminDiagnosticRecord> recent;

  const AdminLists({
    required this.teachers,
    required this.students,
    required this.recent,
  });

  factory AdminLists.filter(AdminOverview overview, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      return AdminLists(
        teachers: overview.teachers,
        students: overview.students,
        recent: overview.records,
      );
    }
    bool hit(String value) => value.toLowerCase().contains(q);
    return AdminLists(
      teachers: overview.teachers
          .where(
            (t) => hit(t.name) || hit(t.topDiagnosis),
          )
          .toList(),
      students: overview.students
          .where(
            (s) =>
                hit(s.name) ||
                hit(s.latestDiagnosis) ||
                hit(s.latestTeacher),
          )
          .toList(),
      recent: overview.records
          .where(
            (r) =>
                hit(r.studentName) ||
                hit(r.teacherName) ||
                hit(r.diagnosisLabel) ||
                hit(r.diagnosis),
          )
          .toList(),
    );
  }
}

double _unitConfidence(double raw) {
  if (raw.isNaN) return 0;
  if (raw > 1) return (raw / 100).clamp(0, 1).toDouble();
  return raw.clamp(0, 1).toDouble();
}

String formatAdminDate(DateTime? date) {
  if (date == null) return 'Sin fecha';
  const months = [
    'ene',
    'feb',
    'mar',
    'abr',
    'may',
    'jun',
    'jul',
    'ago',
    'sep',
    'oct',
    'nov',
    'dic',
  ];
  final local = date.toLocal();
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '${local.day} ${months[local.month - 1]} ${local.year} · $hh:$mm';
}

String formatPercent(double unit) => '${(unit * 100).round()}%';
