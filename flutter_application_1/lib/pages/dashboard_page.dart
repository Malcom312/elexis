import 'dart:async';

import 'package:flutter/material.dart';

import '../db/db_provider.dart';
import '../services/controlled_exception.dart';
import '../models/models.dart';
import '../widgets/elexis_app_bar.dart';

class _GuideStep {
  final IconData icon;
  final String title;
  final String intro;
  final List<String> bullets;

  const _GuideStep({
    required this.icon,
    required this.title,
    required this.intro,
    this.bullets = const [],
  });
}

class DashboardPage extends StatefulWidget {
  final int userId;
  final void Function(bool) onThemeChange;
  final void Function(int?) onUserChange;

  /// Construye la pantalla principal de la app (después del dashboard).
  final WidgetBuilder startBuilder;

  /// Si es true, al pulsar "Empezar" reemplaza el dashboard.
  final bool replaceOnStart;

  /// Si es true, al terminar o saltar se cierra esta pantalla y se vuelve atrás.
  final bool closeOnFinish;

  /// Si es true, muestra AppBar con botón atrás (útil cuando se abre desde Perfil).
  final bool showAppBar;

  /// Callback opcional al pulsar "Empezar" (p. ej. marcar guía como vista).
  final FutureOr<void> Function()? onStarted;

  const DashboardPage({
    super.key,
    required this.userId,
    required this.onThemeChange,
    required this.onUserChange,
    required this.startBuilder,
    this.replaceOnStart = true,
    this.closeOnFinish = false,
    this.showAppBar = false,
    this.onStarted,
  });

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  UserModel? _user;
  bool _loading = true;
  late final PageController _pageController;
  int _page = 0;

  static const List<_GuideStep> _steps = [
    _GuideStep(
      icon: Icons.waving_hand_rounded,
      title: 'Bienvenida',
      intro:
          'E-Lexis te ayuda a organizar cursos y alumnos, y a registrar análisis de escritura con imagen y resultados.',
      bullets: [
        'Esta guía tiene varios pasos: léelos en orden o salta al final si ya conoces la app.',
        'Puedes avanzar con «Siguiente» o deslizando el dedo hacia un lado.',
      ],
    ),
    _GuideStep(
      icon: Icons.menu_book_rounded,
      title: 'Paso 1 — Cursos',
      intro:
          'Los cursos son grupos donde ordenas a tus alumnos (un aula, un nivel, un grupo de apoyo, etc.).',
      bullets: [
        'En el menú principal toca «Cursos».',
        'Pulsa el botón + en la parte superior y escribe el nombre del curso.',
        'La descripción es opcional; sirve para recordar de qué va ese grupo.',
      ],
    ),
    _GuideStep(
      icon: Icons.groups_rounded,
      title: 'Paso 2 — Alumnos',
      intro: 'Cada curso tiene su propia lista de estudiantes.',
      bullets: [
        'Entra tocando un curso de la lista.',
        'Pulsa + para añadir un alumno: nombre, edad y grado.',
        'Desde ahí podrás abrir la ficha de cada alumno para trabajar con él.',
      ],
    ),
    _GuideStep(
      icon: Icons.document_scanner_rounded,
      title: 'Paso 3 — Análisis e informes',
      intro:
          'En la ficha del alumno registras una muestra de escritura y el resultado del análisis.',
      bullets: [
        'Sube una imagen con la cámara o la galería.',
        'Pulsa «Analizar» para guardar el resultado en el historial del alumno.',
        'Si lo necesitas, genera un PDF para compartir o archivar.',
        'El historial guarda análisis anteriores del mismo alumno.',
      ],
    ),
    _GuideStep(
      icon: Icons.insights_rounded,
      title: 'Paso 4 — Estadísticas y calendario',
      intro: 'Revisa tu actividad general y el seguimiento por día.',
      bullets: [
        '«Estadísticas» agrupa por tipo de observación los análisis que ya guardaste.',
        '«Calendario» te muestra cuántos análisis se realizaron por día y te ayuda a seguir el progreso.',
      ],
    ),
    _GuideStep(
      icon: Icons.person_rounded,
      title: 'Paso 5 — Perfil',
      intro: 'Gestiona tu cuenta y tus datos personales.',
      bullets: [
        'En «Perfil» puedes actualizar tu información y foto.',
        'También puedes exportar tus datos en JSON o PDF.',
        'Si lo necesitas, desde ahí puedes cerrar sesión y cambiar de cuenta.',
      ],
    ),
    _GuideStep(
      icon: Icons.manage_accounts_rounded,
      title: 'Paso 6 — Ajustes y administración',
      intro:
          'Personaliza la app y revisa información global cuando tengas rol administrador.',
      bullets: [
        'En «Ajustes» eliges el estilo visual (claro, oscuro o pastel).',
        'El panel «Admin» solo aparece para usuarios administradores.',
        'Desde «Admin» puedes consultar resúmenes globales de uso de la plataforma.',
      ],
    ),
  ];

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _loadUser();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _loadUser() async {
    setState(() => _loading = true);
    try {
      _user = await DBProvider.db.getUserById(widget.userId);
    } catch (e, st) {
      noteControlled(e, st, 'guía');
    }
    if (!mounted) return;
    setState(() => _loading = false);
  }

  Future<void> _start() async {
    final started = widget.onStarted;
    if (started != null) {
      await started();
    }
    if (!mounted) return;
    if (widget.closeOnFinish) {
      Navigator.pop(context);
      return;
    }
    // La primera vez AuthGate cambia a la app al marcar la guía como vista.
    // No reemplazamos la ruta: eso quitaba la sesión y la guía no podía volver.
    if (started != null && widget.replaceOnStart) return;
    final route = MaterialPageRoute(builder: widget.startBuilder);
    if (widget.replaceOnStart) {
      Navigator.pushReplacement(context, route);
    } else {
      Navigator.push(context, route);
    }
  }

  void _goToPage(int index) {
    if (index < 0 || index >= _steps.length) return;
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final welcomeName =
        _user?.name == null ? 'Bienvenido/a' : 'Bienvenido/a, ${_user!.name}';

    return Scaffold(
      appBar: widget.showAppBar
          ? const ElexisAppBar(title: 'Guía de uso')
          : null,
      body: _loading
          ? Center(child: CircularProgressIndicator(color: cs.primary))
          : SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          welcomeName,
                          style: tt.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Paso ${_page + 1} de ${_steps.length}',
                          style: tt.labelLarge?.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: (_page + 1) / _steps.length,
                            minHeight: 6,
                            backgroundColor: cs.surfaceContainerHighest,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(
                            _steps.length,
                            (i) => Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 3),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                width: i == _page ? 22 : 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(4),
                                  color: i == _page
                                      ? cs.primary
                                      : cs.outlineVariant,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: PageView.builder(
                      controller: _pageController,
                      itemCount: _steps.length,
                      onPageChanged: (i) => setState(() => _page = i),
                      itemBuilder: (context, i) {
                        final step = _steps[i];
                        return SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                          child: _StepContent(step: step),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextButton(
                          onPressed: _start,
                          child: const Text('Saltar guía e ir a la app'),
                        ),
                        Row(
                          children: [
                            if (_page > 0)
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => _goToPage(_page - 1),
                                  icon: const Icon(Icons.arrow_back_rounded),
                                  label: const Text('Atrás'),
                                ),
                              ),
                            if (_page > 0) const SizedBox(width: 12),
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: () {
                                  if (_page >= _steps.length - 1) {
                                    _start();
                                  } else {
                                    _goToPage(_page + 1);
                                  }
                                },
                                icon: Icon(
                                  _page >= _steps.length - 1
                                      ? Icons.play_arrow_rounded
                                      : Icons.arrow_forward_rounded,
                                ),
                                label: Text(
                                  _page >= _steps.length - 1
                                      ? 'Empezar'
                                      : 'Siguiente',
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (widget.showAppBar) ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.close_rounded),
                            label: const Text('Cerrar guía'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _StepContent extends StatelessWidget {
  final _GuideStep step;

  const _StepContent({required this.step});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: CircleAvatar(
            radius: 40,
            backgroundColor: cs.primaryContainer,
            child: Icon(step.icon, size: 40, color: cs.onPrimaryContainer),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          step.title,
          style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        Text(
          step.intro,
          style: tt.bodyLarge?.copyWith(height: 1.35),
          textAlign: TextAlign.center,
        ),
        if (step.bullets.isNotEmpty) ...[
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.lightbulb_outline_rounded,
                          size: 20, color: cs.tertiary),
                      const SizedBox(width: 8),
                      Text(
                        'En la práctica',
                        style: tt.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ...step.bullets.map(
                    (t) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.check_circle_outline_rounded,
                            size: 20,
                            color: cs.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(t, style: tt.bodyMedium?.copyWith(height: 1.35)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
