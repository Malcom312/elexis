import 'package:elexis/services/student_roster_excel.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> _book(List<List<String>> rows) {
  final excel = Excel.createExcel();
  final sheet = excel['Estudiantes'];
  excel.delete('Sheet1');
  for (var r = 0; r < rows.length; r++) {
    for (var c = 0; c < rows[r].length; c++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r))
          .value = TextCellValue(rows[r][c]);
    }
  }
  final bytes = excel.encode();
  expect(bytes, isNotNull);
  return bytes!;
}

void main() {
  test('lee encabezados en español y omite filas sin nombre', () {
    final result = parseStudentRoster(
      _book([
        ['Nombre', 'Apellidos', 'Edad', 'Grado', 'Género'],
        ['Ana', 'Ruiz', '6', 'Transición', 'Femenino'],
        ['', 'Sin nombre', '7', '1', 'M'],
        ['Luis', 'Paz', '', '1', 'niño'],
        ['Eva', 'Soto', '90', '1', 'F'],
      ]),
    );

    expect(result.skipped, 1);
    expect(result.invalidAge, 1);
    expect(result.students, hasLength(2));
    expect(result.students.first.name, 'Ana');
    expect(result.students.first.apellidos, 'Ruiz');
    expect(result.students.first.age, 6);
    expect(result.students.first.grade, 'Transición');
    expect(result.students.first.gender, 'femenino');
    expect(result.students.last.age, isNull);
    expect(result.students.last.gender, 'masculino');
  });

  test('acepta columnas en otro orden', () {
    final result = parseStudentRoster(
      _book([
        ['grado', 'nombre', 'sexo'],
        ['2', 'Marta', 'mujer'],
      ]),
    );
    expect(result.students.single.name, 'Marta');
    expect(result.students.single.grade, '2');
    expect(result.students.single.gender, 'femenino');
  });
}
