/// Decide la clase o pide revisión manual.
/// Si la confianza es menor de 0,50 o el margen menor de 0,02, no impone la clase.
abstract final class DiagnosticoDecision {
  static const Map<String, double> umbralesIaPorClase = <String, double>{
    'OMISION': 0.50,
    'CONTAMINACION': 0.50,
    'DISGREGACION': 0.50,
    'SOLDADURA': 0.50,
  };
  static const Map<String, double> umbralesReglasPorClase = <String, double>{
    'OMISION': 0.68,
    'CONTAMINACION': 0.80,
    'DISGREGACION': 0.74,
    'SOLDADURA': 0.80,
  };
  static const double margenDecisionIa = 0.02;
  static const double umbralAutoConfianza = 0.50;
  static const double margenReglaSobreIa = 0.04;

  static String normalizarEtiqueta(String diagnostico) {
    final String texto = diagnostico
        .toUpperCase()
        .replaceAll('Á', 'A')
        .replaceAll('É', 'E')
        .replaceAll('Í', 'I')
        .replaceAll('Ó', 'O')
        .replaceAll('Ú', 'U')
        .replaceAll('Ñ', 'N');
    if (texto.contains('OMISION')) {
      return 'OMISION';
    }
    if (texto.contains('CONTAMINACION')) {
      return 'CONTAMINACION';
    }
    if (texto.contains('DISGREGACION')) {
      return 'DISGREGACION';
    }
    if (texto.contains('SOLDADURA')) {
      return 'SOLDADURA';
    }
    return texto;
  }

  static double umbralIaPara(String diagnostico) {
    return umbralesIaPorClase[normalizarEtiqueta(diagnostico)] ?? 0.75;
  }

  static double umbralReglaPara(String diagnostico) {
    return umbralesReglasPorClase[normalizarEtiqueta(diagnostico)] ?? 0.82;
  }

  static bool iaConfiable(PrediccionIaInput? prediccion) {
    if (prediccion == null) {
      return false;
    }
    return prediccion.confianza >= umbralIaPara(prediccion.diagnostico) &&
        prediccion.margen >= margenDecisionIa;
  }

  static bool reglasAportan({
    required ResultadoReglaInput? mejorRegla,
    required PrediccionIaInput? prediccionIa,
  }) {
    if (mejorRegla == null) {
      return false;
    }
    final double umbralRegla = umbralReglaPara(mejorRegla.diagnostico);
    if (mejorRegla.confianza < umbralRegla) {
      return false;
    }
    if (prediccionIa == null) {
      return true;
    }
    final String iaEtiqueta = normalizarEtiqueta(prediccionIa.diagnostico);
    final String reglaEtiqueta = normalizarEtiqueta(mejorRegla.diagnostico);
    if (reglaEtiqueta == iaEtiqueta) {
      return true;
    }
    final bool posibleSesgoDisgregacion =
        iaEtiqueta == 'DISGREGACION' && prediccionIa.confianza >= 0.95;
    if (posibleSesgoDisgregacion) {
      return mejorRegla.confianza >= (umbralRegla + margenReglaSobreIa);
    }
    if (mejorRegla.confianza >= umbralRegla + margenReglaSobreIa) {
      return true;
    }
    return mejorRegla.confianza >= prediccionIa.confianza + 0.08;
  }

  static MixtoDecision decidirMargenInsuficiente({
    required PrediccionIaInput prediccionIa,
    ResultadoReglaInput? regla,
  }) {
    final bool reglaSalva =
        regla != null && regla.confianza >= umbralReglaPara(regla.diagnostico);
    if (reglaSalva) {
      return MixtoDecision.reglas(
        'Regla salva decision con margen IA bajo.',
      );
    }
    if (prediccionIa.confianza >= 0.55) {
      return MixtoDecision.ia(
        auditoria:
            'Margen IA bajo; se usa prediccion IA (${(prediccionIa.confianza * 100).toStringAsFixed(0)}%).',
        confiable: false,
        descartarReglas: false,
      );
    }
    return MixtoDecision.revision(
      'Margen IA insuficiente (${(prediccionIa.margen * 100).toStringAsFixed(0)}% < ${(margenDecisionIa * 100).toStringAsFixed(0)}%).',
      registrarIa: true,
      iaConfiable: false,
      descartarReglas: false,
    );
  }

  static MixtoDecision decidirModoMixto({
    required PrediccionIaInput? prediccionIa,
    required bool iaDiceDisgregacion,
    required bool iaConfiableFlag,
    required ResultadoReglaInput? mejorRegla,
    bool hayEscrituraUtil = true,
  }) {
    if (!hayEscrituraUtil) {
      return MixtoDecision.revision(
        'Sin escritura detectable; no se usa la prediccion IA.',
        registrarIa: false,
        descartarReglas: true,
      );
    }
    // Soldadura clara (elgato, micasa): la red suele decir contaminación.
    // Si la regla armó dos palabras pegadas, esa lectura manda.
    if (mejorRegla != null &&
        normalizarEtiqueta(mejorRegla.diagnostico) == 'SOLDADURA' &&
        mejorRegla.confianza >= 0.86) {
      return MixtoDecision.reglas(
        'Soldadura por palabras pegadas; se prioriza la regla.',
      );
    }
    final bool aportan = reglasAportan(
      mejorRegla: mejorRegla,
      prediccionIa: prediccionIa,
    );
    final String? iaEtiqueta = prediccionIa == null
        ? null
        : normalizarEtiqueta(prediccionIa.diagnostico);
    final String? reglaEtiqueta = mejorRegla == null
        ? null
        : normalizarEtiqueta(mejorRegla.diagnostico);

    if (iaDiceDisgregacion &&
        prediccionIa != null &&
        prediccionIa.confianza >= 0.95) {
      if (aportan && mejorRegla != null && reglaEtiqueta == 'DISGREGACION') {
        return MixtoDecision.reglas('DISGREGACION confirmada por reglas.');
      }
      if (aportan && mejorRegla != null) {
        return MixtoDecision.reglas(
          'Regla priorizada sobre DISGREGACION IA por posible sesgo.',
        );
      }
      if (prediccionIa.margen < 0.08 && prediccionIa.confianza < 0.9) {
        return MixtoDecision.revision(
          'IA reporto DISGREGACION alta sin soporte de reglas (margen muy bajo).',
          registrarIa: false,
          descartarReglas: true,
        );
      }
      return MixtoDecision.ia(
        auditoria: 'DISGREGACION IA sin reglas; se usa prediccion IA.',
        confiable: false,
        descartarReglas: true,
      );
    }

    if (mejorRegla != null &&
        iaEtiqueta != null &&
        reglaEtiqueta == iaEtiqueta &&
        mejorRegla.confianza >=
            (umbralReglaPara(mejorRegla.diagnostico) - 0.04) &&
        prediccionIa != null &&
        prediccionIa.confianza >=
            (umbralIaPara(prediccionIa.diagnostico) - 0.08)) {
      return MixtoDecision.reglas(
        'Regla+IA coinciden (umbral suave) ($reglaEtiqueta).',
      );
    }

    if (aportan &&
        mejorRegla != null &&
        iaEtiqueta != null &&
        reglaEtiqueta == iaEtiqueta) {
      return MixtoDecision.reglas('Regla y IA coinciden ($reglaEtiqueta).');
    }

    if (aportan &&
        mejorRegla != null &&
        iaEtiqueta != null &&
        reglaEtiqueta != iaEtiqueta) {
      if (!iaConfiableFlag) {
        final double umbral =
            umbralReglaPara(mejorRegla.diagnostico) + margenReglaSobreIa;
        if (mejorRegla.confianza >= umbral) {
          return MixtoDecision.reglas(
            'Regla priorizada frente a IA ($iaEtiqueta) por confianza alta.',
          );
        }
        return MixtoDecision.revision(
          'Conflicto regla ($reglaEtiqueta) vs IA ($iaEtiqueta); revision manual.',
          registrarIa: true,
          iaConfiable: false,
          descartarReglas: false,
        );
      }
      return MixtoDecision.ia(
        auditoria: 'IA confiable ante regla discrepante.',
        confiable: true,
        descartarReglas: true,
      );
    }

    if (aportan && mejorRegla != null) {
      return MixtoDecision.reglas(
        'Decision final por REGLAS (${(mejorRegla.confianza * 100).toStringAsFixed(0)}%).',
      );
    }

    if (prediccionIa != null && iaConfiableFlag) {
      return MixtoDecision.ia(
        auditoria: 'Decision final por IA confiable.',
        confiable: true,
        descartarReglas: true,
      );
    }
    if (mejorRegla != null &&
        mejorRegla.confianza >=
            (umbralReglaPara(mejorRegla.diagnostico) - 0.03)) {
      return MixtoDecision.reglas('Regla casi-umbral ante IA no confiable.');
    }
    if (prediccionIa != null &&
        prediccionIa.confianza >= umbralAutoConfianza &&
        prediccionIa.margen >= margenDecisionIa) {
      return MixtoDecision.ia(
        auditoria: 'IA sobre umbral automatico.',
        confiable: true,
        descartarReglas: true,
      );
    }
    return MixtoDecision.revision(
      'IA bajo umbral automatico (conf ${((prediccionIa?.confianza ?? 0) * 100).toStringAsFixed(0)}%, margen ${((prediccionIa?.margen ?? 0) * 100).toStringAsFixed(0)}%).',
      registrarIa: false,
      descartarReglas: false,
    );
  }
}

class PrediccionIaInput {
  const PrediccionIaInput({
    required this.diagnostico,
    required this.confianza,
    this.margen = 1,
  });

  final String diagnostico;
  final double confianza;
  final double margen;
}

class ResultadoReglaInput {
  const ResultadoReglaInput({
    required this.diagnostico,
    required this.confianza,
  });

  final String diagnostico;
  final double confianza;
}

enum MixtoFuente { reglas, ia, revision }

class MixtoDecision {
  const MixtoDecision._({
    required this.fuente,
    required this.auditoria,
    required this.registrarIa,
    required this.iaConfiable,
    required this.descartarReglas,
  });

  factory MixtoDecision.reglas(String auditoria) {
    return MixtoDecision._(
      fuente: MixtoFuente.reglas,
      auditoria: auditoria,
      registrarIa: false,
      iaConfiable: false,
      descartarReglas: false,
    );
  }

  factory MixtoDecision.ia({
    required String auditoria,
    required bool confiable,
    required bool descartarReglas,
  }) {
    return MixtoDecision._(
      fuente: MixtoFuente.ia,
      auditoria: auditoria,
      registrarIa: true,
      iaConfiable: confiable,
      descartarReglas: descartarReglas,
    );
  }

  factory MixtoDecision.revision(
    String auditoria, {
    required bool registrarIa,
    required bool descartarReglas,
    bool iaConfiable = false,
  }) {
    return MixtoDecision._(
      fuente: MixtoFuente.revision,
      auditoria: auditoria,
      registrarIa: registrarIa,
      iaConfiable: iaConfiable,
      descartarReglas: descartarReglas,
    );
  }

  final MixtoFuente fuente;
  final String auditoria;
  final bool registrarIa;
  final bool iaConfiable;
  final bool descartarReglas;
}
