import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

import '../db/db_provider.dart';
import '../models/models.dart';
import '../services/controlled_exception.dart';
import '../services/diagnosis_image_store.dart';
import '../services/diagnostico_decision.dart';
import '../services/diagnostico_ocr_utils.dart';
import '../services/elexis_cloud_repository.dart';
import '../services/lexico_escolar.dart';
import '../services/reglas_escritura.dart';
import '../theme/diagnosis_colors.dart';
import '../widgets/analysis_image_preview.dart';
import '../widgets/elexis_app_bar.dart';
import '../widgets/elexis_brand_illustration.dart';

/// Detector lecto-escrito (OCR ML Kit + reglas + TFLite + Firestore/Storage),
/// integrado desde el proyecto e_lexis.
/// Pantalla de la foto: cámara, OCR, modelo y guardado (SQLite + Firebase).
class DiagnosticoEscritoPage extends StatefulWidget {
  final String? studentSharedKey;
  final String? studentDisplayName;
  final int? studentId;
  final int? localUserId;
  final String? courseFirestoreId;
  final String? studentFirestoreId;

  const DiagnosticoEscritoPage({
    super.key,
    this.studentSharedKey,
    this.studentDisplayName,
    this.studentId,
    this.localUserId,
    this.courseFirestoreId,
    this.studentFirestoreId,
  });

  @override
  State<DiagnosticoEscritoPage> createState() => _DiagnosticoEscritoPageState();
}

class _DiagnosticoEscritoPageState extends State<DiagnosticoEscritoPage> {
  final ImagePicker _picker = ImagePicker();
  final TextRecognizer _textRecognizer = TextRecognizer();
  final _EvaluacionRepository _evaluacionRepository = _EvaluacionRepository();
  final _FirebaseEvaluacionRepository _firebaseEvaluacionRepository =
      _FirebaseEvaluacionRepository();
  final _ModeloIaService _modeloIaService = _ModeloIaService();
  String? _lecturaPreparadaDe;
  String? _lecturaPreparada;

  XFile? _imageFile;
  Size? _imageSize;
  String _textoOcrLeido = '';
  final List<_DeteccionVisual> _detecciones = <_DeteccionVisual>[];
  final List<_ResultadoDetectado> _resultadosActuales = <_ResultadoDetectado>[];
  final List<String> _erroresDetectados = <String>[];
  String _resultadoDetectado = 'Sin analisis';
  bool _modoMixto = true;
  bool _procesando = false;
  bool _pendienteRevisionManual = false;

  @override
  void initState() {
    super.initState();
    unawaited(_evaluacionRepository.init());
    unawaited(_firebaseEvaluacionRepository.init());
    unawaited(_modeloIaService.init());
  }

  @override
  void dispose() {
    _textRecognizer.close();
    _modeloIaService.dispose();
    super.dispose();
  }

  /// Abre la cámara, filtra si no hay escritura y recién entonces clasifica.
  Future<void> _tomarFotoYProcesar() async {
    if (_procesando) return;
    try {
      final XFile? foto = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 80,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (foto == null) return;
      final String imagePath = await _prepararImagenParaAnalisis(foto.path);

      if (!mounted) return;
    setState(() {
      _procesando = true;
        _imageFile = XFile(imagePath);
      _detecciones.clear();
      _resultadosActuales.clear();
      _erroresDetectados.clear();
      _textoOcrLeido = '';
      _resultadoDetectado = 'Procesando...';
        _pendienteRevisionManual = false;
    });

      final Size imageSize = await _obtenerTamanoImagen(imagePath);

      // OCR primero: recorta, aplica reglas y evita clasificar fotos sin texto.
      final _LecturaOcr lectura = await _procesarConOcrYReglas(imagePath);
      final Rect? cajaOcr = lectura.bloque;
      final bool hayEscritura = DiagnosticoOcrUtils.esEscrituraUtil(
        DiagnosticoOcrUtils.plegarParaReglas(lectura.texto),
      );
      if (!hayEscritura) {
        _resultadosActuales.clear();
        _detecciones.clear();
        _erroresDetectados
          ..clear()
          ..add('[AVISO] No se detectó escritura usable en la foto.');
        if (!mounted) return;
        setState(() {
          _imageSize = imageSize;
          _resultadoDetectado = 'SIN ESCRITURA DETECTADA';
          _pendienteRevisionManual = false;
        });
        await _avisarSinEscritura();
        return;
      }
      if (DiagnosticoOcrUtils.esHojaCompleta(
        palabras: lectura.palabras,
        imageSize: imageSize,
        bloque: lectura.bloque,
      )) {
        _resultadosActuales.clear();
        _detecciones.clear();
        _erroresDetectados
          ..clear()
          ..add(
            '[AVISO] La foto parece toda la hoja (${lectura.lineas} líneas, ${lectura.palabras} palabras).',
          );
        if (!mounted) return;
        setState(() {
          _imageSize = imageSize;
          _resultadoDetectado = 'ACERCATE AL PARRAFO';
          _pendienteRevisionManual = false;
        });
        await _avisarFotoDemasiadoLarga(
          lineas: lectura.lineas,
          palabras: lectura.palabras,
        );
        return;
      }

      final _PrediccionIa? prediccionIa = await _modeloIaService
          .predecirDesdeImagen(
        File(imagePath),
        crop: cajaOcr,
      );

      if (prediccionIa != null) {
        _erroresDetectados.add(
          '[AUDITORIA] probs IA: ${prediccionIa.probabilidades.map((double p) => p.toStringAsFixed(3)).join(', ')}',
        );
      }

      final bool margenInsuficiente = prediccionIa != null &&
          prediccionIa.margen < DiagnosticoDecision.margenDecisionIa;
      final bool iaDiceDisgregacion = prediccionIa != null &&
          DiagnosticoDecision.normalizarEtiqueta(prediccionIa.diagnostico) ==
              'DISGREGACION';
      final bool iaConfiable = DiagnosticoDecision.iaConfiable(
        prediccionIa == null
            ? null
            : PrediccionIaInput(
                diagnostico: prediccionIa.diagnostico,
                confianza: prediccionIa.confianza,
                margen: prediccionIa.margen,
              ),
      );

      if (margenInsuficiente) {
        final _PrediccionIa pred = prediccionIa;
        final _ResultadoDetectado? reglaPorMargen = _modoMixto
            ? _obtenerMejorResultado(fuente: 'REGLAS')
            : null;
        final MixtoDecision decision =
            DiagnosticoDecision.decidirMargenInsuficiente(
          prediccionIa: PrediccionIaInput(
            diagnostico: pred.diagnostico,
            confianza: pred.confianza,
            margen: pred.margen,
          ),
          regla: reglaPorMargen == null
              ? null
              : ResultadoReglaInput(
                  diagnostico: reglaPorMargen.diagnostico,
                  confianza: reglaPorMargen.confianza,
                ),
        );
        _aplicarMixtoDecision(decision, prediccionIa: pred, regla: reglaPorMargen);
      } else if (_modoMixto) {
        _decidirModoMixto(
          prediccionIa: prediccionIa,
          iaDiceDisgregacion: iaDiceDisgregacion,
          iaConfiable: iaConfiable,
          hayEscrituraUtil: hayEscritura,
        );
      } else if (prediccionIa != null && iaDiceDisgregacion) {
        _resultadoDetectado = 'REVISION MANUAL REQUERIDA';
        _pendienteRevisionManual = true;
        _erroresDetectados.add(
          '[AUDITORIA] IA reporto DISGREGACION sin validacion por reglas (modo no mixto).',
        );
      } else if (prediccionIa != null) {
        _registrarPrediccionIa(prediccionIa, confiable: iaConfiable);
      } else {
        _resultadoDetectado = 'SIN PREDICCION IA';
      }

    await _asegurarZonaRevisionVisual(
        imagePath: imagePath,
      imageSize: imageSize,
    );
      if (!_pendienteRevisionManual) {
        try {
          await _guardarResultadosAnalisis(imagePath);
        } catch (e, st) {
          noteControlled(e, st, 'guardar análisis');
          _erroresDetectados.add(
            '[AVISO] El análisis se procesó, pero hubo un error al guardar en la nube.',
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Análisis procesado. Falló guardado en nube; revisa permisos de Firebase.',
                ),
              ),
            );
          }
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Selecciona los errores manualmente y guarda la revisión.'),
          ),
        );
      }

      if (!mounted) return;
      setState(() => _imageSize = imageSize);

    if (prediccionIa != null &&
        prediccionIa.confianza <
            DiagnosticoDecision.umbralIaPara(prediccionIa.diagnostico) &&
        mounted) {
      await _mostrarAlertaRevisionManual(
        confianza: prediccionIa.confianza,
        umbral: DiagnosticoDecision.umbralIaPara(prediccionIa.diagnostico),
      );
      }
    } catch (e, st) {
      noteControlled(e, st, 'cámara');
      if (mounted) {
        setState(() {
          if (_resultadoDetectado == 'Procesando...') {
            _resultadoDetectado = 'ERROR AL ANALIZAR';
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Ocurrió un error al procesar la foto. Intenta de nuevo con otra captura.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _procesando = false);
      }
    }
  }

  Future<String> _prepararImagenParaAnalisis(String originalPath) async {
    try {
      final File original = File(originalPath);
      if (!original.existsSync()) return originalPath;
      final int bytes = await original.length();
      // Evita sobrecargar OCR/IA con fotos muy pesadas.
      if (bytes < 1300000) return originalPath;
      final Uint8List raw = await original.readAsBytes();
      final img.Image? decoded = img.decodeImage(raw);
      if (decoded == null) return originalPath;
      final img.Image resized = img.copyResize(
        decoded,
        width: decoded.width > decoded.height ? 1440 : null,
        height: decoded.height >= decoded.width ? 1440 : null,
      );
      final List<int> jpg = img.encodeJpg(resized, quality: 82);
      final Directory dir = await getTemporaryDirectory();
      final String outPath = p.join(
        dir.path,
        'elexis_cam_${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      await File(outPath).writeAsBytes(jpg, flush: true);
      return outPath;
    } catch (e, st) {
      noteControlled(e, st, 'preparar foto');
      return originalPath;
    }
  }

  /// Copia en gris y con más contraste, del mismo tamaño, solo para el lector.
  /// La foto que ve la IA y el recuadro no cambian de tamaño.
  Future<String> _prepararImagenParaLectura(String imagePath) async {
    if (_lecturaPreparadaDe == imagePath && _lecturaPreparada != null) {
      final File previa = File(_lecturaPreparada!);
      if (previa.existsSync()) {
        return _lecturaPreparada!;
      }
    }
    try {
      final File original = File(imagePath);
      if (!original.existsSync()) return imagePath;
      final Uint8List raw = await original.readAsBytes();
      final img.Image? decoded = img.decodeImage(raw);
      if (decoded == null) return imagePath;
      final img.Image gris = img.grayscale(decoded);
      final img.Image contraste = img.adjustColor(
        gris,
        contrast: 1.4,
        brightness: 1.05,
      );
      final Directory dir = await getTemporaryDirectory();
      final String outPath = p.join(
        dir.path,
        'elexis_ocr_${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      await File(outPath).writeAsBytes(
        img.encodeJpg(contraste, quality: 93),
        flush: true,
      );
      _lecturaPreparadaDe = imagePath;
      _lecturaPreparada = outPath;
      return outPath;
    } catch (e, st) {
      noteControlled(e, st, 'mejorar imagen');
      return imagePath;
    }
  }

  _ResultadoDetectado? _obtenerMejorResultado({required String fuente}) {
    if (fuente == 'REGLAS') {
      return _reglaDominanteDelParrafo();
    }
    _ResultadoDetectado? mejor;
    for (final _ResultadoDetectado item in _resultadosActuales) {
      if (item.fuente != fuente) {
        continue;
      }
      if (mejor == null || item.confianza > mejor.confianza) {
        mejor = item;
      }
    }
    return mejor;
  }

  _ResultadoDetectado? _reglaDominanteDelParrafo() {
    final List<_ResultadoDetectado> reglas = _resultadosActuales
        .where(
          (_ResultadoDetectado r) =>
              r.fuente == 'REGLAS' &&
              r.texto != '[decision_final]' &&
              r.texto != '[parrafo]',
        )
        .toList();
    if (reglas.isEmpty) {
      return null;
    }

    final Map<String, List<_ResultadoDetectado>> porTipo =
        <String, List<_ResultadoDetectado>>{};
    for (final _ResultadoDetectado r in reglas) {
      final String tipo = _normalizarEtiquetaDiagnostico(r.diagnostico);
      porTipo.putIfAbsent(tipo, () => <_ResultadoDetectado>[]).add(r);
    }

    String? mejorTipo;
    int mejorCuenta = -1;
    double mejorPromedio = -1;
    porTipo.forEach((String tipo, List<_ResultadoDetectado> items) {
      final double promedio = items.fold<double>(
            0,
            (double s, _ResultadoDetectado e) => s + e.confianza,
          ) /
          items.length;
      final bool gana = items.length > mejorCuenta ||
          (items.length == mejorCuenta && promedio > mejorPromedio);
      if (gana) {
        mejorTipo = tipo;
        mejorCuenta = items.length;
        mejorPromedio = promedio;
      }
    });
    if (mejorTipo == null) {
      return null;
    }
    return _ResultadoDetectado(
      texto: '[parrafo]',
      diagnostico: mejorTipo!,
      confianza: mejorPromedio.clamp(0, 0.99).toDouble(),
      fuente: 'REGLAS',
    );
  }

  _ResultadoDetectado? _obtenerResultadoFinal() {
    if (_resultadosActuales.isEmpty) {
      return null;
    }
    return _resultadosActuales.last;
  }

  Future<void> _asegurarZonaRevisionVisual({
    required String imagePath,
    required Size imageSize,
  }) async {
    if (_detecciones.isNotEmpty) {
      return;
    }

    final _ResultadoDetectado? resultadoFinal = _obtenerResultadoFinal();
    if (resultadoFinal == null) {
      return;
    }
    if (resultadoFinal.fuente != 'IA' && resultadoFinal.fuente != 'IA_BAJA') {
      return;
    }

    final Rect? cajaProbable = await _detectarBloqueTextoPorOcr(imagePath);
    final Rect cajaFallback = Rect.fromLTWH(
      imageSize.width * 0.08,
      imageSize.height * 0.32,
      imageSize.width * 0.84,
      imageSize.height * 0.18,
    );

    _detecciones.add(
      _DeteccionVisual(
        cajaOriginal: cajaProbable ?? cajaFallback,
        textoOriginal: 'zona probable',
        diagnostico: _DiagnosticoResultado(
          tipo: resultadoFinal.diagnostico,
          confianza: resultadoFinal.confianza,
        ),
      ),
    );
    _erroresDetectados.add(
      '[VISUAL] Se marco una zona probable para revision manual.',
    );
  }

  Future<Rect?> _detectarBloqueTextoPorOcr(String imagePath) async {
    final String lecturaPath = await _prepararImagenParaLectura(imagePath);
    final InputImage inputImage = InputImage.fromFilePath(lecturaPath);
    final RecognizedText recognizedText = await _textRecognizer.processImage(
      inputImage,
    );

    Rect? union;
    for (final TextBlock block in recognizedText.blocks) {
      for (final TextLine line in block.lines) {
        final String normalizado = LexicoEscolar.plegar(
          _normalizarTexto(line.text),
        );
        if (_esTextoRuido(normalizado)) {
          continue;
        }
        union = union == null
            ? line.boundingBox
            : union.expandToInclude(line.boundingBox);
      }
    }
    return union;
  }

  void _aplicarMixtoDecision(
    MixtoDecision decision, {
    required _PrediccionIa? prediccionIa,
    required _ResultadoDetectado? regla,
  }) {
    if (decision.descartarReglas) {
      _descartarResultadosReglas();
    }
    if (decision.fuente == MixtoFuente.reglas && regla != null) {
      _aplicarDecisionRegla(regla, auditoria: decision.auditoria);
      return;
    }
    if (decision.fuente == MixtoFuente.ia && prediccionIa != null) {
      _registrarPrediccionIa(prediccionIa, confiable: decision.iaConfiable);
      _erroresDetectados.add('[AUDITORIA] ${decision.auditoria}');
      return;
    }
    if (decision.fuente == MixtoFuente.revision) {
      _resultadoDetectado = 'REVISION MANUAL REQUERIDA';
      _pendienteRevisionManual = true;
      _erroresDetectados.add('[AUDITORIA] ${decision.auditoria}');
      if (decision.registrarIa && prediccionIa != null) {
        _registrarPrediccionIa(prediccionIa, confiable: decision.iaConfiable);
      }
    }
  }

  void _aplicarDecisionRegla(
    _ResultadoDetectado regla, {
    required String auditoria,
  }) {
    _resultadoDetectado =
        '${regla.diagnostico} (${(regla.confianza * 100).toStringAsFixed(0)}%) [REGLAS]';
    _resultadosActuales.add(
      _ResultadoDetectado(
        texto: '[decision_final]',
        diagnostico: regla.diagnostico,
        confianza: regla.confianza,
        fuente: 'REGLAS',
      ),
    );
    _erroresDetectados.add('[AUDITORIA] $auditoria');
  }

  void _decidirModoMixto({
    required _PrediccionIa? prediccionIa,
    required bool iaDiceDisgregacion,
    required bool iaConfiable,
    bool hayEscrituraUtil = true,
  }) {
    final _ResultadoDetectado? mejorRegla = _obtenerMejorResultado(
      fuente: 'REGLAS',
    );
    final MixtoDecision decision = DiagnosticoDecision.decidirModoMixto(
      prediccionIa: prediccionIa == null
          ? null
          : PrediccionIaInput(
              diagnostico: prediccionIa.diagnostico,
              confianza: prediccionIa.confianza,
              margen: prediccionIa.margen,
            ),
      iaDiceDisgregacion: iaDiceDisgregacion,
      iaConfiableFlag: iaConfiable,
      hayEscrituraUtil: hayEscrituraUtil,
      mejorRegla: mejorRegla == null
          ? null
          : ResultadoReglaInput(
              diagnostico: mejorRegla.diagnostico,
              confianza: mejorRegla.confianza,
            ),
    );
    _aplicarMixtoDecision(
      decision,
      prediccionIa: prediccionIa,
      regla: mejorRegla,
    );
  }

  void _descartarResultadosReglas() {
    _resultadosActuales.removeWhere(
      (_ResultadoDetectado item) => item.fuente == 'REGLAS',
    );
    _erroresDetectados.removeWhere(
      (String item) => !item.startsWith('['),
    );
    _detecciones.clear();
  }

  String _normalizarEtiquetaDiagnostico(String diagnostico) {
    return DiagnosticoDecision.normalizarEtiqueta(diagnostico);
  }

  Future<_LecturaOcr> _procesarConOcrYReglas(String imagePath) async {
    final String lecturaPath = await _prepararImagenParaLectura(imagePath);
    final InputImage inputImage = InputImage.fromFilePath(lecturaPath);
    final RecognizedText recognizedText = await _textRecognizer.processImage(
      inputImage,
    );

    final List<({String texto, Rect caja})> lineasOcr =
        <({String texto, Rect caja})>[];
    Rect? union;
    for (final TextBlock block in recognizedText.blocks) {
      for (final TextLine line in block.lines) {
        debugPrint('Texto detectado: ${line.text}');
        debugPrint('Posicion original: ${line.boundingBox}');
        final String recorte = line.text.trim();
        if (recorte.isNotEmpty) {
          lineasOcr.add((texto: line.text, caja: line.boundingBox));
        }
        _buscarSoldaduraPorCajas(line);
        final String normalizado = LexicoEscolar.plegar(
          _normalizarTexto(line.text),
        );
        if (!_esTextoRuido(normalizado)) {
          union = union == null
              ? line.boundingBox
              : union.expandToInclude(line.boundingBox);
        }
      }
    }
    _textoOcrLeido = lineasOcr
        .map((e) => e.texto.trim())
        .where((String t) => t.isNotEmpty)
        .join(' ')
        .trim();
    final int palabras = _textoOcrLeido
        .split(RegExp(r'\s+'))
        .where((String t) => t.isNotEmpty)
        .length;
    final _LecturaOcr lectura = _LecturaOcr(
      texto: _textoOcrLeido,
      lineas: lineasOcr.length,
      palabras: palabras,
      bloque: union,
    );
    for (final line in lineasOcr) {
      _analizarTexto(line.texto, line.caja);
    }
    return lectura;
  }

  Future<void> _avisarSinEscritura() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('No se detectó escritura'),
          content: const Text(
            'Esta foto no parece un párrafo escrito. Acércate a las letras '
            'del cuaderno y vuelve a tomar la foto.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Entendido'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _avisarFotoDemasiadoLarga({
    required int lineas,
    required int palabras,
  }) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Acércate al párrafo'),
          content: Text(
            'Esta foto tiene mucho texto ($lineas líneas, $palabras palabras). '
            'Acércate a un párrafo de unas 120 palabras y vuelve a tomar la foto.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Entendido'),
            ),
          ],
        );
      },
    );
  }

  void _registrarPrediccionIa(
    _PrediccionIa prediccionIa, {
    required bool confiable,
  }) {
    final String estado = confiable ? 'IA' : 'IA_BAJA';
    debugPrint(
      'Prediccion IA: ${prediccionIa.diagnostico} (${(prediccionIa.confianza * 100).toStringAsFixed(0)}%) [$estado]',
    );
    _resultadosActuales.add(
      _ResultadoDetectado(
        texto: '[imagen]',
        diagnostico: prediccionIa.diagnostico,
        confianza: prediccionIa.confianza,
        fuente: estado,
      ),
    );
    _resultadoDetectado =
        '${prediccionIa.diagnostico} (${(prediccionIa.confianza * 100).toStringAsFixed(0)}%) [$estado]';
    _erroresDetectados.add(
      '[$estado] ${prediccionIa.diagnostico} (${(prediccionIa.confianza * 100).toStringAsFixed(0)}%)',
    );
  }

  Future<void> _mostrarAlertaRevisionManual({
    required double confianza,
    required double umbral,
  }) async {
    return showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Revision recomendada'),
          content: Text(
            'La confianza de IA fue ${(confianza * 100).toStringAsFixed(0)}% '
            '(umbral ${(umbral * 100).toStringAsFixed(0)}%). '
            'Se recomienda una revision manual del escrito.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Entendido'),
            ),
          ],
        );
      },
    );
  }

  Future<Size> _obtenerTamanoImagen(String path) async {
    final Completer<Size> completer = Completer<Size>();
    final Image image = Image.file(File(path));
    image.image
        .resolve(const ImageConfiguration())
        .addListener(
          ImageStreamListener((ImageInfo info, bool _) {
            final Size size = Size(
              info.image.width.toDouble(),
              info.image.height.toDouble(),
            );
            completer.complete(size);
          }),
        );
    return completer.future;
  }

  /// Si el OCR partió `elgato` en `el` y `gato` pero las cajas se tocan, es soldadura.
  void _buscarSoldaduraPorCajas(TextLine line) {
    final elements = line.elements;
    if (elements.length < 2) {
      return;
    }
    for (var i = 0; i < elements.length - 1; i++) {
      final a = elements[i];
      final b = elements[i + 1];
      final double alto = math.max(a.boundingBox.height, b.boundingBox.height);
      if (alto <= 0) {
        continue;
      }
      final double hueco = b.boundingBox.left - a.boundingBox.right;
      if (hueco / alto > 0.18) {
        continue;
      }
      final double? score = ReglasEscritura.puntajeParPegado(a.text, b.text);
      if (score == null) {
        continue;
      }
      final Rect caja = a.boundingBox.expandToInclude(b.boundingBox);
      final String compacto = LexicoEscolar.plegar(
        '${a.text.trim()}${b.text.trim()}'.toLowerCase(),
      );
      _registrarHallazgoSoldadura(compacto, score, caja);
    }
  }

  void _registrarHallazgoSoldadura(String texto, double confianza, Rect caja) {
    _detecciones.add(
      _DeteccionVisual(
        cajaOriginal: caja,
        textoOriginal: texto,
        diagnostico: _DiagnosticoResultado(
          tipo: 'SOLDADURA',
          confianza: confianza,
        ),
      ),
    );
    _erroresDetectados.add(
      '$texto -> SOLDADURA (${(confianza * 100).toStringAsFixed(0)}%)',
    );
    _resultadosActuales.add(
      _ResultadoDetectado(
        texto: texto,
        diagnostico: 'SOLDADURA',
        confianza: confianza,
        fuente: 'REGLAS',
      ),
    );
    _resultadoDetectado =
        'SOLDADURA (${(confianza * 100).toStringAsFixed(0)}%)';
  }

  void _analizarTexto(String texto, Rect caja) {
    final String textoNormalizado = LexicoEscolar.plegar(_normalizarTexto(texto));
    if (_esTextoRuido(textoNormalizado)) {
      debugPrint('Texto descartado por ruido OCR: $texto');
      return;
    }

    final List<_HallazgoRegla> hallazgos = _detectarDiagnosticosEnLinea(
      textoNormalizado,
    );

    if (hallazgos.isNotEmpty) {
      for (final _HallazgoRegla hallazgo in hallazgos) {
        debugPrint(
          'Error detectado: ${hallazgo.tipo} (confianza ${hallazgo.confianza.toStringAsFixed(2)})',
        );
        _detecciones.add(
          _DeteccionVisual(
            cajaOriginal: caja,
            textoOriginal: hallazgo.texto,
            diagnostico: _DiagnosticoResultado(
              tipo: hallazgo.tipo,
              confianza: hallazgo.confianza,
            ),
          ),
        );
        _erroresDetectados.add(
          '${hallazgo.texto} -> ${hallazgo.tipo} (${(hallazgo.confianza * 100).toStringAsFixed(0)}%)',
        );
        _resultadosActuales.add(
          _ResultadoDetectado(
            texto: hallazgo.texto,
            diagnostico: hallazgo.tipo,
            confianza: hallazgo.confianza,
            fuente: 'REGLAS',
          ),
        );
      }
      final _HallazgoRegla principal = hallazgos.first;
      final int extras = hallazgos.length - 1;
      _resultadoDetectado = extras <= 0
          ? '${principal.tipo} (${(principal.confianza * 100).toStringAsFixed(0)}%)'
          : '${principal.tipo} (${(principal.confianza * 100).toStringAsFixed(0)}%) +$extras';
    } else {
      debugPrint('Sin error: $texto');
      if (_resultadoDetectado == 'Procesando...') {
        _resultadoDetectado = 'CORRECTO / NO CLASIFICADO';
      }
    }
  }

  /// Guarda el resultado en el teléfono y, si hay sesión, en Firebase.
  Future<void> _guardarResultadosAnalisis(String imagePath) async {
    final DateTime ahora = DateTime.now();
    final String persistedPath =
        await DiagnosisImageStore.instance.persistLocalCopy(imagePath);
    final List<_Evaluacion> evaluacionesAGuardar = <_Evaluacion>[];
    final _ResultadoDetectado? mejorResultado = _resultadosActuales.isEmpty
        ? null
        : (_resultadosActuales.toList()
          ..sort(
            (_ResultadoDetectado a, _ResultadoDetectado b) =>
                b.confianza.compareTo(a.confianza),
          )).first;
    final String diagnosticoFinal = _diagnosticoFinalParaGuardar();

    if (_resultadosActuales.isEmpty) {
      evaluacionesAGuardar.add(
        _Evaluacion(
          imagePath: persistedPath,
          textoDetectado: '-',
          diagnostico: 'CORRECTO / NO CLASIFICADO',
          fechaIso: ahora.toIso8601String(),
          confianza: 1,
        ),
      );
    } else {
      for (final _ResultadoDetectado resultado in _resultadosActuales) {
        evaluacionesAGuardar.add(
          _Evaluacion(
            imagePath: persistedPath,
            textoDetectado: resultado.texto,
            diagnostico: '${resultado.diagnostico} [${resultado.fuente}]',
            fechaIso: ahora.toIso8601String(),
            confianza: resultado.confianza,
          ),
        );
      }
    }

    for (final _Evaluacion evaluacion in evaluacionesAGuardar) {
      await _evaluacionRepository.insertarEvaluacion(evaluacion);
    }

    try {
    await _firebaseEvaluacionRepository.guardarEvaluaciones(
      evaluaciones: evaluacionesAGuardar,
      imagePath: persistedPath,
      fecha: ahora,
        usuario: FirebaseAuth.instance.currentUser?.uid ?? 'anonimo',
      );
    } catch (e) {
      noteControlled(e, null, 'evaluaciones');
    }

    final sharedKey = widget.studentSharedKey;
    String? imageUrl;
    if (sharedKey != null && sharedKey.trim().isNotEmpty) {
      imageUrl = await DiagnosisImageStore.instance.uploadToStorage(
        persistedPath,
        sharedKey,
      );
      final currentUser = FirebaseAuth.instance.currentUser;
      try {
        await ElexisCloudRepository.instance.recordSharedStudentDiagnosis(
          sharedStudentKey: sharedKey,
          studentName: (widget.studentDisplayName ?? 'Estudiante').trim(),
          teacherUid: currentUser?.uid ?? 'anonimo',
          teacherName:
              (currentUser?.displayName ?? currentUser?.email ?? 'Profesor')
                  .trim(),
          finalDiagnosis: diagnosticoFinal,
          confidence: mejorResultado?.confianza ?? 1.0,
          source: mejorResultado?.fuente ?? 'AUTO',
          evidences: _erroresDetectados,
          imagePath: persistedPath,
          imageUrl: imageUrl,
          diagnosedAt: ahora,
        );
      } catch (e) {
        noteControlled(e, null, 'diagnóstico compartido');
      }
    }

    final courseFs = widget.courseFirestoreId;
    final studentFs = widget.studentFirestoreId;
    if (courseFs != null &&
        studentFs != null &&
        !courseFs.startsWith('pending_') &&
        !studentFs.startsWith('pending_')) {
      try {
        await ElexisCloudRepository.instance.appendStudentAnalysis(
          courseFsId: courseFs,
          studentFsId: studentFs,
          dateIso: ahora.toIso8601String(),
          result: diagnosticoFinal,
          localUserId: widget.localUserId ?? 0,
          imagePath: persistedPath,
          imageUrl: imageUrl,
          sharedStudentKey: sharedKey,
        );
      } catch (e) {
        noteControlled(e, null, 'ficha del alumno');
      }
    }

    // Respaldo local por estudiante para no perder historial visible
    // cuando Firebase/shared_students falle o tarde en sincronizar.
    if (widget.studentId != null && widget.localUserId != null) {
      try {
        await DBProvider.db.insertAnalysis(
          AnalysisModel(
            studentId: widget.studentId!,
            userId: widget.localUserId!,
            date: ahora.toIso8601String(),
            result: diagnosticoFinal,
            imagePath: imageUrl ?? persistedPath,
          ),
        );
      } catch (e) {
        noteControlled(e, null, 'respaldo local');
      }
    }
  }

  _ResultadoDetectado? _diagnosticoPrincipal() {
    if (_resultadosActuales.isEmpty) return null;

    _ResultadoDetectado? mejorDe(bool Function(_ResultadoDetectado) test) {
      _ResultadoDetectado? mejor;
      for (final _ResultadoDetectado item in _resultadosActuales) {
        if (!test(item)) continue;
        if (mejor == null || item.confianza > mejor.confianza) {
          mejor = item;
        }
      }
      return mejor;
    }

    return mejorDe((r) => r.fuente == 'MANUAL') ??
        mejorDe((r) => r.texto == '[decision_final]') ??
        mejorDe((r) => r.texto == '[imagen]') ??
        _reglaDominanteDelParrafo() ??
        mejorDe((_) => true);
  }

  String _origenDiagnosticoFinal() {
    final bool manual = _resultadosActuales.any(
      (_ResultadoDetectado r) => r.fuente == 'MANUAL',
    );
    return manual ? 'manual' : 'automatico';
  }

  String _diagnosticoFinalParaGuardar() {
    final _ResultadoDetectado? principal = _diagnosticoPrincipal();
    if (principal == null) {
      return 'CORRECTO / NO CLASIFICADO (automatico)';
    }
    return '${principal.diagnostico} (${_origenDiagnosticoFinal()})';
  }

  String _normalizarTexto(String texto) {
    return DiagnosticoOcrUtils.normalizarTexto(texto);
  }

  bool _esTextoRuido(String textoNormalizado) {
    return DiagnosticoOcrUtils.esTextoRuido(textoNormalizado);
  }

  List<_HallazgoRegla> _detectarDiagnosticosEnLinea(String textoNormalizado) {
    return ReglasEscritura.detectarEnLinea(textoNormalizado)
        .map(
          (HallazgoRegla h) => _HallazgoRegla(
            texto: h.texto,
            tipo: h.tipo,
            confianza: h.confianza,
          ),
        )
        .toList();
  }


  Future<void> _registrarRevisionManual() async {
    if (_imageFile == null) return;
    final Map<String, bool> seleccion = <String, bool>{
      'OMISION': false,
      'CONTAMINACION': false,
      'DISGREGACION': false,
      'SOLDADURA': false,
      'CORRECTO / NO CLASIFICADO': false,
    };
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext context, void Function(void Function()) setLocal) {
            return AlertDialog(
              title: const Text('Revisión manual'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: seleccion.keys.map((String key) {
                    return CheckboxListTile(
                      value: seleccion[key],
                      onChanged: (bool? v) {
                        setLocal(() {
                          if (key == 'CORRECTO / NO CLASIFICADO' && v == true) {
                            for (final k in seleccion.keys) {
                              seleccion[k] = false;
                            }
                          } else if (v == true) {
                            seleccion['CORRECTO / NO CLASIFICADO'] = false;
                          }
                          seleccion[key] = v ?? false;
                        });
                      },
                      title: Text(key),
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                    );
                  }).toList(),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Guardar'),
                ),
              ],
            );
          },
        );
      },
    );
    if (confirmed != true) return;

    final List<String> elegidos = seleccion.entries
        .where((e) => e.value)
        .map((e) => e.key)
        .toList();
    if (elegidos.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selecciona al menos un error para guardar.')),
      );
      return;
    }

    _resultadosActuales.clear();
    _erroresDetectados.add('[MANUAL] Selección docente: ${elegidos.join(', ')}');
    for (final String diag in elegidos) {
      _resultadosActuales.add(
        _ResultadoDetectado(
          texto: '[revision_manual]',
          diagnostico: diag,
          confianza: 0.95,
          fuente: 'MANUAL',
        ),
      );
    }
    _resultadoDetectado = elegidos.join(' + ');
    _pendienteRevisionManual = false;

    try {
      await _guardarResultadosAnalisis(_imageFile!.path);
      if (!mounted) return;
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Revisión manual guardada correctamente.')),
      );
    } catch (e, st) {
      noteControlled(e, st, 'revisión manual');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No se pudo guardar la revisión manual. ${controlledErrorMessage(e)}',
          ),
        ),
      );
    }
  }


  Color _colorPorDiagnostico(String error) {
    return DiagnosisColors.colorFor(error);
  }

  String _fuenteLegible(String fuente) {
    switch (fuente.toUpperCase()) {
      case 'IA':
        return 'IA';
      case 'REGLAS':
        return 'Reglas';
      case 'MANUAL':
        return 'Revisión manual';
      case 'MIXTO':
        return 'Mixto';
      default:
        return _modoMixto ? 'Mixto' : 'IA';
    }
  }

  @override
  Widget build(BuildContext context) {
    final principal = _diagnosticoPrincipal();
    final bool resultadoEspecial = _resultadoDetectado.contains('ACERCATE') ||
        _resultadoDetectado.contains('SIN ESCRITURA') ||
        _resultadoDetectado.contains('REVISION');
    final diagnosticoVista = resultadoEspecial
        ? _resultadoDetectado
        : principal?.diagnostico ??
            (_imageFile == null ? '' : 'CORRECTO / NO CLASIFICADO');
    final color = DiagnosisColors.colorFor(
      diagnosticoVista.isEmpty ? 'CORRECTO' : diagnosticoVista,
    );
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: ElexisAppBar(
        title: widget.studentDisplayName ?? 'Detector lecto-escrito',
        actions: [
          IconButton(
            tooltip: 'Historial',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => _HistorialPage(
                    evaluacionRepository: _evaluacionRepository,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.history),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _buildZonaImagen()),
                  const SizedBox(height: 10),
                  if (_imageFile != null)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: color.withValues(alpha: 0.55)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            principal == null || resultadoEspecial
                                ? DiagnosisColors.shortLabel(
                                    diagnosticoVista.isEmpty
                                        ? 'CORRECTO'
                                        : diagnosticoVista,
                                  )
                                : '${DiagnosisColors.shortLabel(diagnosticoVista)} '
                                    '${(principal.confianza * 100).toStringAsFixed(0)}%',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: color,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              if (principal != null && !resultadoEspecial)
                                _VerdictChip(
                                  label:
                                      '${(principal.confianza * 100).toStringAsFixed(0)}% confianza',
                                ),
                              _VerdictChip(
                                label: resultadoEspecial
                                    ? (_resultadoDetectado.contains('SIN ESCRITURA')
                                        ? 'Sin texto'
                                        : 'Revisión')
                                    : _fuenteLegible(
                                        principal?.fuente ??
                                            (_modoMixto ? 'MIXTO' : 'IA'),
                                      ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    )
                  else
                    const SizedBox.shrink(),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.tune, size: 18, color: cs.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _modoMixto
                              ? 'Modo mixto (recomendado)'
                              : 'Modo IA estricto',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      Switch(
                        value: _modoMixto,
                        onChanged: _procesando
                            ? null
                            : (bool value) {
                                setState(() => _modoMixto = value);
                              },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_pendienteRevisionManual) ...[
                    FilledButton.icon(
                      onPressed:
                          _procesando ? null : _registrarRevisionManual,
                      icon: const Icon(Icons.rule_rounded),
                      label: const Text('Registrar revisión manual'),
                    ),
                    const SizedBox(height: 8),
                  ],
                  SizedBox(
                    height: 52,
                    child: FilledButton.icon(
                      onPressed: _procesando ? null : _tomarFotoYProcesar,
                      icon: Icon(
                        _procesando
                            ? Icons.hourglass_top_rounded
                            : Icons.camera_alt_rounded,
                      ),
                      label: Text(
                        _procesando ? 'Analizando…' : 'Tomar foto',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildZonaImagen() {
    if (_imageFile == null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context)
              .colorScheme
              .surfaceContainerHighest
              .withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(18),
        ),
        child: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ElexisBrandIllustration(size: 88),
                SizedBox(height: 12),
                Text(
                  'Fotografía el escrito del alumno.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                SizedBox(height: 6),
                Text(
                  'Si hay omisión, contaminación, disgregación o soldadura, se encierra en un recuadro con el porcentaje.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final File image = File(_imageFile!.path);
        if (_imageSize == null) {
          return Image.file(image, fit: BoxFit.contain);
        }

        final FittedSizes fittedSizes = applyBoxFit(
          BoxFit.contain,
          _imageSize!,
          constraints.biggest,
        );
        final Size renderSize = fittedSizes.destination;
        final double offsetX = (constraints.maxWidth - renderSize.width) / 2;
        final double offsetY = (constraints.maxHeight - renderSize.height) / 2;

        final List<_RectMarcado> cajasEscaladas = _detecciones.map((
          _DeteccionVisual deteccion,
        ) {
          final double scaleX = renderSize.width / _imageSize!.width;
          final double scaleY = renderSize.height / _imageSize!.height;
          return _RectMarcado(
            rect: Rect.fromLTWH(
              deteccion.cajaOriginal.left * scaleX + offsetX,
              deteccion.cajaOriginal.top * scaleY + offsetY,
              deteccion.cajaOriginal.width * scaleX,
              deteccion.cajaOriginal.height * scaleY,
            ),
            color: _colorPorDiagnostico(deteccion.diagnostico.tipo),
            etiqueta:
                '${DiagnosisColors.shortLabel(deteccion.diagnostico.tipo)} '
                '${(deteccion.diagnostico.confianza * 100).toStringAsFixed(0)}%',
          );
        }).toList();

        return ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(child: Image.file(image, fit: BoxFit.contain)),
              CustomPaint(
                size: constraints.biggest,
                painter: _RectPainter(cajasEscaladas),
              ),
              if (_procesando)
                ColoredBox(
                  color: Colors.black.withValues(alpha: 0.45),
                  child: const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(color: Colors.white),
                        SizedBox(height: 12),
                        Text(
                          'Analizando…',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _VerdictChip extends StatelessWidget {
  final String label;
  const _VerdictChip({required this.label});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: cs.surface.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: Theme.of(context)
            .textTheme
            .labelMedium
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _RectPainter extends CustomPainter {
  _RectPainter(this.cajas);

  final List<_RectMarcado> cajas;

  @override
  void paint(Canvas canvas, Size size) {
    for (final _RectMarcado marcado in cajas) {
      final Paint paint = Paint()
        ..color = marcado.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3;
      canvas.drawRect(marcado.rect, paint);

      final TextSpan span = TextSpan(
        text: marcado.etiqueta,
        style: TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.bold,
          backgroundColor: marcado.color,
        ),
      );
      final TextPainter textPainter = TextPainter(
        text: span,
        textDirection: TextDirection.ltr,
      )..layout();
      final Offset labelOffset = Offset(
        marcado.rect.left,
        (marcado.rect.top - textPainter.height - 2).clamp(0, size.height),
      );
      textPainter.paint(canvas, labelOffset);
    }
  }

  @override
  bool shouldRepaint(covariant _RectPainter oldDelegate) {
    return oldDelegate.cajas != cajas;
  }
}

class _LecturaOcr {
  const _LecturaOcr({
    required this.texto,
    required this.lineas,
    required this.palabras,
    required this.bloque,
  });

  final String texto;
  final int lineas;
  final int palabras;
  final Rect? bloque;
}

class _HallazgoRegla {
  const _HallazgoRegla({
    required this.texto,
    required this.tipo,
    required this.confianza,
  });

  final String texto;
  final String tipo;
  final double confianza;
}


class _DiagnosticoResultado {
  const _DiagnosticoResultado({required this.tipo, required this.confianza});

  final String tipo;
  final double confianza;
}

class _PrediccionIa {
  const _PrediccionIa({
    required this.diagnostico,
    required this.confianza,
    this.probabilidades = const <double>[],
    this.margen = 1,
  });

  final String diagnostico;
  final double confianza;
  final List<double> probabilidades;
  /// Diferencia entre la 1.a y 2.a probabilidad.
  final double margen;
}

/// Carga modelo.tflite en el teléfono y predice una de las cuatro clases.
class _ModeloIaService {
  static const List<String> _etiquetasFallback = <String>[
    'OMISION',
    'CONTAMINACION',
    'DISGREGACION',
    'SOLDADURA',
  ];

  List<String> _etiquetas = List<String>.from(_etiquetasFallback);
  Interpreter? _interpreter;

  Future<void> init() async {
    if (_interpreter != null) {
      return;
    }

    try {
      await _cargarEtiquetas();
      final InterpreterOptions options = InterpreterOptions()..threads = 2;
      _interpreter = await Interpreter.fromAsset(
        'assets/model/modelo.tflite',
        options: options,
      );
      final Tensor inputTensor = _interpreter!.getInputTensor(0);
      final Tensor outputTensor = _interpreter!.getOutputTensor(0);
      debugPrint(
        'Modelo IA cargado. input=${inputTensor.shape} output=${outputTensor.shape} labels=$_etiquetas',
      );
      if (inputTensor.shape.length == 4) {
        final int h = inputTensor.shape[1];
        final int w = inputTensor.shape[2];
        final int c = inputTensor.shape[3];
        if (h != 224 || w != 224 || c != 3) {
          debugPrint(
            'Aviso: shape esperado [1,224,224,3], recibido ${inputTensor.shape}',
          );
        }
      }
    } catch (e) {
      noteControlled(e, null, 'modelo');
    }
  }

  Future<void> _cargarEtiquetas() async {
    try {
      final String raw = await rootBundle.loadString('assets/model/labels.txt');
      final List<String> loaded = raw
          .split(RegExp(r'\r?\n'))
          .map((String e) => e.trim())
          .where((String e) => e.isNotEmpty)
          .toList();
      if (loaded.length >= 4) {
        _etiquetas = loaded;
      }
    } catch (e) {
      noteControlled(e, null, 'etiquetas del modelo');
      _etiquetas = List<String>.from(_etiquetasFallback);
    }
  }

  Future<_PrediccionIa?> predecirDesdeImagen(
    File imageFile, {
    Rect? crop,
  }) async {
    if (_interpreter == null) {
      await init();
    }
    if (_interpreter == null) {
      return null;
    }

    try {
      final Tensor inputTensor = _interpreter!.getInputTensor(0);
      final List<int> inputShape = inputTensor.shape;
      if (inputShape.length != 4 || inputShape.first != 1) {
        debugPrint('Shape de entrada no soportado: $inputShape');
        return null;
      }

      final int height = inputShape[1];
      final int width = inputShape[2];
      final int channels = inputShape[3];
      if (channels != 1 && channels != 3) {
        debugPrint('Canales no soportados por el preprocesador: $channels');
        return null;
      }

      final Uint8List bytes = await imageFile.readAsBytes();
      img.Image? decoded = img.decodeImage(bytes);
      if (decoded == null) {
        return null;
      }

      if (crop != null &&
          crop.width > 8 &&
          crop.height > 8 &&
          crop.left >= 0 &&
          crop.top >= 0) {
        final int x = crop.left.round().clamp(0, decoded.width - 1);
        final int y = crop.top.round().clamp(0, decoded.height - 1);
        final int w = crop.width.round().clamp(1, decoded.width - x);
        final int h = crop.height.round().clamp(1, decoded.height - y);
        // Padding relativo alrededor del texto OCR.
        final int padX = (w * 0.18).round().clamp(8, 64);
        final int padY = (h * 0.45).round().clamp(8, 72);
        final int x0 = (x - padX).clamp(0, decoded.width - 1);
        final int y0 = (y - padY).clamp(0, decoded.height - 1);
        final int x1 = (x + w + padX).clamp(x0 + 1, decoded.width);
        final int y1 = (y + h + padY).clamp(y0 + 1, decoded.height);
        decoded = img.copyCrop(
          decoded,
          x: x0,
          y: y0,
          width: x1 - x0,
          height: y1 - y0,
        );
      }

      final img.Image resized = img.copyResize(
        decoded,
        width: width,
        height: height,
      );

      final Tensor outputTensor = _interpreter!.getOutputTensor(0);

      // TTA ligero: original + brillo + contraste (misma receta que eval offline).
      final List<List<double>> probsTta = <List<double>>[];
      for (final double gain in <double>[1.0, 1.12, 0.92]) {
        final List<double>? p = _inferirProbabilidades(
          resized: resized,
          channels: channels,
          type: inputTensor.type,
          outputTensor: outputTensor,
          brightnessGain: gain,
        );
        if (p != null && p.isNotEmpty) {
          probsTta.add(p);
        }
      }
      if (probsTta.isEmpty) {
        return null;
      }

      final List<double> probabilidades = List<double>.filled(
        probsTta.first.length,
        0,
      );
      for (final List<double> p in probsTta) {
        for (int i = 0; i < probabilidades.length && i < p.length; i++) {
          probabilidades[i] += p[i];
        }
      }
      for (int i = 0; i < probabilidades.length; i++) {
        probabilidades[i] /= probsTta.length;
      }
      int bestIndex = 0;
      double bestValue = probabilidades[0];
      double secondValue = -1;
      for (int i = 1; i < probabilidades.length; i++) {
        if (probabilidades[i] > bestValue) {
          secondValue = bestValue;
          bestValue = probabilidades[i];
          bestIndex = i;
        } else if (probabilidades[i] > secondValue) {
          secondValue = probabilidades[i];
        }
      }
      if (secondValue < 0 && probabilidades.length > 1) {
        secondValue = 0;
        for (int i = 0; i < probabilidades.length; i++) {
          if (i == bestIndex) continue;
          if (probabilidades[i] > secondValue) {
            secondValue = probabilidades[i];
          }
        }
      }

      final String etiqueta = bestIndex < _etiquetas.length
          ? _etiquetas[bestIndex]
          : 'CLASE_$bestIndex';
      final double margen =
          (bestValue - (secondValue < 0 ? 0 : secondValue)).clamp(0, 1).toDouble();

      // DISGREGACION muy alta y sin margen claro → revision manual (sin forzar 2.a clase).
      if (etiqueta == 'DISGREGACION' && bestValue >= 0.97 && margen < 0.2) {
        debugPrint(
          'IA DISGREGACION alta con margen bajo '
          '(${(bestValue * 100).toStringAsFixed(0)}%, margen ${(margen * 100).toStringAsFixed(0)}%).',
        );
      }

      return _PrediccionIa(
        diagnostico: etiqueta,
        confianza: bestValue.clamp(0, 1).toDouble(),
        probabilidades: List<double>.from(probabilidades),
        margen: margen,
      );
    } catch (e) {
      noteControlled(e, null, 'inferencia');
      return null;
    }
  }

  List<double>? _inferirProbabilidades({
    required img.Image resized,
    required int channels,
    required TensorType type,
    required Tensor outputTensor,
    double brightnessGain = 1,
  }) {
    if (_interpreter == null) {
      return null;
    }
    final dynamic input = _crearTensorEntrada(
      resized: resized,
      channels: channels,
      type: type,
      brightnessGain: brightnessGain,
    );
    final dynamic output = _crearBufferTensor(
      shape: outputTensor.shape,
      type: outputTensor.type,
    );
    _interpreter!.run(input, output);
    final List<double> salida = _extraerValores(output);
    if (salida.isEmpty) {
      return null;
    }
    return _normalizarProbabilidades(salida);
  }

  void dispose() {
    _interpreter?.close();
    _interpreter = null;
  }

  dynamic _crearTensorEntrada({
    required img.Image resized,
    required int channels,
    required TensorType type,
    double brightnessGain = 1,
  }) {
    if (type == TensorType.float32) {
      return <dynamic>[
        List.generate(resized.height, (int y) {
          return List.generate(resized.width, (int x) {
            final img.Pixel pixel = resized.getPixel(x, y);
            final double r = (pixel.r.toDouble() * brightnessGain).clamp(0, 255);
            final double g = (pixel.g.toDouble() * brightnessGain).clamp(0, 255);
            final double b = (pixel.b.toDouble() * brightnessGain).clamp(0, 255);
            if (channels == 1) {
              final double gris = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0;
              return <double>[gris];
            }
            return <double>[r / 255.0, g / 255.0, b / 255.0];
          });
        }),
      ];
    }

    return <dynamic>[
      List.generate(resized.height, (int y) {
        return List.generate(resized.width, (int x) {
          final img.Pixel pixel = resized.getPixel(x, y);
          final int r = pixel.r.toInt();
          final int g = pixel.g.toInt();
          final int b = pixel.b.toInt();
          if (channels == 1) {
            final int gris = ((0.299 * r + 0.587 * g + 0.114 * b)).round();
            return <int>[gris];
          }
          return <int>[r, g, b];
        });
      }),
    ];
  }

  dynamic _crearBufferTensor({
    required List<int> shape,
    required TensorType type,
  }) {
    final num fill = type == TensorType.float32 ? 0.0 : 0;
    return _crearListaRecursiva(shape, fill);
  }

  dynamic _crearListaRecursiva(List<int> shape, num fill) {
    if (shape.isEmpty) {
      return fill;
    }
    return List<dynamic>.generate(
      shape.first,
      (_) => _crearListaRecursiva(shape.sublist(1), fill),
    );
  }

  List<double> _extraerValores(dynamic data) {
    final List<double> valores = <double>[];
    void recorrer(dynamic nodo) {
      if (nodo is List) {
        for (final dynamic item in nodo) {
          recorrer(item);
        }
      } else if (nodo is num) {
        valores.add(nodo.toDouble());
      }
    }

    recorrer(data);
    return valores;
  }

  List<double> _normalizarProbabilidades(List<double> raw) {
    if (raw.isEmpty) {
      return raw;
    }

    final double suma = raw.fold(0.0, (double acc, double e) => acc + e);
    final bool pareceProbabilidades =
        raw.every((double e) => e >= 0 && e <= 1) &&
        suma > 0.95 &&
        suma < 1.05;
    if (pareceProbabilidades) {
      return raw;
    }

    final double maxLogit = raw.reduce(
      (double a, double b) => a > b ? a : b,
    );
    final List<double> exps = raw.map((double x) => math.exp(x - maxLogit)).toList();
    final double total = exps.fold(0.0, (double a, double b) => a + b);
    if (total == 0) {
      return List<double>.filled(raw.length, 1 / raw.length);
    }
    return exps.map((double e) => e / total).toList();
  }
}

class _DeteccionVisual {
  const _DeteccionVisual({
    required this.cajaOriginal,
    required this.textoOriginal,
    required this.diagnostico,
  });

  final Rect cajaOriginal;
  final String textoOriginal;
  final _DiagnosticoResultado diagnostico;
}

class _RectMarcado {
  const _RectMarcado({
    required this.rect,
    required this.color,
    required this.etiqueta,
  });

  final Rect rect;
  final Color color;
  final String etiqueta;
}

class _ResultadoDetectado {
  const _ResultadoDetectado({
    required this.texto,
    required this.diagnostico,
    required this.confianza,
    required this.fuente,
  });

  final String texto;
  final String diagnostico;
  final double confianza;
  final String fuente;
}

class _Evaluacion {
  const _Evaluacion({
    this.id,
    required this.imagePath,
    required this.textoDetectado,
    required this.diagnostico,
    required this.fechaIso,
    required this.confianza,
  });

  final int? id;
  final String imagePath;
  final String textoDetectado;
  final String diagnostico;
  final String fechaIso;
  final double confianza;

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'id': id,
      'image_path': imagePath,
      'texto_detectado': textoDetectado,
      'diagnostico': diagnostico,
      'fecha_iso': fechaIso,
      'confianza': confianza,
    };
  }

  factory _Evaluacion.fromMap(Map<String, Object?> map) {
    return _Evaluacion(
      id: map['id'] as int?,
      imagePath: map['image_path']! as String,
      textoDetectado: map['texto_detectado']! as String,
      diagnostico: map['diagnostico']! as String,
      fechaIso: map['fecha_iso']! as String,
      confianza: (map['confianza']! as num).toDouble(),
    );
  }
}

class _FirebaseEvaluacionRepository {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;
  bool _inicializado = false;

  Future<void> init() async {
    if (_inicializado) {
      return;
    }
    _inicializado = true;
  }

  Future<void> guardarEvaluaciones({
    required List<_Evaluacion> evaluaciones,
    required String imagePath,
    required DateTime fecha,
    required String usuario,
  }) async {
    if (evaluaciones.isEmpty) {
      return;
    }

    try {
      final String uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      if (uid.isEmpty) return;
      final String? imageUrl = await _subirImagen(imagePath, fecha, uid);
      final WriteBatch batch = _firestore.batch();

      for (final _Evaluacion evaluacion in evaluaciones) {
        final DocumentReference<Map<String, dynamic>> docRef = _firestore
            .collection('users')
            .doc(uid)
            .collection('evaluaciones')
            .doc();
        batch.set(docRef, <String, dynamic>{
          'texto': evaluacion.textoDetectado,
          'diagnostico': evaluacion.diagnostico,
          'imagen_url': imageUrl ?? '',
          'fecha': Timestamp.fromDate(fecha),
          'usuario': usuario == uid ? usuario : uid,
          'confianza': evaluacion.confianza,
        });
      }

      await batch.commit();
    } catch (e) {
      noteControlled(e, null, 'Firebase');
    }
  }

  Future<String?> _subirImagen(
    String imagePath,
    DateTime fecha,
    String teacherUid,
  ) async {
    try {
      final String safeUid = teacherUid.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final String nombreArchivo =
          '${fecha.millisecondsSinceEpoch}_${p.basename(imagePath)}';
      final Reference referencia = _storage.ref().child(
        'diagnosticos/$safeUid/$nombreArchivo',
      );
      final UploadTask tarea = referencia.putFile(
        File(imagePath),
        SettableMetadata(
          contentType: 'image/jpeg',
          customMetadata: {'teacherUid': teacherUid},
        ),
      );
      await tarea;
      return await referencia.getDownloadURL();
    } catch (e) {
      noteControlled(e, null, 'Storage');
      return null;
    }
  }
}

class _EvaluacionRepository {
  Database? _db;

  Future<void> init() async {
    if (_db != null) {
      return;
    }

    final String databasesPath = await getDatabasesPath();
    final String dbPath = p.join(databasesPath, 'elexis_detector_eval.db');
    _db = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (Database db, int version) async {
        await db.execute('''
          CREATE TABLE evaluaciones(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            image_path TEXT NOT NULL,
            texto_detectado TEXT NOT NULL,
            diagnostico TEXT NOT NULL,
            fecha_iso TEXT NOT NULL,
            confianza REAL NOT NULL
          )
        ''');
      },
    );
  }

  Future<void> insertarEvaluacion(_Evaluacion evaluacion) async {
    await init();
    await _db!.insert('evaluaciones', evaluacion.toMap());
  }

  Future<List<_Evaluacion>> listarEvaluaciones() async {
    await init();
    final List<Map<String, Object?>> rows = await _db!.query(
      'evaluaciones',
      orderBy: 'fecha_iso DESC, id DESC',
    );
    return rows.map(_Evaluacion.fromMap).toList();
  }
}

class _HistorialPage extends StatefulWidget {
  const _HistorialPage({required this.evaluacionRepository});

  final _EvaluacionRepository evaluacionRepository;

  @override
  State<_HistorialPage> createState() => _HistorialPageState();
}

class _HistorialPageState extends State<_HistorialPage> {
  late Future<List<_Evaluacion>> _futureEvaluaciones;

  @override
  void initState() {
    super.initState();
    _futureEvaluaciones = widget.evaluacionRepository.listarEvaluaciones();
  }

  Future<void> _recargar() async {
    setState(() {
      _futureEvaluaciones = widget.evaluacionRepository.listarEvaluaciones();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: const ElexisAppBar(title: 'Historial de evaluaciones'),
      body: RefreshIndicator(
        onRefresh: _recargar,
        child: FutureBuilder<List<_Evaluacion>>(
          future: _futureEvaluaciones,
          builder:
              (
                BuildContext context,
                AsyncSnapshot<List<_Evaluacion>> snapshot,
              ) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (snapshot.hasError) {
                  return ListView(
                    children: [
                      const SizedBox(height: 80),
                      Center(
                        child: Text(
                          'Error al cargar historial: ${snapshot.error}',
                        ),
                      ),
                    ],
                  );
                }

                final List<_Evaluacion> evaluaciones =
                    snapshot.data ?? <_Evaluacion>[];
                if (evaluaciones.isEmpty) {
                  return ListView(
                    children: const [
                      SizedBox(height: 80),
                      Center(
                        child: Text('No hay evaluaciones guardadas todavia.'),
                      ),
                    ],
                  );
                }

                return ListView.separated(
                  itemCount: evaluaciones.length,
                  separatorBuilder: (BuildContext context, int index) =>
                      const Divider(height: 1),
                  itemBuilder: (BuildContext context, int index) {
                    final _Evaluacion item = evaluaciones[index];
                    return ListTile(
                      leading: AnalysisImagePreview(
                        source: item.imagePath,
                        width: 48,
                        height: 48,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      title: Text(item.diagnostico),
                      subtitle: Text(
                        '${_fechaLegible(item.fechaIso)} - ${(item.confianza * 100).toStringAsFixed(0)}%',
                      ),
                      onTap: () => showAnalysisImageDialog(
                        context,
                        item.imagePath,
                      ),
                    );
                  },
                );
              },
        ),
      ),
    );
  }

  String _fechaLegible(String iso) {
    final DateTime fecha = DateTime.tryParse(iso)?.toLocal() ?? DateTime.now();
    String dosDigitos(int n) => n.toString().padLeft(2, '0');
    return '${dosDigitos(fecha.day)}/${dosDigitos(fecha.month)}/${fecha.year} '
        '${dosDigitos(fecha.hour)}:${dosDigitos(fecha.minute)}';
  }
}
