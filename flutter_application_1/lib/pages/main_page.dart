import 'package:flutter/material.dart';

import '../config/admin_config.dart';
import '../db/db_provider.dart';
import '../pages/admin_panel_page.dart';
import '../pages/analysis_calendar_page.dart';
import '../pages/courses_pages.dart';
import '../pages/profile_page.dart';
import '../pages/settings_page.dart';
import '../pages/stats_page.dart';
import '../theme/elexis_brand.dart';
import '../widgets/elexis_app_bar.dart';
import '../widgets/elexis_brand_illustration.dart';

class MainPageWrapper extends StatelessWidget {
  final int userId;
  final void Function(bool) onThemeChange;
  final void Function(String) onThemeModeChange;
  final void Function(int?) onUserChange;

  const MainPageWrapper({
    super.key,
    required this.userId,
    required this.onThemeChange,
    required this.onThemeModeChange,
    required this.onUserChange,
  });

  @override
  Widget build(BuildContext context) {
    return MainPage(
      userId: userId,
      onThemeChange: onThemeChange,
      onThemeModeChange: onThemeModeChange,
      onUserChange: onUserChange,
    );
  }
}

class MainPage extends StatefulWidget {
  final int userId;
  final void Function(bool) onThemeChange;
  final void Function(String) onThemeModeChange;
  final void Function(int?) onUserChange;

  const MainPage({
    super.key,
    required this.userId,
    required this.onThemeChange,
    required this.onThemeModeChange,
    required this.onUserChange,
  });

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> {
  bool _isAdmin = false;

  @override
  void initState() {
    super.initState();
    _bootstrapNav();
  }

  Future<void> _bootstrapNav() async {
    final user = await DBProvider.db.getUserById(widget.userId);
    final isAdmin = user != null && AdminConfig.isAdminUser(user);
    if (!mounted) return;
    setState(() => _isAdmin = isAdmin);
  }

  Future<void> _openPage(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    await _bootstrapNav();
  }

  Widget _menuButton({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color accent,
    required VoidCallback onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              cs.surface.withValues(alpha: 0.95),
              accent.withValues(alpha: 0.08),
            ],
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: accent.withValues(alpha: 0.28)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: accent.withValues(alpha: 0.18),
                child: Icon(icon, color: accent, size: 22),
              ),
              const Spacer(),
              Text(
                title,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: cs.onSurface,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      height: 1.25,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final buttons = <Widget>[
      _menuButton(
        icon: Icons.menu_book_rounded,
        title: 'Cursos',
        subtitle: 'Tus alumnos y sus grupos',
        accent: ElexisBrand.sectionCourses,
        onTap: () => _openPage(CoursesPage(userId: widget.userId)),
      ),
      _menuButton(
        icon: Icons.analytics_rounded,
        title: 'Análisis',
        subtitle: 'Cómo van los resultados',
        accent: ElexisBrand.sectionAnalysis,
        onTap: () => _openPage(StatsPage(userId: widget.userId)),
      ),
      _menuButton(
        icon: Icons.person_rounded,
        title: 'Perfil',
        subtitle: 'Tu cuenta y datos',
        accent: ElexisBrand.sectionProfile,
        onTap: () => _openPage(
          ProfilePage(
            userId: widget.userId,
            onThemeChange: widget.onThemeChange,
            onThemeModeChange: widget.onThemeModeChange,
            onUserChange: widget.onUserChange,
          ),
        ),
      ),
      _menuButton(
        icon: Icons.settings_rounded,
        title: 'Ajustes',
        subtitle: 'Estilo y preferencias',
        accent: ElexisBrand.sectionSettings,
        onTap: () => _openPage(
          SettingsPage(
            userId: widget.userId,
            onThemeChange: widget.onThemeChange,
            onThemeModeChange: widget.onThemeModeChange,
            onUserChange: widget.onUserChange,
          ),
        ),
      ),
      _menuButton(
        icon: Icons.calendar_month_rounded,
        title: 'Calendario',
        subtitle: 'Tu ritmo de análisis',
        accent: ElexisBrand.sectionCalendar,
        onTap: () => _openPage(AnalysisCalendarPage(userId: widget.userId)),
      ),
      if (_isAdmin)
        _menuButton(
          icon: Icons.admin_panel_settings_rounded,
          title: 'Admin',
          subtitle: 'Herramientas del equipo',
          accent: ElexisBrand.sectionAdmin,
          onTap: () => _openPage(AdminPanelPage(userId: widget.userId)),
        ),
    ];

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: const ElexisAppBar(title: 'Tu espacio E-Lexis'),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    cs.primaryContainer.withValues(alpha: 0.75),
                    ElexisBrand.peach.withValues(alpha: 0.22),
                  ],
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: ElexisBrand.greenLight.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  const ElexisBrandIllustration(size: 56),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hola, docente',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Todo lo que necesitas, a un toque.',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: GridView.builder(
                itemCount: buttons.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 1.12,
                ),
                itemBuilder: (_, i) => buttons[i],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
