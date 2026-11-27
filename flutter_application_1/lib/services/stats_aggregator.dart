import '../models/models.dart';

/// Agrupa análisis guardados en las cuatro clases del prototipo.
abstract final class StatsAggregator {
  static const List<String> etiquetas = <String>[
    'Omisión',
    'Contaminación',
    'Disgregación',
    'Soldadura',
  ];

  static Map<String, int> countByError(Iterable<AnalysisModel> analyses) {
    final Map<String, int> counts = {
      for (final etiqueta in etiquetas) etiqueta: 0,
    };
    for (final a in analyses) {
      final upper = a.result
          .toUpperCase()
          .replaceAll('Á', 'A')
          .replaceAll('É', 'E')
          .replaceAll('Í', 'I')
          .replaceAll('Ó', 'O')
          .replaceAll('Ú', 'U')
          .replaceAll('Ñ', 'N');
      if (upper.contains('OMISION')) {
        counts['Omisión'] = counts['Omisión']! + 1;
      } else if (upper.contains('CONTAMINACION') || upper.contains('AÑADID')) {
        counts['Contaminación'] = counts['Contaminación']! + 1;
      } else if (upper.contains('DISGREGACION') || upper.contains('CONFUS')) {
        counts['Disgregación'] = counts['Disgregación']! + 1;
      } else if (upper.contains('SOLDADURA')) {
        counts['Soldadura'] = counts['Soldadura']! + 1;
      }
    }
    counts.removeWhere((_, count) => count == 0);
    return counts;
  }
}
