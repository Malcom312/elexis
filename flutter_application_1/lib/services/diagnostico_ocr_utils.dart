import 'package:flutter/material.dart';

import 'lexico_escolar.dart';

/// Decide si la foto tiene un párrafo escolar antes de llamar al modelo.
/// Vacío, rayas o una letra suelta = no hay escritura. 120+ palabras = hoja completa.
abstract final class DiagnosticoOcrUtils {
  static const int maxPalabrasParrafo = 120;

  static String normalizarTexto(String texto) {
    final String soloLetrasYEspacios = texto.toLowerCase().replaceAll(
      RegExp(r'[^a-záéíóúñü\s]'),
      '',
    );
    return soloLetrasYEspacios.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static bool esTextoRuido(String textoNormalizado) {
    if (textoNormalizado.isEmpty) {
      return true;
    }
    final List<String> tokens = textoNormalizado
        .split(' ')
        .where((String t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) {
      return true;
    }
    return !tokens.any((String t) => t.length >= 2 && t.length <= 28);
  }

  /// Distingue un párrafo escolar de OCR vacío, un gato o rayas del cuaderno.
  static bool esEscrituraUtil(String textoNormalizado) {
    if (esTextoRuido(textoNormalizado)) {
      return false;
    }
    final String plegado = LexicoEscolar.plegar(textoNormalizado);
    final List<String> tokens = plegado
        .split(' ')
        .where((String t) => t.isNotEmpty)
        .toList();
    if (tokens.any(LexicoEscolar.esPalabraCompleta) ||
        tokens.any(LexicoEscolar.pareceFormaLexica)) {
      return true;
    }
    final List<String> conVocal = tokens
        .where(
          (String t) => t.length >= 2 && RegExp(r'[aeiou]').hasMatch(t),
        )
        .toList();
    if (conVocal.length >= 2) {
      return true;
    }
    final String letras = plegado.replaceAll(RegExp(r'[^a-z]'), '');
    final int unicas = letras.split('').toSet().length;
    return letras.length >= 4 && unicas >= 3 && conVocal.isNotEmpty;
  }

  /// Una hoja completa no se clasifica: pide acercarse al párrafo.
  static bool esHojaCompleta({
    required int palabras,
    required Size imageSize,
    Rect? bloque,
  }) {
    if (palabras < maxPalabrasParrafo) {
      return false;
    }
    if (bloque == null) {
      return palabras >= maxPalabrasParrafo;
    }
    final double areaFoto = imageSize.width * imageSize.height;
    if (areaFoto <= 0) {
      return true;
    }
    final double cobertura = (bloque.width * bloque.height) / areaFoto;
    return cobertura > 0.72 || palabras >= 180;
  }

  static String plegarParaReglas(String texto) {
    return LexicoEscolar.plegar(normalizarTexto(texto));
  }
}
