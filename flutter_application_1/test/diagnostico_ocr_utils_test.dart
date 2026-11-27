import 'package:elexis/services/diagnostico_ocr_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DiagnosticoOcrUtils', () {
    test('limpia signos y espacios del texto OCR', () {
      expect(DiagnosticoOcrUtils.normalizarTexto('  Casa!!  '), 'casa');
      expect(DiagnosticoOcrUtils.normalizarTexto('El  gato.'), 'el gato');
    });

    test('marca ruido si no hay palabras usables', () {
      expect(DiagnosticoOcrUtils.esTextoRuido(''), isTrue);
      expect(DiagnosticoOcrUtils.esTextoRuido('a'), isTrue);
      expect(DiagnosticoOcrUtils.esTextoRuido('casa'), isFalse);
    });

    test('no trata una foto sin letras como escritura', () {
      expect(DiagnosticoOcrUtils.esEscrituraUtil(''), isFalse);
      expect(DiagnosticoOcrUtils.esEscrituraUtil('a'), isFalse);
      expect(DiagnosticoOcrUtils.esEscrituraUtil('iii'), isFalse);
      expect(DiagnosticoOcrUtils.esEscrituraUtil('www'), isFalse);
    });

    test('acepta un párrafo corto o una soldadura típica', () {
      expect(DiagnosticoOcrUtils.esEscrituraUtil('casa'), isTrue);
      expect(DiagnosticoOcrUtils.esEscrituraUtil('ca sa'), isTrue);
      expect(DiagnosticoOcrUtils.esEscrituraUtil('elgato'), isTrue);
    });

    test('un párrafo corto no es hoja completa', () {
      expect(
        DiagnosticoOcrUtils.esHojaCompleta(
          palabras: 30,
          imageSize: const Size(1200, 1600),
        ),
        isFalse,
      );
    });

    test('muchas palabras piden acercarse al párrafo', () {
      expect(
        DiagnosticoOcrUtils.esHojaCompleta(
          palabras: 130,
          imageSize: const Size(1200, 1600),
        ),
        isTrue,
      );
    });
  });
}
