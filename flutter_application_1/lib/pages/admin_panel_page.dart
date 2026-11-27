import 'dart:async';

import 'package:flutter/material.dart';

import '../services/admin_overview.dart';
import '../services/controlled_exception.dart';
import '../services/elexis_cloud_repository.dart';
import '../theme/diagnosis_colors.dart';
import '../theme/elexis_brand.dart';
import '../widgets/elexis_app_bar.dart';
import '../widgets/teacher_access_section.dart';

/// Panel administrativo: actividad compartida del colegio y cursos de esta cuenta.
class AdminPanelPage extends StatefulWidget {
  final int userId;

  const AdminPanelPage({super.key, required this.userId});

  @override
  State<AdminPanelPage> createState() => _AdminPanelPageState();
}

class _AdminPanelPageState extends State<AdminPanelPage> {
  StreamSubscription<AdminOverview>? _live;
  Timer? _poll;
  bool _loading = true;
  bool _liveOk = false;
  String? _error;
  String? _syncNote;
  AdminOverview? _overview;
  DateTime? _updatedAt;

  @override
  void initState() {
    super.initState();
    _escuchar();
  }

  @override
  void dispose() {
    _live?.cancel();
    _poll?.cancel();
    super.dispose();
  }

  void _escuchar() {
    _poll?.cancel();
    _live?.cancel();
    _live = ElexisCloudRepository.instance.watchAdminOverview().listen(
      (overview) {
        if (!mounted) return;
        setState(() {
          _overview = overview;
          _loading = false;
          _error = null;
          _syncNote = null;
          _liveOk = true;
          _updatedAt = DateTime.now();
        });
      },
      onError: (Object err) {
        if (!mounted) return;
        _live?.cancel();
        _live = null;
        _empezarSondeo(err);
      },
    );
  }

  void _empezarSondeo(Object err) {
    _liveOk = false;
    _poll?.cancel();
    _cargar(showError: _overview == null, fallbackError: err);
    _poll = Timer.periodic(const Duration(seconds: 20), (_) {
      _cargar(showError: false);
    });
  }

  Future<void> _cargar({bool showError = true, Object? fallbackError}) async {
    if (_overview == null && mounted) {
    setState(() {
      _loading = true;
      _error = null;
    });
    }
    try {
      final overview = await ElexisCloudRepository.instance.fetchAdminOverview();
      if (!mounted) return;
      setState(() {
        _overview = overview;
        _loading = false;
        _error = null;
        _liveOk = false;
        _updatedAt = DateTime.now();
        _syncNote = 'Se actualiza cada 20 segundos.';
      });
    } catch (err, st) {
      noteControlled(err, st, 'panel administrativo');
      if (!mounted || !showError) return;
      setState(() {
        _error = controlledErrorMessage(fallbackError ?? err);
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final overview = _overview;
    return Scaffold(
      appBar: ElexisAppBar(
        title: 'Administración',
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Actualizar',
            onPressed: _loading ? null : () => _cargar(showError: true),
          ),
        ],
      ),
      body: _loading && overview == null
          ? const Center(child: CircularProgressIndicator())
          : _error != null && overview == null
              ? _ErrorBody(
                  message: _error!,
                  onRetry: _escuchar,
                )
              : overview == null
                  ? const SizedBox.shrink()
                  : RefreshIndicator(
                      onRefresh: () => _cargar(showError: true),
                      child: AdminPanelBody(
                        overview: overview,
                        live: _liveOk,
                        updatedAt: _updatedAt,
                        syncNote: _syncNote,
                      ),
                    ),
    );
  }
}

class AdminPanelBody extends StatefulWidget {
  final AdminOverview overview;
  final bool live;
  final DateTime? updatedAt;
  final String? syncNote;

  const AdminPanelBody({
    super.key,
    required this.overview,
    this.live = false,
    this.updatedAt,
    this.syncNote,
  });

  @override
  State<AdminPanelBody> createState() => _AdminPanelBodyState();
}

class _AdminPanelBodyState extends State<AdminPanelBody> {
  final _search = TextEditingController();
  AdminPeriod _period = AdminPeriod.all;
  String? _teacher;
  String? _diagnosis;
  bool _allStudents = false;
  bool _allRecent = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _resetLists() {
    _allStudents = false;
    _allRecent = false;
  }

  String _periodLabel(AdminPeriod period) {
    switch (period) {
      case AdminPeriod.all:
        return 'Todo';
      case AdminPeriod.today:
        return 'Hoy';
      case AdminPeriod.week:
        return '7 días';
      case AdminPeriod.month:
        return '30 días';
    }
  }

  String _filterCaption() {
    final parts = <String>[
      if (_teacher != null) _teacher!,
      if (_diagnosis != null) _diagnosis!,
    ];
    if (parts.isEmpty) return 'Toca un profesor o un diagnóstico para acotar';
    return parts.join(' · ');
  }

  List<AdminTeacherRow> _teachersMatching(List<AdminTeacherRow> rows) {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return rows;
    return rows
        .where(
          (teacher) =>
              teacher.name.toLowerCase().contains(q) ||
              teacher.topDiagnosis.toLowerCase().contains(q),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.overview.records;
    final focused = filterAdminRecords(
      base,
      teacher: _teacher,
      diagnosisLabel: _diagnosis,
    );
    final inPeriod = filterAdminRecords(focused, period: _period);
    final forBars = filterAdminRecords(
      filterAdminRecords(base, period: _period),
      teacher: _teacher,
    );
    final forTeachers = filterAdminRecords(
      filterAdminRecords(base, period: _period),
      diagnosisLabel: _diagnosis,
    );
    final overview = AdminOverview.build(
      records: inPeriod,
      courses: widget.overview.courses,
    );
    final rhythm = AdminOverview.build(
      records: focused,
      courses: const [],
    );
    final bars = AdminOverview.build(records: forBars, courses: const []);
    final teacherRows =
        AdminOverview.build(records: forTeachers, courses: const []).teachers;
    final shownTeachers = _teachersMatching(teacherRows);
    final lists = AdminLists.filter(overview, _search.text);
    final hasFilter =
        _period != AdminPeriod.all || _teacher != null || _diagnosis != null;
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Actividad del colegio',
                style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            _LiveBadge(live: widget.live),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          widget.live
              ? 'En vivo: un diagnóstico nuevo aparece solo, sin recargar.'
              : (widget.syncNote ??
                  'Diagnósticos compartidos de todos los profesores.'),
          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        if (widget.updatedAt != null)
          Text(
            'Visto ${formatAdminDate(widget.updatedAt)}',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final period in AdminPeriod.values)
              ChoiceChip(
                label: Text(
                  '${_periodLabel(period)} · ${countAdminPeriod(focused, period)}',
                ),
                selected: _period == period,
                onSelected: (_) => setState(() {
                  _period = period;
                  _resetLists();
                }),
              ),
          ],
        ),
        if (hasFilter) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() {
                _period = AdminPeriod.all;
                _teacher = null;
                _diagnosis = null;
                _resetLists();
              }),
              icon: const Icon(Icons.filter_alt_off_rounded),
              label: const Text('Quitar filtros'),
            ),
          ),
        ],
        const SizedBox(height: 8),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {
            _allStudents = false;
            _allRecent = false;
          }),
          decoration: InputDecoration(
            hintText: 'Buscar estudiante, profesor o diagnóstico',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Limpiar',
                    onPressed: () {
                      _search.clear();
                      setState(() {});
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
            filled: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 14),
        TeacherAccessSection(records: widget.overview.records),
        const SizedBox(height: 12),
        _KpiWrap(overview: overview),
        const SizedBox(height: 12),
        _SectionCard(
          title: 'Ritmo',
          subtitle: _filterCaption(),
                    child: Column(
                      children: [
              _InfoLine(
                icon: Icons.today_rounded,
                label: 'Hoy',
                value: '${rhythm.today}',
              ),
              _InfoLine(
                icon: Icons.date_range_rounded,
                label: 'Últimos 7 días',
                value: '${rhythm.last7Days}',
              ),
              _InfoLine(
                icon: Icons.history_rounded,
                label: 'Los 7 días anteriores',
                value: '${rhythm.previous7Days}',
              ),
              _InfoLine(
                icon: Icons.speed_rounded,
                label: 'Confianza media',
                value: overview.diagnoses == 0
                    ? '—'
                    : formatPercent(overview.avgConfidence),
              ),
              _InfoLine(
                icon: Icons.photo_outlined,
                label: 'Con foto',
                value: overview.diagnoses == 0
                    ? '0'
                    : '${overview.withPhoto} de ${overview.diagnoses}',
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          title: 'Cómo salen los escritos',
          subtitle: bars.diagnoses == 0
              ? 'Toca una barra para filtrar el panel'
              : 'Toca una barra para filtrar · lo más frecuente: ${bars.topDiagnosis}',
          child: bars.byDiagnosis.isEmpty
              ? const Text('Todavía no hay diagnósticos en este filtro.')
              : Column(
                  children: [
                    for (final entry in bars.byDiagnosis.entries)
                      _DiagnosisBar(
                        label: entry.key,
                        value: entry.value,
                        total: bars.diagnoses,
                        selected: _diagnosis == entry.key,
                        onTap: () => setState(() {
                          _diagnosis = _diagnosis == entry.key ? null : entry.key;
                          _resetLists();
                        }),
                      ),
                  ],
                ),
        ),
        if (overview.bySource.isNotEmpty) ...[
          const SizedBox(height: 12),
          _SectionCard(
            title: 'De dónde salió el resultado',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in overview.bySource.entries)
                  Chip(
                    avatar: CircleAvatar(
                      backgroundColor: ElexisBrand.green,
                      child: Text(
                        '${entry.value}',
                        style: const TextStyle(color: Colors.white, fontSize: 11),
                      ),
                    ),
                    label: Text(entry.key),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        _SectionCard(
          title: 'Profesores',
          subtitle: 'Toca un nombre para ver solo sus diagnósticos',
          child: shownTeachers.isEmpty
              ? const Text('Ningún profesor coincide con este filtro.')
              : Column(
                  children: [
                    for (final teacher in shownTeachers)
                      _PersonTile(
                        icon: Icons.person_outline_rounded,
                        title: teacher.name,
                        subtitle:
                            '${teacher.students} estudiantes · último ${formatAdminDate(teacher.lastAt)}',
                        trailing: '${teacher.diagnoses}',
                        footer:
                            '${teacher.topDiagnosis} · media ${formatPercent(teacher.avgConfidence)}',
                        accent: DiagnosisColors.colorFor(teacher.topDiagnosis),
                        selected: _teacher == teacher.name,
                        onTap: () => setState(() {
                          _teacher = _teacher == teacher.name ? null : teacher.name;
                          _resetLists();
                        }),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          title: 'Estudiantes',
          subtitle: '${lists.students.length} con historial compartido',
          child: _limited(
            items: lists.students,
            expanded: _allStudents,
            empty: 'Ningún estudiante coincide con la búsqueda.',
            onToggle: () => setState(() => _allStudents = !_allStudents),
            tile: (student) => _PersonTile(
              icon: Icons.school_outlined,
              title: student.name,
              subtitle:
                  '${student.teachers} profesor${student.teachers == 1 ? '' : 'es'} · ${formatAdminDate(student.lastAt)}',
              trailing: '${student.diagnoses}',
              footer:
                  '${student.latestDiagnosis} ${formatPercent(student.latestConfidence)} · ${student.latestTeacher}'
                  '${student.latestHasPhoto ? '' : ' · sin foto'}',
              accent: DiagnosisColors.colorFor(student.latestDiagnosis),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          title: 'Últimos diagnósticos',
          subtitle: '${lists.recent.length} en la lista',
          child: _limited(
            items: lists.recent,
            expanded: _allRecent,
            limit: 8,
            empty: 'No hay diagnósticos para esta búsqueda.',
            onToggle: () => setState(() => _allRecent = !_allRecent),
            tile: (record) => _PersonTile(
              icon: record.hasPhoto
                  ? Icons.image_outlined
                  : Icons.hide_image_outlined,
              title: record.studentName,
              subtitle:
                  '${record.teacherName} · ${formatAdminDate(record.at)}',
              trailing: formatPercent(_shownConfidence(record.confidence)),
              footer: record.evidenceCount == 0
                  ? '${record.diagnosisLabel} · ${record.sourceLabel}'
                  : '${record.diagnosisLabel} · ${record.sourceLabel} · ${record.evidenceCount} evidencias',
              accent: DiagnosisColors.colorFor(record.diagnosis),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          title: 'Cursos de esta cuenta',
          subtitle: overview.courses.isEmpty
              ? 'Esta sesión no tiene cursos propios'
              : '${overview.courses.length} cursos · ${overview.rosterStudents} alumnos',
          child: overview.courses.isEmpty
              ? const Text(
                  'Los números de arriba siguen incluyendo los diagnósticos de los demás profesores.',
                )
              : Column(
                  children: [
                    for (final course in overview.courses)
                      _PersonTile(
                        icon: Icons.menu_book_outlined,
                        title: course.name,
                        subtitle: course.detail.isEmpty
                            ? 'Sin descripción'
                            : course.detail,
                        trailing: '${course.students}',
                        footer: course.students == 1
                            ? '1 alumno'
                            : '${course.students} alumnos',
                        accent: ElexisBrand.sectionCourses,
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _limited<T>({
    required List<T> items,
    required bool expanded,
    required Widget Function(T item) tile,
    required VoidCallback onToggle,
    required String empty,
    int limit = 6,
  }) {
    if (items.isEmpty) return Text(empty);
    final visible = expanded ? items : items.take(limit).toList();
    return Column(
                    children: [
        for (final item in visible) tile(item),
        if (items.length > limit)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: onToggle,
              child: Text(
                expanded ? 'Ver menos' : 'Ver los ${items.length}',
              ),
            ),
          ),
      ],
    );
  }
}

class _ErrorBody extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorBody({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
                        child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 48, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 12),
            Text(
              'No se pudo cargar el panel',
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('Reintentar')),
          ],
        ),
      ),
    );
  }
}

class _LiveBadge extends StatelessWidget {
  final bool live;

  const _LiveBadge({required this.live});

  @override
  Widget build(BuildContext context) {
    final color = live ? const Color(0xFF2E7D32) : const Color(0xFF8D6E63);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        live ? 'En vivo' : 'En pausa',
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _KpiWrap extends StatelessWidget {
  final AdminOverview overview;

  const _KpiWrap({required this.overview});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _Kpi(
          label: 'Diagnósticos',
          value: '${overview.diagnoses}',
          color: ElexisBrand.sectionAdmin,
        ),
        _Kpi(
          label: 'Estudiantes',
          value: '${overview.studentCount}',
          color: ElexisBrand.sectionCourses,
        ),
        _Kpi(
          label: 'Profesores',
          value: '${overview.teacherCount}',
          color: ElexisBrand.sectionProfile,
        ),
        _Kpi(
          label: '7 días',
          value: '${overview.last7Days}',
          color: ElexisBrand.sectionAnalysis,
        ),
      ],
    );
  }
}

class _Kpi extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _Kpi({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 156,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
          Text(
            value,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
          ),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget child;

  const _SectionCard({
    required this.title,
    this.subtitle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
                              Text(
              title,
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                              ),
            if (subtitle != null) ...[
              const SizedBox(height: 2),
                              Text(
                subtitle!,
                style: tt.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoLine({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: ElexisBrand.green),
          const SizedBox(width: 8),
          Expanded(child: Text(label)),
                              Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _DiagnosisBar extends StatelessWidget {
  final String label;
  final int value;
  final int total;
  final bool selected;
  final VoidCallback onTap;

  const _DiagnosisBar({
    required this.label,
    required this.value,
    required this.total,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = DiagnosisColors.colorFor(label);
    final fraction = total == 0 ? 0.0 : value / total;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: selected ? color : null,
                      ),
                    ),
                  ),
                  Text('$value · ${(fraction * 100).round()}%'),
                ],
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: fraction,
                  minHeight: selected ? 12 : 8,
                  backgroundColor: color.withValues(alpha: 0.15),
                  color: color,
                ),
                              ),
                            ],
                          ),
                        ),
                      ),
    );
  }
}

class _PersonTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String trailing;
  final String footer;
  final Color accent;
  final bool selected;
  final VoidCallback? onTap;

  const _PersonTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.footer,
    required this.accent,
    this.selected = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: selected ? accent.withValues(alpha: 0.08) : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: accent.withValues(alpha: selected ? 0.9 : 0.28),
          width: selected ? 1.6 : 1,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: accent.withValues(alpha: 0.16),
            child: Icon(icon, size: 18, color: accent),
          ),
          const SizedBox(width: 10),
          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 4),
                Text(footer, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            trailing,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: accent,
              fontSize: 16,
                                  ),
                                ),
                              ],
                            ),
                  ),
                ),
    );
  }
}

double _shownConfidence(double raw) {
  if (raw.isNaN) return 0;
  if (raw > 1) return (raw / 100).clamp(0, 1).toDouble();
  return raw.clamp(0, 1).toDouble();
}
