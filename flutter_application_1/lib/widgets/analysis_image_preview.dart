import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';

import '../services/controlled_exception.dart';
import '../services/diagnosis_image_store.dart';

/// Muestra la foto de un diagnóstico desde archivo local o URL de Firebase.
///
/// Las URLs de Storage se descargan con la sesión autenticada. `Image.network`
/// suele fallar (403) cuando las reglas exigen usuario logueado.
class AnalysisImagePreview extends StatefulWidget {
  final String? source;
  final String? fallbackSource;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;

  const AnalysisImagePreview({
    super.key,
    required this.source,
    this.fallbackSource,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
  });

  @override
  State<AnalysisImagePreview> createState() => _AnalysisImagePreviewState();
}

class _AnalysisImagePreviewState extends State<AnalysisImagePreview> {
  File? _file;
  Uint8List? _bytes;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_resolve());
  }

  @override
  void didUpdateWidget(covariant AnalysisImagePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source ||
        oldWidget.fallbackSource != widget.fallbackSource) {
      unawaited(_resolve(reset: true));
    }
  }

  List<String> get _candidates {
    final out = <String>[];
    void add(String? raw) {
      final v = raw?.trim();
      if (v == null || v.isEmpty) return;
      if (!out.contains(v)) out.add(v);
    }

    add(widget.source);
    add(widget.fallbackSource);
    return out;
  }

  Future<void> _resolve({bool reset = false}) async {
    if (reset && mounted) {
      setState(() {
        _loading = true;
        _file = null;
        _bytes = null;
      });
    }

    File? local;
    final urls = <String>[];
    for (final path in _candidates) {
      if (DiagnosisImageStore.isNetworkUrl(path)) {
        urls.add(path);
        continue;
      }
      final file = File(path);
      if (await file.exists()) {
        local = file;
        break;
      }
    }

    if (local != null) {
      if (!mounted) return;
      setState(() {
        _file = local;
        _loading = false;
      });
      return;
    }

    for (final url in urls) {
      try {
        final data = await FirebaseStorage.instance
            .refFromURL(url)
            .getData(15 * 1024 * 1024);
        if (data != null && data.isNotEmpty) {
          if (!mounted) return;
          setState(() {
            _bytes = data;
            _loading = false;
          });
          return;
        }
      } catch (e, st) {
        noteControlled(e, st, 'descargar foto');
      }
    }

    if (!mounted) return;
    setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final placeholder = Container(
      width: widget.width,
      height: widget.height,
      color: cs.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(
        Icons.image_not_supported_outlined,
        color: cs.onSurfaceVariant,
        size: (widget.height ?? 48) * 0.45,
      ),
    );

    Widget image;
    if (_loading) {
      image = SizedBox(
        width: widget.width,
        height: widget.height,
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: cs.primary,
            ),
          ),
        ),
      );
    } else if (_file != null) {
      image = Image.file(
        _file!,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        errorBuilder: (_, __, ___) => placeholder,
      );
    } else if (_bytes != null) {
      image = Image.memory(
        _bytes!,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        errorBuilder: (_, __, ___) => placeholder,
      );
    } else {
      image = placeholder;
    }

    if (widget.borderRadius != null) {
      return ClipRRect(borderRadius: widget.borderRadius!, child: image);
    }
    return image;
  }
}

/// Diálogo con zoom para ver la foto del diagnóstico.
Future<void> showAnalysisImageDialog(
  BuildContext context,
  String? source, {
  String? fallbackSource,
}) async {
  final path = source?.trim();
  final fallback = fallbackSource?.trim();
  if ((path == null || path.isEmpty) &&
      (fallback == null || fallback.isEmpty)) {
    return;
  }

  await showDialog<void>(
    context: context,
    builder: (_) => Dialog(
      backgroundColor: Colors.black,
      insetPadding: const EdgeInsets.all(12),
      child: Stack(
        children: [
          InteractiveViewer(
            minScale: 0.5,
            maxScale: 4,
            child: AnalysisImagePreview(
              source: path,
              fallbackSource: fallback,
              fit: BoxFit.contain,
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: IconButton(
              icon: const Icon(Icons.close, color: Colors.white),
              onPressed: () => Navigator.pop(context),
            ),
          ),
        ],
      ),
    ),
  );
}
