import 'package:flutter/material.dart';

/// Colores y etiquetas cortas de los diagnósticos lecto-escritos.
abstract final class DiagnosisColors {
  static Color colorFor(String raw) {
    final error = raw.toUpperCase();
    if (error.contains('ACERCATE') || error.contains('LARGA')) {
      return const Color(0xFFF9A825);
    }
    if (error.contains('SIN ESCRITURA') || error.contains('SIN TEXTO')) {
      return const Color(0xFF546E7A);
    }
    if (error.contains('OMISION')) return const Color(0xFFE07240);
    if (error.contains('CONTAMINACION')) return const Color(0xFFC62828);
    if (error.contains('DISGREGACION')) return const Color(0xFF1565C0);
    if (error.contains('SOLDADURA')) return const Color(0xFF6A1B9A);
    if (error.contains('CORRECTO')) return const Color(0xFF2A5244);
    return const Color(0xFF2A5244);
  }

  static String shortLabel(String raw) {
    final error = raw.toUpperCase();
    if (error.contains('OMISION')) return 'OMISIÓN';
    if (error.contains('CONTAMINACION')) return 'CONTAMINACIÓN';
    if (error.contains('DISGREGACION')) return 'DISGREGACIÓN';
    if (error.contains('SOLDADURA')) return 'SOLDADURA';
    if (error.contains('ACERCATE') || error.contains('LARGA')) {
      return 'Acércate al párrafo';
    }
    if (error.contains('SIN ESCRITURA') || error.contains('SIN TEXTO')) {
      return 'Sin escritura';
    }
    if (error.contains('REVISION')) return 'REVISIÓN';
    if (error.contains('CORRECTO')) return 'CORRECTO';
    final cut = raw.split('(').first.split('·').first.trim();
    return cut.isEmpty ? raw : cut;
  }
}
