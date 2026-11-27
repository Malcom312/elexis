import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/controlled_exception.dart';
import '../services/google_local_account.dart';
import '../services/local_session.dart';
import '../widgets/elexis_app_bar.dart';

/// Cuenta creada con correo+contraseña y aún sin verificar el email.
bool firebaseUserRequiresEmailVerification(User u) {
  if (u.email == null || u.email!.trim().isEmpty) return false;
  final hasPassword = u.providerData.any((p) => p.providerId == 'password');
  if (!hasPassword) return false;
  return !u.emailVerified;
}

/// Pantalla mostrada cuando la cuenta es por correo/contraseña y el email aún no está verificado.
class EmailVerificationPage extends StatefulWidget {
  final void Function(bool) onThemeChange;

  const EmailVerificationPage({
    super.key,
    required this.onThemeChange,
  });

  @override
  State<EmailVerificationPage> createState() => _EmailVerificationPageState();
}

class _EmailVerificationPageState extends State<EmailVerificationPage> {
  bool _busy = false;
  bool _resendBusy = false;
  DateTime? _lastResend;

  User? get _user => FirebaseAuth.instance.currentUser;

  Future<void> _reloadUser() async {
    final u = _user;
    if (u == null) return;
    setState(() => _busy = true);
    try {
      await u.reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resendEmail() async {
    final u = _user;
    if (u == null) return;
    final now = DateTime.now();
    if (_lastResend != null && now.difference(_lastResend!) < const Duration(seconds: 60)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Espera un minuto antes de reenviar el correo.'),
        ),
      );
      return;
    }
    setState(() => _resendBusy = true);
    try {
      await u.sendEmailVerification();
      _lastResend = now;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Correo de verificación enviado. Revisa la bandeja y spam.'),
        ),
      );
    } on FirebaseAuthException catch (e, st) {
      noteControlled(e, st, 'verificar correo');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(controlledErrorMessage(e))),
      );
    } finally {
      if (mounted) setState(() => _resendBusy = false);
    }
  }

  Future<void> _signOut() async {
    setState(() => _busy = true);
    try {
      await LocalSession.clear();
      await FirebaseAuth.instance.signOut();
      await GoogleLocalAccount.signOutGoogle();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final u = _user;
    final email = u?.email ?? 'tu correo';

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: ElexisAppBar(
        title: 'Verifica tu correo',
        actions: [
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
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
        children: [
          Icon(Icons.mark_email_unread_rounded, size: 56, color: scheme.primary),
          const SizedBox(height: 20),
          Text(
            'Autorización por correo',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(height: 12),
          Text(
            'Para proteger tu cuenta debes confirmar que este correo es tuyo. '
            'Hemos enviado un enlace a:',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 8),
          SelectableText(
            email,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _busy ? null : _reloadUser,
            icon: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
            label: const Text('Ya verifiqué, comprobar de nuevo'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: (_busy || _resendBusy) ? null : _resendEmail,
            icon: _resendBusy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.send_rounded),
            label: const Text('Reenviar correo de verificación'),
          ),
          const SizedBox(height: 28),
          TextButton.icon(
            onPressed: _busy ? null : _signOut,
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Cerrar sesión y usar otra cuenta'),
          ),
        ],
      ),
    );
  }
}
