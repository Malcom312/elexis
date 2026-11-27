import 'package:elexis/services/diagnostico_decision.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DiagnosticoDecision', () {
    test('normaliza etiquetas con tildes o texto extra', () {
      expect(DiagnosticoDecision.normalizarEtiqueta('Omisión (78%)'), 'OMISION');
      expect(
        DiagnosticoDecision.normalizarEtiqueta('CONTAMINACION [REGLAS]'),
        'CONTAMINACION',
      );
    });

    test('acepta coincidencia de regla e IA', () {
      final decision = DiagnosticoDecision.decidirModoMixto(
        prediccionIa: const PrediccionIaInput(
          diagnostico: 'OMISION',
          confianza: 0.62,
          margen: 0.10,
        ),
        iaDiceDisgregacion: false,
        iaConfiableFlag: true,
        mejorRegla: const ResultadoReglaInput(
          diagnostico: 'OMISION',
          confianza: 0.80,
        ),
      );
      expect(decision.fuente, MixtoFuente.reglas);
    });

    test('pide revisión si la evidencia es débil', () {
      final decision = DiagnosticoDecision.decidirModoMixto(
        prediccionIa: const PrediccionIaInput(
          diagnostico: 'SOLDADURA',
          confianza: 0.40,
          margen: 0.01,
        ),
        iaDiceDisgregacion: false,
        iaConfiableFlag: false,
        mejorRegla: null,
      );
      expect(decision.fuente, MixtoFuente.revision);
    });

    test('no clasifica si no hay escritura detectable', () {
      final decision = DiagnosticoDecision.decidirModoMixto(
        prediccionIa: const PrediccionIaInput(
          diagnostico: 'SOLDADURA',
          confianza: 0.95,
          margen: 0.40,
        ),
        iaDiceDisgregacion: false,
        iaConfiableFlag: true,
        mejorRegla: null,
        hayEscrituraUtil: false,
      );
      expect(decision.fuente, MixtoFuente.revision);
      expect(decision.registrarIa, isFalse);
    });

    test('usa la IA cuando es confiable y no hay regla', () {
      final decision = DiagnosticoDecision.decidirModoMixto(
        prediccionIa: const PrediccionIaInput(
          diagnostico: 'CONTAMINACION',
          confianza: 0.80,
          margen: 0.20,
        ),
        iaDiceDisgregacion: false,
        iaConfiableFlag: true,
        mejorRegla: null,
      );
      expect(decision.fuente, MixtoFuente.ia);
      expect(decision.iaConfiable, isTrue);
    });

    test('una regla fuerte salva un margen de IA bajo', () {
      final decision = DiagnosticoDecision.decidirMargenInsuficiente(
        prediccionIa: const PrediccionIaInput(
          diagnostico: 'OMISION',
          confianza: 0.70,
          margen: 0.01,
        ),
        regla: const ResultadoReglaInput(
          diagnostico: 'OMISION',
          confianza: 0.85,
        ),
      );
      expect(decision.fuente, MixtoFuente.reglas);
    });

    test('una soldadura clara gana aunque la IA diga contaminación', () {
      final decision = DiagnosticoDecision.decidirModoMixto(
        prediccionIa: const PrediccionIaInput(
          diagnostico: 'CONTAMINACION',
          confianza: 0.82,
          margen: 0.20,
        ),
        iaDiceDisgregacion: false,
        iaConfiableFlag: true,
        mejorRegla: const ResultadoReglaInput(
          diagnostico: 'SOLDADURA',
          confianza: 0.94,
        ),
      );
      expect(decision.fuente, MixtoFuente.reglas);
    });

    test('prioriza una regla fuerte si la IA no es confiable', () {
      final decision = DiagnosticoDecision.decidirModoMixto(
        prediccionIa: const PrediccionIaInput(
          diagnostico: 'CONTAMINACION',
          confianza: 0.52,
          margen: 0.03,
        ),
        iaDiceDisgregacion: false,
        iaConfiableFlag: false,
        mejorRegla: const ResultadoReglaInput(
          diagnostico: 'SOLDADURA',
          confianza: 0.90,
        ),
      );
      expect(decision.fuente, MixtoFuente.reglas);
    });
  });
}
