import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../pages/auth_page.dart';
import '../pages/dashboard_page.dart';
import '../pages/email_verification_page.dart';
import '../pages/main_page.dart';
import '../pages/restricted_access_page.dart';
import '../services/local_session.dart';
import '../services/teacher_access.dart';
import '../widgets/elexis_splash_screen.dart';

class SessionData {
  final int localId;
  final bool showGuide;

  const SessionData({required this.localId, required this.showGuide});
}

class AuthGate extends StatefulWidget {
  final void Function(bool) onThemeChange;
  final void Function(String) onThemeModeChange;

  const AuthGate({
    super.key,
    required this.onThemeChange,
    required this.onThemeModeChange,
  });

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> with WidgetsBindingObserver {
  late User? _user;
  StreamSubscription<User?>? _authSub;
  String? _sessionUid;
  Future<SessionData>? _sessionFuture;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _user = FirebaseAuth.instance.currentUser;
    _authSub = FirebaseAuth.instance.userChanges().listen((User? u) {
      if (!mounted) return;
      // Al volver de la cámara Firebase refresca el token y emite el mismo
      // usuario. Reconstruir la sesión aquí tira al menú y recarga todo.
      if (u?.uid == _user?.uid && u?.emailVerified == _user?.emailVerified) {
        return;
      }
      _sessionUid = null;
      _sessionFuture = null;
      setState(() => _user = u);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final u = _user;
    if (u == null) return;
    unawaited(_showGuideIfRequested(u));
  }

  /// Si en Ajustes se pidió ver la guía otra vez, la sesión en memoria
  /// seguía con «ya vista» y no volvía a salir hasta reiniciar el proceso.
  Future<void> _showGuideIfRequested(User u) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_guideSeenKey(u)) ?? false) return;
    final future = _sessionFuture;
    if (future == null) return;
    final session = await future;
    if (!mounted || session.showGuide) return;
    setState(() {
      _sessionUid = u.uid;
      _sessionFuture = Future.value(
        SessionData(localId: session.localId, showGuide: true),
      );
    });
  }

  String _guideSeenKey(User u) => 'guide_seen_${u.uid}';

  Future<SessionData> _sessionFor(User u) {
    if (_sessionUid != u.uid || _sessionFuture == null) {
      _sessionUid = u.uid;
      _sessionFuture = _prepareSession(u);
    }
    return _sessionFuture!;
  }

  void _retrySession(User u) {
    setState(() {
      _sessionUid = u.uid;
      _sessionFuture = _prepareSession(u);
    });
  }

  Future<void> _markGuideSeen(User u) async {
    final session = await _sessionFor(u);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_guideSeenKey(u), true);
    if (!mounted) return;
    setState(() {
      _sessionUid = u.uid;
      _sessionFuture = Future.value(
        SessionData(localId: session.localId, showGuide: false),
      );
    });
  }

  Future<SessionData> _prepareSession(User u) async {
    final prefs = await SharedPreferences.getInstance();
    final localId = await LocalSession.ensureLocalUser(u);
    final showGuide = !(prefs.getBool(_guideSeenKey(u)) ?? false);
    return SessionData(localId: localId, showGuide: showGuide);
  }

  @override
  Widget build(BuildContext context) {
    final u = _user;
    if (u == null) {
      _sessionUid = null;
      _sessionFuture = null;
      return AuthPage(onThemeChange: widget.onThemeChange);
    }
    if (firebaseUserRequiresEmailVerification(u)) {
      return EmailVerificationPage(onThemeChange: widget.onThemeChange);
    }

    return StreamBuilder<bool>(
      stream: TeacherAccess.watchRestricted(u),
      builder: (context, accessSnap) {
        if (!accessSnap.hasData) {
          return const ElexisSplashScreen(message: 'Cargando...');
        }
        if (accessSnap.data == true) {
          return const RestrictedAccessPage();
        }
        return _sessionScaffold(u);
      },
    );
  }

  Widget _sessionScaffold(User u) {
    return FutureBuilder<SessionData>(
      future: _sessionFor(u),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const ElexisSplashScreen(message: 'Cargando...');
        }
        if (snap.hasError) {
          return Scaffold(
            backgroundColor: ElexisSplashScreen.background,
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded, size: 38),
                    const SizedBox(height: 12),
                    Text(
                      'No se pudo preparar la sesión local.',
                      style: Theme.of(context).textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${snap.error}',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => _retrySession(u),
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        final session = snap.data!;
        if (session.showGuide) {
          return DashboardPage(
            userId: session.localId,
            onThemeChange: widget.onThemeChange,
            onUserChange: (_) {},
            startBuilder: (_) => MainPageWrapper(
              userId: session.localId,
              onThemeChange: widget.onThemeChange,
              onThemeModeChange: widget.onThemeModeChange,
              onUserChange: (_) {},
            ),
            replaceOnStart: true,
            showAppBar: false,
            onStarted: () => _markGuideSeen(u),
          );
        }
        return MainPageWrapper(
          userId: session.localId,
          onThemeChange: widget.onThemeChange,
          onThemeModeChange: widget.onThemeModeChange,
          onUserChange: (_) {},
        );
      },
    );
  }
}
