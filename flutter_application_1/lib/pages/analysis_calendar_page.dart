import 'package:flutter/material.dart';

import '../db/db_provider.dart';
import '../models/models.dart';
import '../services/controlled_exception.dart';
import '../services/elexis_cloud_repository.dart';
import '../widgets/elexis_app_bar.dart';
import '../widgets/empty_state.dart';

class AnalysisCalendarPage extends StatefulWidget {
  final int userId;
  const AnalysisCalendarPage({super.key, required this.userId});

  @override
  State<AnalysisCalendarPage> createState() => _AnalysisCalendarPageState();
}

class _AnalysisCalendarPageState extends State<AnalysisCalendarPage> {
  bool _loading = true;
  DateTime _selected = DateTime.now();
  final Map<String, int> _countsByDay = {};

  String _key(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  DateTime _toDay(String raw) {
    try {
      final dt = DateTime.parse(raw);
      return DateTime(dt.year, dt.month, dt.day);
    } on FormatException {
      if (raw.length >= 10) {
        final p = raw.substring(0, 10).split('-');
        if (p.length == 3) {
          final y = int.tryParse(p[0]);
          final m = int.tryParse(p[1]);
          final d = int.tryParse(p[2]);
          if (y != null && m != null && d != null) {
            return DateTime(y, m, d);
          }
        }
      }
      final n = DateTime.now();
      return DateTime(n.year, n.month, n.day);
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    List<AnalysisModel> all = [];
    try {
      all = await ElexisCloudRepository.instance
          .fetchAnalysisEventsForUser(widget.userId);
    } catch (e, st) {
      noteControlled(e, st, 'calendario');
    }
    if (all.isEmpty) {
      all = await DBProvider.db.getAllAnalysisForUser(widget.userId);
    }
    _countsByDay.clear();
    for (final AnalysisModel a in all) {
      final day = _toDay(a.date);
      final k = _key(day);
      _countsByDay[k] = (_countsByDay[k] ?? 0) + 1;
    }
    if (!mounted) return;
    setState(() => _loading = false);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (_loading) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        appBar: const ElexisAppBar(title: 'Calendario de análisis'),
        body: Center(child: CircularProgressIndicator(color: cs.primary)),
      );
    }

    if (_countsByDay.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        appBar: const ElexisAppBar(title: 'Calendario de análisis'),
        body: const EmptyState(
          showBrandIllustration: true,
          title: 'Tu calendario está vacío',
          subtitle:
              'Cada análisis que hagas aparecerá aquí, día a día.',
        ),
      );
    }

    final selectedKey = _key(_selected);
    final selectedCount = _countsByDay[selectedKey] ?? 0;
    final sorted = _countsByDay.entries.toList()
      ..sort((a, b) => b.key.compareTo(a.key));

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: const ElexisAppBar(title: 'Calendario de análisis'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: CalendarDatePicker(
                initialDate: _selected,
                firstDate: DateTime(2020),
                lastDate: DateTime(2100),
                onDateChanged: (d) => setState(() => _selected = d),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              leading: const Icon(Icons.analytics_outlined),
              title: Text('Análisis el ${_selected.day}/${_selected.month}/${_selected.year}'),
              subtitle: Text(
                selectedCount == 1
                    ? 'Se realizó 1 análisis'
                    : 'Se realizaron $selectedCount análisis',
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Días con actividad',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          ...sorted.take(45).map(
            (e) => Card(
              child: ListTile(
                leading: const Icon(Icons.event_note_rounded),
                title: Text(e.key),
                trailing: CircleAvatar(
                  radius: 16,
                  backgroundColor: cs.primaryContainer,
                  child: Text(
                    '${e.value}',
                    style: TextStyle(
                      color: cs.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
