import 'dart:async';

import 'package:animations/animations.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/controlled_exception.dart';
import '../services/google_local_account.dart';
import '../services/local_session.dart';
import '../services/migration_service.dart';
import '../theme/elexis_brand.dart';
import '../widgets/elexis_brand_illustration.dart';

class AuthPage extends StatefulWidget {
  final void Function(bool) onThemeChange;
  const AuthPage({super.key, required this.onThemeChange});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  static const _animDuration = Duration(milliseconds: 320);
  static const _animCurve = Curves.easeOutCubic;

  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();

  bool _register = false;
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<int> _bindLocalUser(User u) async {
    final localId = await LocalSession.ensureLocalUser(u);
    await LocalSession.persist(uid: u.uid, localId: localId);
    return localId;
  }

  Future<void> _loginEmail() async {
    setState(() => _busy = true);
    try {
      final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _email.text.trim(),
        password: _password.text,
      );
      final u = cred.user;
      if (u == null) throw const ElexisException('No se pudo iniciar sesión.');
      final localId = await _bindLocalUser(u);
      unawaited(
        MigrationService.migrateLocalToServerIfNeeded(localUserId: localId),
      );
      // AuthGate escucha authStateChanges y navega solo; no hacemos pop aquí.
    } on FirebaseAuthException catch (e, st) {
      noteControlled(e, st, 'iniciar sesión');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(controlledErrorMessage(e))),
      );
    } catch (e, st) {
      noteControlled(e, st, 'iniciar sesión');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(controlledErrorMessage(e))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _registerEmail() async {
    setState(() => _busy = true);
    try {
      final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: _email.text.trim(),
        password: _password.text,
      );
      final u = cred.user;
      if (u == null) throw const ElexisException('No se pudo crear la cuenta.');
      final name = _name.text.trim();
      if (name.isNotEmpty) {
        await u.updateDisplayName(name);
      }
      await u.sendEmailVerification();
      final localId = await _bindLocalUser(FirebaseAuth.instance.currentUser!);
      unawaited(
        MigrationService.migrateLocalToServerIfNeeded(localUserId: localId),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Te enviamos un correo para verificar tu cuenta. '
            'Ábrelo y pulsa el enlace antes de usar la app.',
          ),
          duration: Duration(seconds: 6),
        ),
      );
      // AuthGate muestra la pantalla de verificación hasta que el correo esté confirmado.
    } on FirebaseAuthException catch (e, st) {
      noteControlled(e, st, 'crear cuenta');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(controlledErrorMessage(e))),
      );
    } catch (e, st) {
      noteControlled(e, st, 'crear cuenta');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(controlledErrorMessage(e))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showForgotPasswordDialog() async {
    String typedEmail = _email.text.trim();
    final email = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Recuperar contraseña'),
          content: TextFormField(
            initialValue: typedEmail,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            onChanged: (v) => typedEmail = v,
            decoration: const InputDecoration(
              labelText: 'Correo',
              hintText: 'El mismo con el que te registraste',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                final value = typedEmail.trim();
                if (value.isEmpty || !value.contains('@')) return;
                Navigator.pop(dialogContext, value);
              },
              child: const Text('Enviar enlace'),
            ),
          ],
        );
      },
    );
    if (email == null) return;
    if (email.isEmpty || !email.contains('@')) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Escribe un correo válido.')),
      );
      return;
    }
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text(
            'Si ese correo está registrado, recibirás un enlace para restablecer la contraseña.',
          ),
          duration: Duration(seconds: 5),
        ),
      );
    } on FirebaseAuthException catch (e, st) {
      noteControlled(e, st, 'recuperar contraseña');
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(controlledErrorMessage(e))),
      );
    }
  }

  Future<void> _google() async {
    setState(() => _busy = true);
    try {
      final localId = await GoogleLocalAccount.signInAndEnsureLocalUser();
      if (localId == null) return;
      final firebaseUser = FirebaseAuth.instance.currentUser;
      if (firebaseUser != null) {
        await LocalSession.persist(uid: firebaseUser.uid, localId: localId);
      }
      unawaited(
        MigrationService.migrateLocalToServerIfNeeded(localUserId: localId),
      );
      // AuthGate escucha authStateChanges y navega solo; no hacemos pop aquí.
    } catch (e, st) {
      noteControlled(e, st, 'Google');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(controlledErrorMessage(e))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _googleStyledButton() {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedOpacity(
      duration: _animDuration,
      curve: _animCurve,
      opacity: _busy ? 0.55 : 1,
      child: SizedBox(
        height: 52,
        child: OutlinedButton(
          onPressed: _busy ? null : _google,
          style: OutlinedButton.styleFrom(
            backgroundColor: isDark ? scheme.surface : Colors.white,
            side: BorderSide(color: scheme.outlineVariant),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: const Text(
                  'G',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: Color(0xFF4285F4),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'Continuar con Google',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFormFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_register) ...[
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Nombre'),
          ),
          const SizedBox(height: 10),
        ],
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Correo'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _password,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Contraseña'),
        ),
        if (!_register)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _busy ? null : _showForgotPasswordDialog,
              child: const Text('¿Olvidaste tu contraseña?'),
            ),
          )
        else
          const SizedBox(height: 6),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: FilledButton(
            onPressed: _busy
                ? null
                : (_register ? _registerEmail : _loginEmail),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              switchInCurve: _animCurve,
              switchOutCurve: Curves.easeInCubic,
              child: _busy
                  ? const SizedBox(
                      key: ValueKey('busy'),
                      height: 22,
                      width: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      _register ? 'Crear cuenta' : 'Entrar',
                      key: ValueKey(_register),
                    ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            const Expanded(child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('o', style: Theme.of(context).textTheme.bodySmall),
            ),
            const Expanded(child: Divider()),
          ],
        ),
        const SizedBox(height: 14),
        _googleStyledButton(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = _register ? 'Crear cuenta' : 'Bienvenido de nuevo';
    final subtitle = _register
        ? 'Crea tu cuenta y lleva tus alumnos contigo.'
        : 'Entra para ver tus cursos y seguir el progreso de tus alumnos.';

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Tema',
                  onPressed: _busy
                      ? null
                      : () => widget.onThemeChange(
                          Theme.of(context).brightness != Brightness.dark,
                        ),
                  icon: const Icon(Icons.brightness_6_rounded),
                ),
              ],
            ),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutCubic,
              builder: (context, t, child) {
                return Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(0, 14 * (1 - t)),
                    child: child,
                  ),
                );
              },
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      ElexisBrand.mintBackground.withValues(alpha: 0.95),
                      scheme.primaryContainer.withValues(alpha: 0.85),
                      ElexisBrand.peach.withValues(alpha: 0.25),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: ElexisBrand.greenLight.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 400),
                      curve: Curves.easeOutCubic,
                      builder: (context, s, child) {
                        return Transform.scale(
                          scale: 0.92 + 0.08 * s,
                          child: child,
                        );
                      },
                      child: const ElexisBrandIllustration(size: 72),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: _animDuration,
                        switchInCurve: _animCurve,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, anim) {
                          return FadeTransition(
                            opacity: anim,
                            child: SlideTransition(
                              position:
                                  Tween<Offset>(
                                    begin: const Offset(0, 0.08),
                                    end: Offset.zero,
                                  ).animate(
                                    CurvedAnimation(
                                      parent: anim,
                                      curve: _animCurve,
                                    ),
                                  ),
                              child: child,
                            ),
                          );
                        },
                        child: Column(
                          key: ValueKey<String>(title),
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              subtitle,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              elevation: 0,
              color: scheme.surface.withValues(alpha: 0.94),
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                side: BorderSide(color: scheme.outlineVariant),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: PageTransitionSwitcher(
                  duration: _animDuration,
                  reverse: !_register,
                  transitionBuilder:
                      (
                        Widget child,
                        Animation<double> primary,
                        Animation<double> secondary,
                      ) {
                        return FadeThroughTransition(
                          animation: primary,
                          secondaryAnimation: secondary,
                          fillColor: Colors.transparent,
                          child: child,
                        );
                      },
                  child: KeyedSubtree(
                    key: ValueKey<bool>(_register),
                    child: _buildFormFields(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() => _register = !_register),
              child: AnimatedSwitcher(
                duration: _animDuration,
                switchInCurve: _animCurve,
                child: Text(
                  _register
                      ? '¿Ya tienes cuenta? Inicia sesión'
                      : '¿No tienes cuenta? Crear una',
                  key: ValueKey(_register),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
