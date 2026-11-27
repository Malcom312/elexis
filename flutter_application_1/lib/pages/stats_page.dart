import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../db/db_provider.dart';
import '../models/models.dart';
import '../services/controlled_exception.dart';
import '../services/elexis_cloud_repository.dart';
import '../services/stats_aggregator.dart';
import '../theme/elexis_brand.dart';
import '../widgets/elexis_app_bar.dart';
import '../widgets/empty_state.dart';

class StatsPage extends StatefulWidget {
  final int userId;
  const StatsPage({super.key, required this.userId});
  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  Map<String, int> counts = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadCounts();
  }

  Future<void> _loadCounts() async {
    setState(() => _loading = true);
    List<AnalysisModel> all = [];
    try {
      all = await ElexisCloudRepository.instance
          .fetchAnalysisEventsForUser(widget.userId);
    } catch (e, st) {
      noteControlled(e, st, 'estadísticas');
    }
    if (all.isEmpty) {
      all = await DBProvider.db.getAllAnalysisForUser(widget.userId);
    }
    final Map<String, int> c = StatsAggregator.countByError(all);
    setState(() {
      counts = c;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (_loading) {
      return Scaffold(
        appBar: const ElexisAppBar(title: 'Estadísticas'),
        body: Center(child: CircularProgressIndicator(color: cs.primary)),
      );
    }
    final items = counts.entries.toList();
    if (items.isEmpty) {
      return Scaffold(
        appBar: const ElexisAppBar(title: 'Estadísticas'),
        body: const EmptyState(
          showBrandIllustration: true,
          title: 'Aún no hay datos',
          subtitle:
              'Cuando analices escritos de tus alumnos, aquí verás el resumen.',
        ),
      );
    }
    final maxV =
        items.map((e) => e.value).fold<int>(0, (p, c) => max(p, c));
    return Scaffold(
      appBar: const ElexisAppBar(title: 'Estadísticas'),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Errores detectados por categoría',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
                  child: BarChart(
                    BarChartData(
                      alignment: BarChartAlignment.spaceAround,
                      maxY: maxV.toDouble() + 1,
                      barGroups: List.generate(
                        items.length,
                        (i) => BarChartGroupData(
                          x: i,
                          barRods: [
                            BarChartRodData(
                              toY: items[i].value.toDouble(),
                              width: 22,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(6),
                              ),
                              color: _barColorForCategory(items[i].key, cs),
                            ),
                          ],
                          showingTooltipIndicators: const [0],
                        ),
                      ),
                      titlesData: FlTitlesData(
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(showTitles: true),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: (v, meta) {
                              final idx = v.toInt();
                              if (idx < 0 || idx >= items.length) {
                                return const Text('');
                              }
                              return SideTitleWidget(
                                axisSide: meta.axisSide,
                                child: Text(
                                  items[idx].key,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _loadCounts,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Actualizar'),
            ),
          ],
        ),
      ),
    );
  }
}

Color _barColorForCategory(String label, ColorScheme cs) {
  switch (label) {
    case 'Omisión':
      return ElexisBrand.sectionCourses;
    case 'Contaminación':
      return ElexisBrand.sectionAnalysis;
    case 'Disgregación':
      return ElexisBrand.sectionCalendar;
    case 'Soldadura':
      return ElexisBrand.orangeLight;
    default:
      return cs.primary;
  }
}

