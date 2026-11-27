import 'package:excel/excel.dart';

import 'primary_age.dart';

/// Una fila lista para crear un estudiante.
class RosterStudentRow {
  final String name;
  final String apellidos;
  final int? age;
  final String grade;
  final String gender;

  const RosterStudentRow({
    required this.name,
    required this.apellidos,
    required this.age,
    required this.grade,
    required this.gender,
  });
}

class RosterParseResult {
  final List<RosterStudentRow> students;
  final int skipped;
  final int invalidAge;

  const RosterParseResult({
    required this.students,
    required this.skipped,
    this.invalidAge = 0,
  });
}

/// Lee un .xlsx. La primera fila puede ser encabezado:
/// nombre, apellidos, edad, grado, genero.
RosterParseResult parseStudentRoster(List<int> bytes) {
  if (bytes.isEmpty) {
    throw const FormatException('El archivo está vacío.');
  }
  final book = Excel.decodeBytes(bytes);
  if (book.tables.isEmpty) {
    throw const FormatException('El Excel no tiene hojas.');
  }
  final sheet = book.tables[book.tables.keys.first];
  if (sheet == null || sheet.rows.isEmpty) {
    throw const FormatException('La hoja está vacía.');
  }

  final matrix = sheet.rows
      .map((row) => row.map(_cellText).toList())
      .where((row) => row.any((cell) => cell.isNotEmpty))
      .toList();
  if (matrix.isEmpty) {
    throw const FormatException('No hay filas con datos.');
  }

  final header = _headerIndex(matrix.first);
  final dataRows = header.isHeader ? matrix.skip(1) : matrix;
  final students = <RosterStudentRow>[];
  var skipped = 0;
  var invalidAge = 0;
  for (final row in dataRows) {
    final name = _at(row, header.name).trim();
    if (name.isEmpty) {
      skipped++;
      continue;
    }
    final ageRaw = _at(row, header.age).trim();
    final age = _age(ageRaw);
    if (ageRaw.isNotEmpty && !PrimaryAge.allows(age)) {
      invalidAge++;
      continue;
    }
    students.add(
      RosterStudentRow(
        name: name,
        apellidos: _at(row, header.surname).trim(),
        age: age,
        grade: _at(row, header.grade).trim(),
        gender: _gender(_at(row, header.gender)),
      ),
    );
  }
  if (students.isEmpty) {
    if (invalidAge > 0) {
      throw FormatException(
        'La edad debe estar entre ${PrimaryAge.min} y ${PrimaryAge.max} años.',
      );
    }
    throw const FormatException(
      'No encontré estudiantes. Usa columnas nombre, apellidos, edad, grado y genero.',
    );
  }
  return RosterParseResult(
    students: students,
    skipped: skipped,
    invalidAge: invalidAge,
  );
}

class _HeaderIndex {
  final bool isHeader;
  final int name;
  final int surname;
  final int age;
  final int grade;
  final int gender;

  const _HeaderIndex({
    required this.isHeader,
    required this.name,
    required this.surname,
    required this.age,
    required this.grade,
    required this.gender,
  });
}

_HeaderIndex _headerIndex(List<String> first) {
  final labels = first.map(_norm).toList();
  int? find(bool Function(String) test) {
    final index = labels.indexWhere(test);
    return index < 0 ? null : index;
  }

  final name = find(
    (s) => s == 'nombre' || s == 'nombres' || s == 'name',
  );
  if (name == null) {
    return const _HeaderIndex(
      isHeader: false,
      name: 0,
      surname: 1,
      age: 2,
      grade: 3,
      gender: 4,
    );
  }
  return _HeaderIndex(
    isHeader: true,
    name: name,
    surname: find(
          (s) => s == 'apellidos' || s == 'apellido' || s == 'surname',
        ) ??
        1,
    age: find((s) => s == 'edad' || s == 'age') ?? 2,
    grade: find((s) => s == 'grado' || s == 'curso' || s == 'grade') ?? 3,
    gender: find(
          (s) => s == 'genero' || s == 'sexo' || s == 'gender',
        ) ??
        4,
  );
}

String _at(List<String> row, int index) {
  if (index < 0 || index >= row.length) return '';
  return row[index];
}

int? _age(String raw) {
  if (raw.isEmpty) return null;
  final normalized = raw.replaceAll(',', '.');
  final asInt = int.tryParse(normalized);
  if (asInt != null) return asInt;
  final asDouble = double.tryParse(normalized);
  if (asDouble == null) return null;
  return asDouble.round();
}

String _gender(String raw) {
  final value = _norm(raw);
  if (value.isEmpty || value.startsWith('no')) return 'no_especificar';
  if (value == 'f' ||
      value.startsWith('fem') ||
      value == 'mujer' ||
      value == 'nina') {
    return 'femenino';
  }
  if (value == 'm' ||
      value.startsWith('mas') ||
      value == 'hombre' ||
      value == 'nino') {
    return 'masculino';
  }
  return 'no_especificar';
}

String _cellText(Data? cell) {
  final value = cell?.value;
  if (value == null) return '';
  if (value is TextCellValue) return value.value.toString().trim();
  if (value is IntCellValue) return value.value.toString();
  if (value is DoubleCellValue) {
    final number = value.value;
    if (number == number.roundToDouble()) return number.round().toString();
    return number.toString();
  }
  if (value is BoolCellValue) return value.value ? 'si' : 'no';
  return value.toString().trim();
}

String _norm(String raw) {
  return raw
      .trim()
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ü', 'u')
      .replaceAll('ñ', 'n');
}
