import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/db_provider.dart';
import '../services/controlled_exception.dart';
import '../firebase_options.dart';
import '../widgets/elexis_splash_screen.dart';
import 'elexis_app.dart';

class BootstrapResult {
  final String themeMode;
  final bool firebaseReady;
  final String? firebaseInitError;

  const BootstrapResult({
    required this.themeMode,
    required this.firebaseReady,
    this.firebaseInitError,
  });
}

Future<BootstrapResult> initializeApp() async {
  var firebaseReady = true;
  String? firebaseInitError;
  final prefsFuture = SharedPreferences.getInstance();

  Future<void> initFirebase() async {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    } catch (e, st) {
      noteControlled(e, st, 'iniciar Firebase');
      firebaseReady = false;
      firebaseInitError = controlledErrorMessage(e);
    }
  }

  await Future.wait<void>([DBProvider.db.initDB(), initFirebase()]);

  final prefs = await prefsFuture;
  final savedThemeDark = prefs.getBool('themeDark') ?? false;
  final themeMode =
      prefs.getString('themeMode') ?? (savedThemeDark ? 'dark' : 'pastel');

  return BootstrapResult(
    themeMode: themeMode,
    firebaseReady: firebaseReady,
    firebaseInitError: firebaseInitError,
  );
}

class BootstrapApp extends StatefulWidget {
  final Future<BootstrapResult> bootstrapFuture;

  const BootstrapApp({super.key, required this.bootstrapFuture});

  @override
  State<BootstrapApp> createState() => _BootstrapAppState();
}

class _BootstrapAppState extends State<BootstrapApp> {
  late Future<BootstrapResult> _bootstrapFuture;

  @override
  void initState() {
    super.initState();
    _bootstrapFuture = widget.bootstrapFuture;
  }

  void _retryBootstrap() {
    setState(() {
      _bootstrapFuture = initializeApp();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<BootstrapResult>(
      future: _bootstrapFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: ElexisSplashScreen(),
          );
        }
        final result = snapshot.data!;
        if (!result.firebaseReady) {
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              backgroundColor: ElexisSplashScreen.background,
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_off_rounded, size: 54),
                      const SizedBox(height: 14),
                      const Text(
                        'No se pudo iniciar Firebase.',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        Platform.isIOS
                            ? 'En iPhone revisa que exista el archivo GoogleService-Info.plist en ios/Runner y que el Bundle ID coincida en Firebase.'
                            : 'Revisa configuración de Firebase y vuelve a intentar.',
                        textAlign: TextAlign.center,
                      ),
                      if ((result.firebaseInitError ?? '').isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          result.firebaseInitError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _retryBootstrap,
                        child: const Text('Reintentar'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        return ElexisApp(initialThemeMode: result.themeMode);
      },
    );
  }
}
