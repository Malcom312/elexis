/// Edad de primaria, incluida transición.
abstract final class PrimaryAge {
  static const int min = 5;
  static const int max = 12;

  static bool allows(int? age) => age == null || (age >= min && age <= max);

  /// Vacío es válido. Un número fuera de primaria no.
  static String? messageFor(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final age = int.tryParse(text);
    if (age == null || age < min || age > max) {
      return 'En primaria la edad va de $min a $max años';
    }
    return null;
  }
}
