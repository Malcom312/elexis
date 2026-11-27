import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../widgets/elexis_app_bar.dart';
import 'dashboard_page.dart';

class SettingsPage extends StatefulWidget {
  final int userId;
  final void Function(bool) onThemeChange;
  final void Function(String) onThemeModeChange;
  final void Function(int?) onUserChange;

  const SettingsPage({
    super.key,
    required this.userId,
    required this.onThemeChange,
    required this.onThemeModeChange,
    required this.onUserChange,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _themeMode = 'light';

  @override
  void initState() {
    super.initState();
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final savedDark = prefs.getBool('themeDark') ?? false;
    setState(() {
      _themeMode =
          prefs.getString('themeMode') ?? (savedDark ? 'dark' : 'light');
    });
  }

  Future<void> _setThemeMode(String mode) async {
    setState(() => _themeMode = mode);
    widget.onThemeModeChange(mode);
  }

  Future<void> _openGuide() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DashboardPage(
          userId: widget.userId,
          onThemeChange: widget.onThemeChange,
          onUserChange: widget.onUserChange,
          startBuilder: (_) => const SizedBox.shrink(),
          replaceOnStart: false,
          closeOnFinish: true,
          showAppBar: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: const ElexisAppBar(title: 'Ajustes'),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.palette_outlined),
                    title: Text('Estilo visual'),
                    subtitle: Text('Pastel recomendado · Claro · Oscuro'),
                  ),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment<String>(
                        value: 'light',
                        icon: Icon(Icons.light_mode_outlined),
                        label: Text('Claro'),
                      ),
                      ButtonSegment<String>(
                        value: 'dark',
                        icon: Icon(Icons.dark_mode_outlined),
                        label: Text('Oscuro'),
                      ),
                      ButtonSegment<String>(
                        value: 'pastel',
                        icon: Icon(Icons.auto_awesome_outlined),
                        label: Text('Pastel'),
                      ),
                    ],
                    selected: <String>{_themeMode},
                    onSelectionChanged: (s) {
                      if (s.isNotEmpty) _setThemeMode(s.first);
                    },
                  ),
                ],
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.school_outlined),
              title: const Text('Repetir guía de uso'),
              subtitle: const Text(
                'Ábrela ahora y recorre los pasos otra vez',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: _openGuide,
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.cloud_done_rounded),
              title: const Text('Datos en la nube'),
              subtitle: const Text(
                'Cursos, alumnos e historial se sincronizan con Firebase. '
                'Necesitas conexión a internet para iniciar sesión.',
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('Acerca de E-Lexis'),
              subtitle: const Text(
                'Versión 1.0.0 · Apoyo al diagnóstico lecto-escrito '
                'en educación infantil.',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
