import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme.dart';
import '../widgets/app_creative_backdrop.dart';
import 'auth_gate.dart';

class ElexisApp extends StatefulWidget {
  final String initialThemeMode;

  const ElexisApp({super.key, required this.initialThemeMode});

  @override
  State<ElexisApp> createState() => _ElexisAppState();
}

class _ElexisAppState extends State<ElexisApp> {
  String _themeMode = 'light';

  @override
  void initState() {
    super.initState();
    _themeMode = widget.initialThemeMode;
  }

  void setTheme(bool dark) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('themeDark', dark);
    final mode = dark ? 'dark' : 'light';
    await prefs.setString('themeMode', mode);
    setState(() => _themeMode = mode);
  }

  void setThemeMode(String mode) async {
    final normalized = (mode == 'dark' || mode == 'pastel') ? mode : 'light';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('themeMode', normalized);
    await prefs.setBool('themeDark', normalized == 'dark');
    setState(() => _themeMode = normalized);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'E-Lexis',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode == 'dark' ? ThemeMode.dark : ThemeMode.light,
      theme: _themeMode == 'pastel' ? AppTheme.pastel() : AppTheme.light(),
      darkTheme: AppTheme.dark(),
      builder: (context, child) {
        final scheme = Theme.of(context).colorScheme;
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(child: AppCreativeBackdrop(scheme: scheme)),
            if (child != null) child,
          ],
        );
      },
      home: AuthGate(
        onThemeChange: setTheme,
        onThemeModeChange: setThemeMode,
      ),
    );
  }
}
