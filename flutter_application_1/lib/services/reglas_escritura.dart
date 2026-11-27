import 'lexico_escolar.dart';

class HallazgoRegla {
  const HallazgoRegla({
    required this.texto,
    required this.tipo,
    required this.confianza,
  });

  final String texto;
  final String tipo;
  final double confianza;
}

class _Comparacion {
  const _Comparacion({required this.objetivo, required this.distancia});

  final String objetivo;
  final int distancia;
}

/// Detecta omisión, contaminación, disgregación y soldadura sobre texto OCR.
abstract final class ReglasEscritura {
  static Set<String> get _palabras => LexicoEscolar.palabras;
  static Set<String> get _frases => LexicoEscolar.frasesTodas;

  static List<HallazgoRegla> detectarEnLinea(String textoNormalizado) {
    final List<String> tokens = textoNormalizado
        .split(' ')
        .where((String t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) {
      return <HallazgoRegla>[];
    }

    final List<bool> usados = List<bool>.filled(tokens.length, false);
    final List<HallazgoRegla> hallazgos = <HallazgoRegla>[];

    for (int n = 3; n >= 2; n--) {
      for (int i = 0; i <= tokens.length - n; i++) {
        if (usados.sublist(i, i + n).any((bool u) => u)) {
          continue;
        }
        final List<String> ventana = tokens.sublist(i, i + n);
        final double? score = puntajeVentanaDisgregacion(ventana);
        if (score == null) {
          continue;
        }
        hallazgos.add(
          HallazgoRegla(
            texto: ventana.join(' '),
            tipo: 'DISGREGACION',
            confianza: score,
          ),
        );
        for (int k = i; k < i + n; k++) {
          usados[k] = true;
        }
      }
    }

    for (int i = 0; i < tokens.length; i++) {
      if (usados[i]) {
        continue;
      }
      final String token = tokens[i];
      if (LexicoEscolar.esFuncional(token)) {
        continue;
      }
      if (LexicoEscolar.pareceFormaLexica(token)) {
        continue;
      }

      final double? scoreSoldadura = puntajeSoldadura(
        textoNormalizado: token,
        compacto: token,
      );
      if (scoreSoldadura != null) {
        hallazgos.add(
          HallazgoRegla(
            texto: token,
            tipo: 'SOLDADURA',
            confianza: scoreSoldadura,
          ),
        );
        usados[i] = true;
        continue;
      }

      final _Comparacion? comparacion = buscarPalabraMasCercana(token);
      final double? scoreOmision = puntajeOmision(
        compacto: token,
        comparacion: comparacion,
      );
      final double? scoreContaminacion = puntajeContaminacion(
        compacto: token,
        comparacion: comparacion,
      );

      String? tipo;
      double mejor = -1;
      if (scoreOmision != null && scoreOmision > mejor) {
        tipo = 'OMISION';
        mejor = scoreOmision;
      }
      if (scoreContaminacion != null && scoreContaminacion > mejor) {
        tipo = 'CONTAMINACION';
        mejor = scoreContaminacion;
      }
      if (tipo == null) {
        continue;
      }
      final double minimo =
          (comparacion != null && comparacion.distancia <= 1) ? 0.62 : 0.65;
      if (mejor < minimo) {
        continue;
      }
      hallazgos.add(
        HallazgoRegla(
          texto: token,
          tipo: tipo,
          confianza: mejor.clamp(0, 0.99).toDouble(),
        ),
      );
      usados[i] = true;
    }

    hallazgos.sort(
      (HallazgoRegla a, HallazgoRegla b) => b.confianza.compareTo(a.confianza),
    );
    return hallazgos;
  }

  static double? puntajeVentanaDisgregacion(List<String> ventana) {
    if (ventana.length < 2) {
      return null;
    }
    if (ventana.every(LexicoEscolar.esPalabraCompleta)) {
      return null;
    }
    final String frase = ventana.join(' ');
    if (_frases.contains(frase)) {
      return null;
    }
    final bool parteRota = ventana.any(
      (String t) => t.length <= 2 || !LexicoEscolar.esPalabraCompleta(t),
    );
    if (!parteRota) {
      return null;
    }
    final String compacto = ventana.join();
    if (compacto.length < 3) {
      return null;
    }
    if (LexicoEscolar.esPalabraCompleta(compacto) ||
        LexicoEscolar.pareceFormaLexica(compacto)) {
      return 0.93;
    }
    final _Comparacion? comparacion = buscarPalabraMasCercana(compacto);
    if (comparacion != null &&
        comparacion.distancia == 1 &&
        compacto.length >= 4 &&
        ventana.any((String t) => t.length <= 2) &&
        !ventana.every(LexicoEscolar.esPalabraCompleta)) {
      return 0.84;
    }
    return null;
  }

  static double? puntajeContaminacion({
    required String compacto,
    required _Comparacion? comparacion,
  }) {
    if (compacto.length < 3 || _palabras.contains(compacto)) {
      return null;
    }

    final bool repeticion = RegExp(r'(.)\1{1,}').hasMatch(compacto);
    if (repeticion && !_esRepeticionPermitida(compacto)) {
      if (comparacion != null && comparacion.distancia <= 2) {
        return 0.95;
      }
    }

    if (comparacion == null || comparacion.distancia > 2) {
      return null;
    }
    if (compacto.length <= comparacion.objetivo.length) {
      return null;
    }

    if (_esInsercionSimple(compacto, comparacion.objetivo)) {
      return 0.90;
    }
    return 0.76;
  }

  static double? puntajeOmision({
    required String compacto,
    required _Comparacion? comparacion,
  }) {
    if (compacto.length < 2 ||
        comparacion == null ||
        comparacion.distancia > 2) {
      return null;
    }
    if (compacto.length >= comparacion.objetivo.length) {
      return null;
    }
    if (_palabras.contains(compacto)) {
      return null;
    }

    if (_esEliminacionSimple(compacto, comparacion.objetivo)) {
      return 0.91;
    }
    if (comparacion.distancia == 1) {
      return 0.82;
    }
    return 0.74;
  }

  /// Une dos tokens del OCR (`el` + `gato`) y mira si juntos son soldadura.
  static double? puntajeParPegado(String izquierda, String derecha) {
    final String compacto = LexicoEscolar.plegar(
      '${izquierda.trim()}${derecha.trim()}'.toLowerCase(),
    );
    if (compacto.length < 4) {
      return null;
    }
    return puntajeSoldadura(
      textoNormalizado: compacto,
      compacto: compacto,
    );
  }

  static double? puntajeSoldadura({
    required String textoNormalizado,
    required String compacto,
  }) {
    if (textoNormalizado.contains(' ')) {
      return null;
    }
    if (LexicoEscolar.pareceFormaLexica(compacto)) {
      return null;
    }

    for (final String frase in _frases) {
      final String unida = frase.replaceAll(' ', '');
      if (unida == compacto) {
        return 0.96;
      }
    }

    for (int i = 2; i <= compacto.length - 2; i++) {
      final String izquierda = compacto.substring(0, i);
      final String derecha = compacto.substring(i);
      final bool articuloYNombre =
          LexicoEscolar.articulos.contains(izquierda) &&
          LexicoEscolar.esContenido(derecha);
      final bool dosPalabras =
          LexicoEscolar.esContenido(izquierda) &&
          LexicoEscolar.esContenido(derecha);
      if (articuloYNombre || dosPalabras) {
        return articuloYNombre ? 0.94 : 0.88;
      }
    }
    return null;
  }

  static _Comparacion? buscarPalabraMasCercana(String textoNormalizado) {
    if (textoNormalizado.isEmpty) {
      return null;
    }
    _Comparacion? mejor;
    for (final String palabra in _palabras) {
      if (LexicoEscolar.esFuncional(palabra) && textoNormalizado.length >= 3) {
        continue;
      }
      if ((palabra.length - textoNormalizado.length).abs() > 3) {
        continue;
      }
      final int distancia = distanciaLevenshtein(textoNormalizado, palabra);
      if (mejor == null || distancia < mejor.distancia) {
        mejor = _Comparacion(objetivo: palabra, distancia: distancia);
      }
    }
    return mejor;
  }

  static int distanciaLevenshtein(String a, String b) {
    final List<List<int>> tabla = List<List<int>>.generate(
      a.length + 1,
      (int i) => List<int>.filled(b.length + 1, 0),
    );

    for (int i = 0; i <= a.length; i++) {
      tabla[i][0] = i;
    }
    for (int j = 0; j <= b.length; j++) {
      tabla[0][j] = j;
    }

    for (int i = 1; i <= a.length; i++) {
      for (int j = 1; j <= b.length; j++) {
        final int costo = a[i - 1] == b[j - 1] ? 0 : 1;
        tabla[i][j] = [
          tabla[i - 1][j] + 1,
          tabla[i][j - 1] + 1,
          tabla[i - 1][j - 1] + costo,
        ].reduce((int x, int y) => x < y ? x : y);
      }
    }

    return tabla[a.length][b.length];
  }

  static bool _esInsercionSimple(String observado, String objetivo) {
    if (observado.length != objetivo.length + 1) {
      return false;
    }
    int i = 0;
    int j = 0;
    bool salto = false;
    while (i < observado.length && j < objetivo.length) {
      if (observado[i] == objetivo[j]) {
        i++;
        j++;
        continue;
      }
      if (salto) {
        return false;
      }
      salto = true;
      i++;
    }
    return true;
  }

  static bool _esEliminacionSimple(String observado, String objetivo) {
    if (observado.length + 1 != objetivo.length) {
      return false;
    }
    int i = 0;
    int j = 0;
    bool salto = false;
    while (i < observado.length && j < objetivo.length) {
      if (observado[i] == objetivo[j]) {
        i++;
        j++;
        continue;
      }
      if (salto) {
        return false;
      }
      salto = true;
      j++;
    }
    return true;
  }

  static bool _esRepeticionPermitida(String texto) {
    return texto.contains('rr') || texto.contains('ll') || texto.contains('cc');
  }
}
