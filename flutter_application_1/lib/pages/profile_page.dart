import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../config/admin_config.dart';
import '../db/db_provider.dart';
import '../models/models.dart';
import '../services/controlled_exception.dart';
import '../services/elexis_cloud_repository.dart';
import '../services/google_local_account.dart';
import '../services/local_session.dart';
import '../widgets/elexis_app_bar.dart';
import '../widgets/elexis_splash_screen.dart';
import 'dashboard_page.dart';
import 'main_page.dart';

class ProfilePage extends StatefulWidget {
  final int userId;
  final void Function(bool) onThemeChange;
  final void Function(String) onThemeModeChange;
  final void Function(int?) onUserChange;

  const ProfilePage({
    super.key,
    required this.userId,
    required this.onThemeChange,
    required this.onThemeModeChange,
    required this.onUserChange,
  });

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  UserModel? user;
  bool _loading = true;
  bool _busy = false;
  final _name = TextEditingController();
  final _email = TextEditingController();

  String get _authEmail {
    final fromAuth = FirebaseAuth.instance.currentUser?.email?.trim();
    if (fromAuth != null && fromAuth.isNotEmpty) return fromAuth;
    return user?.email ?? '';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    user = await DBProvider.db.getUserById(widget.userId);
    if (user != null) {
      _name.text = user!.name;
    }
    _email.text = _authEmail;
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pickImage(ImageSource src) async {
    final pkr = ImagePicker();
    final picked = await pkr.pickImage(source: src, imageQuality: 80);
    if (picked != null) {
      final dir = await getApplicationDocumentsDirectory();
      final fname = p.basename(picked.path);
      final copy = await File(picked.path).copy('${dir.path}/$fname');
      user!.imagePath = copy.path;
      await DBProvider.db.updateUser(user!);
      await _load();
    }
  }

  Future<void> _save() async {
    if (user == null) {
      final u = UserModel(name: _name.text.trim(), email: _email.text.trim());
      final id = await DBProvider.db.insertUser(u);
      widget.onUserChange(id);
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => MainPageWrapper(
            userId: id,
            onThemeChange: widget.onThemeChange,
            onThemeModeChange: widget.onThemeModeChange,
            onUserChange: widget.onUserChange,
          ),
        ),
      );
      return;
    }
    user!.name = _name.text.trim();
    user!.email = _authEmail;
    await DBProvider.db.updateUser(user!);
    final authUser = FirebaseAuth.instance.currentUser;
    final newName = user!.name;
    if (authUser != null && newName.isNotEmpty && authUser.displayName != newName) {
      try {
        await authUser.updateDisplayName(newName);
      } catch (e, st) {
        noteControlled(e, st, 'nombre en la nube');
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Perfil actualizado')),
    );
  }

  Future<void> _logout() async {
    if (_busy) return;
    setState(() => _busy = true);
    await LocalSession.clear();
    try {
      await FirebaseAuth.instance.signOut();
      await GoogleLocalAccount.signOutGoogle();
    } catch (e, st) {
      noteControlled(e, st, 'cerrar sesión');
    }
    widget.onUserChange(null);
    if (mounted) setState(() => _busy = false);
  }

  Future<String?> _askPassword() async {
    final controller = TextEditingController();
    final password = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Confirma tu contraseña'),
          content: TextField(
            controller: controller,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Contraseña',
              hintText: 'Necesaria para borrar la cuenta',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text),
              child: const Text('Continuar'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (password == null || password.trim().isEmpty) return null;
    return password;
  }

  Future<bool> _reauthenticate() async {
    final authUser = FirebaseAuth.instance.currentUser;
    if (authUser == null) return false;
    final providers = authUser.providerData.map((p) => p.providerId).toSet();
    try {
      if (providers.contains('google.com')) {
        final ok = await GoogleLocalAccount.reauthenticateCurrentUser();
        if (ok) return true;
      }
      if (providers.contains('password')) {
        final email = authUser.email;
        if (email == null || email.isEmpty) return false;
        final password = await _askPassword();
        if (password == null) return false;
        final cred = EmailAuthProvider.credential(
          email: email,
          password: password,
        );
        await authUser.reauthenticateWithCredential(cred);
        return true;
      }
    } on FirebaseAuthException catch (e, st) {
      noteControlled(e, st, 'confirmar identidad');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(controlledErrorMessage(e))),
        );
      }
      return false;
    } catch (e, st) {
      noteControlled(e, st, 'confirmar identidad');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No se pudo confirmar la identidad. ${controlledErrorMessage(e)}',
            ),
          ),
        );
      }
      return false;
    }
    return false;
  }

  Future<void> _deleteFirebaseAuthUser() async {
    final authUser = FirebaseAuth.instance.currentUser;
    if (authUser == null) return;
    try {
      await authUser.delete();
    } on FirebaseAuthException catch (e) {
      if (e.code != 'requires-recent-login') rethrow;
      final ok = await _reauthenticate();
      if (!ok) {
        throw const ElexisException(
          'Hay que confirmar tu identidad otra vez para borrar la cuenta.',
        );
      }
      await FirebaseAuth.instance.currentUser?.delete();
    }
  }

  Future<void> _deleteAccount() async {
    if (user == null || _busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) {
        return AlertDialog(
          title: const Text('Eliminar cuenta'),
          content: const Text(
            'Se borrará esta cuenta de profesor y sus datos en la nube '
            '(cursos, alumnos y diagnósticos). Esta acción no se puede deshacer.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              child: const Text('Eliminar'),
            ),
          ],
        );
      },
    );
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    try {
      try {
        await ElexisCloudRepository.instance.deleteCurrentTeacherAccount();
      } catch (e, st) {
        noteControlled(e, st, 'borrar datos en la nube');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No se pudieron borrar los datos en la nube. ${controlledErrorMessage(e)}',
            ),
          ),
        );
        return;
      }
      await DBProvider.db.deleteUserAndRelatedData(widget.userId);
      await _deleteFirebaseAuthUser();
      await LocalSession.clear();
      try {
        await GoogleLocalAccount.signOutGoogle();
      } catch (e, st) {
        noteControlled(e, st, 'cerrar sesión');
      }
      widget.onUserChange(null);
    } catch (e, st) {
      noteControlled(e, st, 'eliminar cuenta');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No se pudo eliminar la cuenta. ${controlledErrorMessage(e)}',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Map<String, dynamic>> _buildExportPayload() async {
    final authUser = FirebaseAuth.instance.currentUser;
    final exportAt = DateTime.now().toIso8601String();

    List<CourseModel> courses = [];
    final Map<String, List<StudentModel>> studentsByCourseFs = {};
    var usingCloud = true;

    try {
      courses = await ElexisCloudRepository.instance.fetchCourses(
        widget.userId,
      );
      for (final c in courses) {
        final fsId = c.firestoreId;
        if (fsId == null) continue;
        studentsByCourseFs[fsId] = await ElexisCloudRepository.instance
            .fetchStudents(courseFsId: fsId, localUserId: widget.userId);
      }
    } catch (e, st) {
      noteControlled(e, st, 'exportar cursos');
      usingCloud = false;
      courses = await DBProvider.db.getCoursesForUser(widget.userId);
      for (final c in courses) {
        if (c.id == null) continue;
        studentsByCourseFs['local_${c.id}'] =
            await DBProvider.db.getStudentsByCourse(c.id!);
      }
    }

    final coursesJson = courses.map((c) {
      final key = c.firestoreId ?? 'local_${c.id ?? 'unknown'}';
      final students = studentsByCourseFs[key] ?? <StudentModel>[];
      return <String, dynamic>{
        'id': c.id,
        'firestoreId': c.firestoreId,
        'name': c.name,
        'description': c.description,
        'studentsCount': students.length,
        'students': students
            .map(
              (s) => <String, dynamic>{
                'id': s.id,
                'firestoreId': s.firestoreId,
                'name': s.name,
                'apellidos': s.apellidos,
                'age': s.age,
                'grade': s.grade,
                'gender': s.gender,
                'genderLabel': s.genderLabel,
              },
            )
            .toList(),
      };
    }).toList();

    final totalStudents = coursesJson.fold<int>(
      0,
      (acc, c) => acc + ((c['studentsCount'] as int?) ?? 0),
    );

    return <String, dynamic>{
      'app': 'E-Lexis',
      'generatedAt': exportAt,
      'source': usingCloud ? 'firebase_firestore' : 'sqlite_local_fallback',
      'user': <String, dynamic>{
        'firebaseUid': authUser?.uid,
        'firebaseEmail': authUser?.email,
        'localUserId': widget.userId,
        'profileName': user?.name,
      },
      'summary': <String, dynamic>{
        'courses': courses.length,
        'students': totalStudents,
      },
      'courses': coursesJson,
    };
  }

  Future<void> _exportAsJson() async {
    final payload = await _buildExportPayload();
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/elexis-datos.json');
    try {
      await file.writeAsString(
        const JsonEncoder.withIndent('  ').convert(payload),
      );
      await Share.shareXFiles(
        [
          XFile(
            file.path,
            mimeType: 'application/json',
            name: 'elexis-datos.json',
          ),
        ],
        subject: 'Datos de E-Lexis',
      );
      if (await file.exists()) {
        await file.delete();
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'JSON listo. Guárdalo desde la ventana que se abrió.',
          ),
        ),
      );
    } finally {
      if (await file.exists()) {
        await file.delete();
      }
    }
  }

  Future<void> _exportAsPdf() async {
    final payload = await _buildExportPayload();
    final summary = payload['summary'] as Map<String, dynamic>;
    final userData = payload['user'] as Map<String, dynamic>;
    final courses = (payload['courses'] as List<dynamic>)
        .cast<Map<String, dynamic>>();

    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        build: (_) => [
          pw.Text(
            'E-Lexis - Exportación de datos',
            style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          pw.Text('Generado: ${payload['generatedAt']}'),
          pw.Text('Origen: ${payload['source']}'),
          pw.Text(
            'Usuario: ${userData['profileName'] ?? '-'} (${userData['firebaseEmail'] ?? '-'})',
          ),
          pw.SizedBox(height: 12),
          pw.Text(
            'Resumen: ${summary['courses']} cursos · ${summary['students']} alumnos',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 12),
          ...courses.map((c) {
            final students = (c['students'] as List<dynamic>)
                .cast<Map<String, dynamic>>();
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'Curso: ${c['name']}',
                  style: pw.TextStyle(
                    fontSize: 14,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                if ((c['description'] as String).isNotEmpty)
                  pw.Text('Descripción: ${c['description']}'),
                pw.Text('Alumnos: ${students.length}'),
                pw.SizedBox(height: 4),
                ...students.map(
                  (s) => pw.Bullet(
                    text:
                        '${s['name']} ${s['apellidos']} · Edad: ${s['age'] ?? '-'} · Grado: ${s['grade']}',
                  ),
                ),
                pw.SizedBox(height: 10),
              ],
            );
          }),
        ],
      ),
    );

    await Printing.layoutPdf(onLayout: (_) async => doc.save());
  }

  Future<void> _showExportOptions() async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.data_object),
              title: const Text('Exportar JSON'),
              subtitle: const Text('Archivo estructurado con cursos y alumnos'),
              onTap: () => Navigator.pop(context, 0),
            ),
            ListTile(
              leading: const Icon(Icons.picture_as_pdf),
              title: const Text('Exportar PDF'),
              subtitle: const Text('Reporte imprimible/resumido'),
              onTap: () => Navigator.pop(context, 1),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      if (choice == 0) {
        await _exportAsJson();
      } else {
        await _exportAsPdf();
      }
    } catch (e, st) {
      noteControlled(e, st, 'exportar');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No se pudo exportar. ${controlledErrorMessage(e)}',
            ),
          ),
        );
      }
    } finally {
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: ElexisAppBar(
        title: 'Perfil',
        actions: [
          IconButton(
            icon: const Icon(Icons.logout_rounded),
            tooltip: 'Cerrar sesión',
            onPressed: _busy ? null : _logout,
          ),
        ],
      ),
      body: _loading
          ? const ElexisSplashScreen(message: 'Cargando...')
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                  GestureDetector(
                    onTap: () async {
                      final choice = await showModalBottomSheet<int>(
                        context: context,
                        builder: (_) {
                          return SafeArea(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ListTile(
                                  leading: const Icon(Icons.camera_alt),
                                  title: const Text('Tomar foto'),
                                  onTap: () => Navigator.pop(context, 0),
                                ),
                                ListTile(
                                  leading: const Icon(Icons.photo_library),
                                  title: const Text('Elegir de galería'),
                                  onTap: () => Navigator.pop(context, 1),
                                ),
                              ],
                            ),
                          );
                        },
                      );
                      if (choice == 0) await _pickImage(ImageSource.camera);
                      if (choice == 1) await _pickImage(ImageSource.gallery);
                    },
                    child: CircleAvatar(
                      radius: 52,
                      backgroundImage: user?.imagePath != null
                          ? FileImage(File(user!.imagePath!))
                          : null,
                      child: user?.imagePath == null
                          ? const Icon(Icons.person, size: 46)
                          : null,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (user != null && AdminConfig.isAdminUser(user!))
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Chip(
                        avatar: Icon(Icons.admin_panel_settings, size: 18),
                        label: Text('Administrador'),
                      ),
                    ),
                  TextField(
                    controller: _name,
                    enabled: !_busy,
                    decoration: const InputDecoration(labelText: 'Nombre'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _email,
                    readOnly: true,
                    enableInteractiveSelection: true,
                    decoration: const InputDecoration(
                      labelText: 'Correo',
                      helperText: 'El correo es el de tu cuenta y no se puede cambiar aquí.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton(
                          onPressed: _busy ? null : _save,
                          child: const Text('Guardar cambios'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: _busy ? null : _deleteAccount,
                        icon: const Icon(Icons.delete_forever),
                        label: Text(_busy ? 'Espera...' : 'Eliminar cuenta'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(),
                  ListTile(
                    leading: const Icon(Icons.dashboard_customize),
                    title: const Text('Guía de uso (paso a paso)'),
                    subtitle: const Text(
                      'Tutorial: cursos, alumnos, análisis y más',
                    ),
                    onTap: () {
                      Navigator.push(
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
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.file_download_outlined),
                    title: const Text('Exportar mis datos'),
                    subtitle: const Text(
                      'Descarga JSON o PDF con cursos, alumnos y resumen',
                    ),
                    onTap: _showExportOptions,
                  ),
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    onPressed: _busy ? null : _logout,
                    icon: const Icon(Icons.exit_to_app),
                    label: const Text('Cerrar sesión (usar otra cuenta)'),
                  ),
                ],
              ),
    );
  }
}
