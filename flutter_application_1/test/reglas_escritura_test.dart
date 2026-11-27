import 'package:elexis/services/diagnostico_ocr_utils.dart';
import 'package:elexis/services/reglas_escritura.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ReglasEscritura', () {
    test('detecta soldadura en elgato', () {
      final hallazgos = ReglasEscritura.detectarEnLinea('elgato');
      expect(hallazgos, isNotEmpty);
      expect(hallazgos.first.tipo, 'SOLDADURA');
    });

    test('une el y gato pegados como soldadura', () {
      expect(ReglasEscritura.puntajeParPegado('el', 'gato'), greaterThan(0.85));
    });

    test('no une el y gato si se evalúan por separado con espacio', () {
      final hallazgos = ReglasEscritura.detectarEnLinea('el gato');
      expect(hallazgos.any((h) => h.tipo == 'SOLDADURA'), isFalse);
    });

    test('detecta soldadura en micasa', () {
      final hallazgos = ReglasEscritura.detectarEnLinea('micasa');
      expect(hallazgos.any((h) => h.tipo == 'SOLDADURA'), isTrue);
    });

    test('detecta disgregación en ca sa', () {
      final hallazgos = ReglasEscritura.detectarEnLinea('ca sa');
      expect(hallazgos.any((h) => h.tipo == 'DISGREGACION'), isTrue);
    });

    test('no marca la casa como error', () {
      final hallazgos = ReglasEscritura.detectarEnLinea('la casa');
      expect(hallazgos, isEmpty);
    });

    test('detecta omisión cuando falta una letra', () {
      final hallazgos = ReglasEscritura.detectarEnLinea('csa');
      expect(hallazgos.any((h) => h.tipo == 'OMISION'), isTrue);
    });

    test('el parrafo de demo cubre las 4 clases', () {
      final texto = DiagnosticoOcrUtils.plegarParaReglas(
        'Hoy veo elgato junto a mi patio. El vive en la ca sa. Mama tiene un casaa. Yo veo un csa.',
      );
      final hallazgos = ReglasEscritura.detectarEnLinea(texto);
      expect(hallazgos.any((h) => h.tipo == 'SOLDADURA'), isTrue);
      expect(hallazgos.any((h) => h.tipo == 'DISGREGACION'), isTrue);
      expect(hallazgos.any((h) => h.tipo == 'CONTAMINACION'), isTrue);
      expect(hallazgos.any((h) => h.tipo == 'OMISION'), isTrue);
    });

    test('mas ejemplos de demo cubren las 4 clases', () {
      const ejemplos = <String, String>{
        'elgato': 'SOLDADURA',
        'elperro': 'SOLDADURA',
        'lamesa': 'SOLDADURA',
        'mimama': 'SOLDADURA',
        'mipapa': 'SOLDADURA',
        'laluna': 'SOLDADURA',
        'laflor': 'SOLDADURA',
        'ellibro': 'SOLDADURA',
        'miamigo': 'SOLDADURA',
        'laescuela': 'SOLDADURA',
        'elpato': 'SOLDADURA',
        'elauto': 'SOLDADURA',
        'micasa': 'SOLDADURA',
        'ca sa': 'DISGREGACION',
        'ga to': 'DISGREGACION',
        'pe rro': 'DISGREGACION',
        'me sa': 'DISGREGACION',
        'lu na': 'DISGREGACION',
        'fl or': 'DISGREGACION',
        'pa to': 'DISGREGACION',
        'li bro': 'DISGREGACION',
        'au to': 'DISGREGACION',
        'csa': 'OMISION',
        'gto': 'OMISION',
        'prro': 'OMISION',
        'msa': 'OMISION',
        'lna': 'OMISION',
        'lbro': 'OMISION',
        'casaa': 'CONTAMINACION',
        'gatoo': 'CONTAMINACION',
        'perrro': 'CONTAMINACION',
        'mesaa': 'CONTAMINACION',
        'libroo': 'CONTAMINACION',
        'mamaa': 'CONTAMINACION',
      };

      for (final entry in ejemplos.entries) {
        final hallazgos = ReglasEscritura.detectarEnLinea(
          DiagnosticoOcrUtils.plegarParaReglas(entry.key),
        );
        expect(
          hallazgos.any((h) => h.tipo == entry.value),
          isTrue,
          reason: '${entry.key} deberia ser ${entry.value}, fue $hallazgos',
        );
      }

      const parrafos = <String>[
        'Hoy veo elperro en lamesa. El come en la me sa. Papa tiene un gatoo. Yo veo un gto.',
        'Juego con miamigo en laescuela. Hay una fl or en el patio. Mama tiene un perrro. Yo veo un prro.',
        'Miro laluna y laflor. El nino usa un au to. Hay un libroo. Yo veo un lbro.',
        'Voy con mimama y mipapa. El pato esta en la lu na. Hay una mesaa. Yo veo un msa.',
      ];
      for (final parrafo in parrafos) {
        final hallazgos = ReglasEscritura.detectarEnLinea(
          DiagnosticoOcrUtils.plegarParaReglas(parrafo),
        );
        expect(hallazgos.any((h) => h.tipo == 'SOLDADURA'), isTrue, reason: parrafo);
        expect(hallazgos.any((h) => h.tipo == 'DISGREGACION'), isTrue, reason: parrafo);
        expect(hallazgos.any((h) => h.tipo == 'CONTAMINACION'), isTrue, reason: parrafo);
        expect(hallazgos.any((h) => h.tipo == 'OMISION'), isTrue, reason: parrafo);
      }
    });

    test('detecta contaminación por letra extra', () {
      final hallazgos = ReglasEscritura.detectarEnLinea('casaa');
      expect(hallazgos.any((h) => h.tipo == 'CONTAMINACION'), isTrue);
    });

    test('normaliza y luego detecta soldadura', () {
      final texto = DiagnosticoOcrUtils.plegarParaReglas('ElGato!');
      final hallazgos = ReglasEscritura.detectarEnLinea(texto);
      expect(hallazgos.any((h) => h.tipo == 'SOLDADURA'), isTrue);
    });

    test('Levenshtein de una letra extra es 1', () {
      expect(ReglasEscritura.distanciaLevenshtein('casa', 'casas'), 1);
      expect(ReglasEscritura.distanciaLevenshtein('casa', 'casa'), 0);
    });
  });
}
