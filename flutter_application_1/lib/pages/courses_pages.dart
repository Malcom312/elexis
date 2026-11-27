import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../db/db_provider.dart';
import '../models/models.dart';
import '../services/controlled_exception.dart';
import '../services/elexis_cloud_repository.dart';
import '../services/primary_age.dart';
import '../services/student_roster_excel.dart';
import '../theme/diagnosis_colors.dart';
import '../theme/elexis_brand.dart';
import '../widgets/add_student_sheet.dart';
import '../widgets/analysis_image_preview.dart';
import '../widgets/elexis_app_bar.dart';
import '../widgets/empty_state.dart';
import 'diagnostico_escrito_page.dart';

// ---------- COURSES PAGE ----------
class CoursesPage extends StatefulWidget {
  final int userId;
  const CoursesPage({super.key, required this.userId});
  @override
  State<CoursesPage> createState() => _CoursesPageState();
}

class _CoursesPageState extends State<CoursesPage> {
  List<CourseModel> courses = [];
  final _name = TextEditingController();
  final _desc = TextEditingController();
  bool _loading = true;
  bool _creating = false;
  int _listEpoch = 0;
  final ElexisCloudRepository _cloud = ElexisCloudRepository.instance;

  Future<void> _loadLocalCoursesFast() async {
    final epoch = _listEpoch;
    final local = await DBProvider.db.getCoursesForUser(widget.userId);
    if (!mounted || epoch != _listEpoch) return;
    setState(() {
      courses = local;
      _loading = false;
    });
  }

  Future<void> loadCourses({
    bool showGlobalSpinner = true,
  }) async {
    final epoch = ++_listEpoch;
    if (showGlobalSpinner) setState(() => _loading = true);
    try {
      final next = await _cloud.fetchCourses(widget.userId);
      final synced = <CourseModel>[];
      for (final course in next) {
        synced.add(await DBProvider.db.upsertCourseFromRemote(course));
      }
      final local = await DBProvider.db.getCoursesForUser(widget.userId);
      final shouldUseLocal = synced.isEmpty && local.isNotEmpty;
      if (!mounted || epoch != _listEpoch) return;
      setState(() {
        courses = shouldUseLocal ? local : synced;
        _loading = false;
      });
      if (shouldUseLocal && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Firebase devolvió una lista vacía. Mostrando cursos guardados en este dispositivo.',
            ),
          ),
        );
      }
    } catch (e, st) {
      noteControlled(e, st, 'cursos');
      final local = await DBProvider.db.getCoursesForUser(widget.userId);
      if (!mounted || epoch != _listEpoch) return;
      setState(() {
        courses = local;
        _loading = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No se pudo cargar desde Firebase. ${controlledErrorMessage(e)}',
            ),
          ),
        );
      }
    }
  }

  Future<void> _persistNewCourse(String name, String desc) async {
    final pendingFs = 'pending_${DateTime.now().microsecondsSinceEpoch}';
    final optimistic = CourseModel(
      id: null,
      firestoreId: pendingFs,
      userId: widget.userId,
      name: name,
      description: desc,
    );
    setState(() {
      courses = [optimistic, ...courses];
      _creating = true;
    });
    try {
      await _cloud.createCourse(
        name: name,
        description: desc,
        localUserId: widget.userId,
      );
      if (!mounted) return;
      await loadCourses(showGlobalSpinner: false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Curso creado en Firebase')),
      );
    } catch (e, st) {
      noteControlled(e, st, 'crear curso');
      if (!mounted) return;
      setState(() {
        courses.removeWhere((c) => c.firestoreId == pendingFs);
      });
      try {
        await DBProvider.db.insertCourse(
          CourseModel(
            userId: widget.userId,
            name: name,
            description: desc,
          ),
        );
        await loadCourses(showGlobalSpinner: false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Curso guardado solo en el dispositivo (sin Firebase).')),
          );
        }
      } catch (e2, st2) {
        noteControlled(e2, st2, 'crear curso');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'No se pudo crear el curso. ${controlledErrorMessage(e2)}',
              ),
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_loadLocalCoursesFast());
    unawaited(loadCourses(showGlobalSpinner: false));
  }

  Future<void> _showAddDialog() async {
    _name.clear();
    _desc.clear();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Crear curso'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Nombre del curso'),
                ),
                TextField(
                  controller: _desc,
                  textCapitalization: TextCapitalization.sentences,
                  decoration:
                      const InputDecoration(labelText: 'Descripción (opcional)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: _creating
                  ? null
                  : () {
                final name = _name.text.trim();
                final desc = _desc.text.trim();
                if (name.isEmpty) return;
                Navigator.pop(dialogContext);
                unawaited(_persistNewCourse(name, desc));
              },
              child: _creating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Crear'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _confirmDelete(CourseModel c) async {
    final ok = await showDialog(
      context: context,
      builder: (_) {
        return AlertDialog(
          title: const Text('Eliminar curso'),
          content: Text(
            '¿Eliminar ${c.name}? Se eliminarán también sus estudiantes y análisis.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('No'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Sí'),
            ),
          ],
        );
      },
    );
    if (ok == true) {
      try {
        if (c.firestoreId != null && !c.firestoreId!.startsWith('pending_')) {
          await _cloud.deleteCourse(c.firestoreId!);
        }
      } catch (e, st) {
        noteControlled(e, st, 'eliminar curso');
      }
      if (c.id != null) {
        await DBProvider.db.deleteCourse(c.id!);
      }
      if (mounted) await loadCourses();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: ElexisAppBar(
        title: 'Cursos',
        actions: [
          IconButton(
            onPressed: _showAddDialog,
            icon: const Icon(Icons.add_rounded),
            tooltip: 'Nuevo curso',
          ),
        ],
      ),
      body: _loading
          ? Center(
              child: CircularProgressIndicator(
                color: Theme.of(context).colorScheme.primary,
              ),
            )
          : RefreshIndicator(
              onRefresh: () => loadCourses(showGlobalSpinner: false),
              child: courses.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [
                        SizedBox(height: 140),
                        EmptyState(
                          showBrandIllustration: true,
                          title: 'Empieza con tu primer curso',
                          subtitle: 'Toca + arriba y crea el espacio de tus alumnos.',
                        ),
                      ],
                    )
                  : ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                      itemCount: courses.length,
                      itemBuilder: (_, i) {
                        final c = courses[i];
                        final cs = Theme.of(context).colorScheme;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Material(
                            color: cs.surface,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                              side: BorderSide(
                                color: ElexisBrand.sectionCourses
                                    .withValues(alpha: 0.28),
                              ),
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(18),
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => CourseDetailPage(course: c),
                                ),
                              ).then((_) => loadCourses()),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(16, 16, 12, 14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        CircleAvatar(
                                          radius: 22,
                                          backgroundColor: ElexisBrand
                                              .sectionCourses
                                              .withValues(alpha: 0.18),
                                          child: const Icon(
                                            Icons.menu_book_rounded,
                                            color: ElexisBrand.sectionCourses,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            c.name,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w800,
                                                ),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Eliminar curso',
                                          icon: Icon(
                                            Icons.delete_outline_rounded,
                                            color: cs.error,
                                          ),
                                          onPressed: () => _confirmDelete(c),
                                        ),
                                      ],
                                    ),
                                    if (c.description.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      Text(
                                        c.description,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyMedium
                                            ?.copyWith(
                                              color: cs.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                    const SizedBox(height: 12),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: FilledButton.tonalIcon(
                                        onPressed: () => Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                CourseDetailPage(course: c),
                                          ),
                                        ).then((_) => loadCourses()),
                                        icon: const Icon(Icons.groups_rounded),
                                        label: const Text('Ver alumnos'),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
    );
  }
}

// ---------- COURSE DETAIL (Students) ----------
class CourseDetailPage extends StatefulWidget {
  final CourseModel course;
  const CourseDetailPage({super.key, required this.course});
  @override
  State<CourseDetailPage> createState() => _CourseDetailPageState();
}

class _CourseDetailPageState extends State<CourseDetailPage> {
  List<StudentModel> students = [];
  bool _loading = true;
  bool _creatingStudent = false;
  int _listEpoch = 0;
  final _search = TextEditingController();
  final ElexisCloudRepository _cloud = ElexisCloudRepository.instance;

  List<StudentModel> get _filteredStudents {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return students;
    return students.where((s) {
      final name = s.fullDisplayName.toLowerCase();
      final grade = s.grade.toLowerCase();
      return name.contains(q) || grade.contains(q);
    }).toList();
  }

  Future<int?> _ensureLocalCourseId() async {
    if (widget.course.id != null) return widget.course.id;
    final saved = await DBProvider.db.upsertCourseFromRemote(widget.course);
    return saved.id;
  }

  Future<void> _loadLocalStudentsFast() async {
    final epoch = _listEpoch;
    if (widget.course.id != null) {
      final local =
          await DBProvider.db.getStudentsByCourse(widget.course.id!);
      if (!mounted || epoch != _listEpoch) return;
      setState(() {
        students = local;
        _loading = false;
      });
    } else {
      if (!mounted || epoch != _listEpoch) return;
      setState(() => _loading = false);
    }
  }

  Future<void> loadStudents({bool showGlobalSpinner = true}) async {
    final epoch = ++_listEpoch;
    if (showGlobalSpinner) setState(() => _loading = true);
    try {
      if (widget.course.firestoreId != null &&
          !widget.course.firestoreId!.startsWith('pending_')) {
        final remote = await _cloud.fetchStudents(
          courseFsId: widget.course.firestoreId!,
          localUserId: widget.course.userId,
        );
        final courseId = await _ensureLocalCourseId();
        final synced = <StudentModel>[];
        if (courseId != null) {
          for (final student in remote) {
            synced.add(
              await DBProvider.db.upsertStudentFromRemote(
                StudentModel(
                  courseId: courseId,
                  courseFirestoreId: widget.course.firestoreId,
                  userId: student.userId,
                  name: student.name,
                  apellidos: student.apellidos,
                  age: student.age,
                  grade: student.grade,
                  gender: student.gender,
                  firestoreId: student.firestoreId,
                  sharedStudentKey: student.sharedStudentKey,
                ),
              ),
            );
          }
        }
        List<StudentModel> local = <StudentModel>[];
        if (courseId != null) {
          local = await DBProvider.db.getStudentsByCourse(courseId);
        }
        final shouldUseLocal = synced.isEmpty && local.isNotEmpty;
        if (!mounted || epoch != _listEpoch) return;
        setState(() {
          students = shouldUseLocal ? local : (synced.isEmpty ? remote : synced);
          _loading = false;
        });
        if (shouldUseLocal && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Firebase devolvió una lista vacía. Mostrando estudiantes guardados en este dispositivo.',
              ),
            ),
          );
        }
        return;
      }
      final courseId = widget.course.id ?? await _ensureLocalCourseId();
      if (courseId != null) {
        final local = await DBProvider.db.getStudentsByCourse(courseId);
        if (!mounted || epoch != _listEpoch) return;
        setState(() {
          students = local;
          _loading = false;
        });
        return;
      }
      if (!mounted || epoch != _listEpoch) return;
      setState(() {
        students = [];
        _loading = false;
      });
    } catch (e, st) {
      noteControlled(e, st, 'lista de estudiantes');
      final courseId = widget.course.id;
      if (courseId != null) {
        final local = await DBProvider.db.getStudentsByCourse(courseId);
        if (!mounted || epoch != _listEpoch) return;
        setState(() {
          students = local;
          _loading = false;
        });
      } else {
        if (!mounted || epoch != _listEpoch) return;
        setState(() {
          students = [];
          _loading = false;
        });
      }
    }
  }

  Future<void> _persistNewStudent({
    required String name,
    required String surname,
    required int? age,
    required String grade,
    required String gender,
  }) async {
    final pendingFs = 'pending_s_${DateTime.now().microsecondsSinceEpoch}';
    final optimistic = StudentModel(
      id: null,
      firestoreId: pendingFs,
      courseFirestoreId: widget.course.firestoreId,
      courseId: widget.course.id ?? 0,
      userId: widget.course.userId,
      name: name,
      apellidos: surname,
      age: age,
      grade: grade,
      gender: gender,
    );
    setState(() {
      students = [optimistic, ...students];
      _creatingStudent = true;
    });

    try {
      if (widget.course.firestoreId != null &&
          !widget.course.firestoreId!.startsWith('pending_')) {
        await _cloud.createStudent(
          courseFsId: widget.course.firestoreId!,
          localUserId: widget.course.userId,
          name: name,
          apellidos: surname,
          age: age,
          grade: grade,
          gender: gender,
        );
      } else if (widget.course.id != null) {
        await DBProvider.db.insertStudent(
          StudentModel(
            courseId: widget.course.id!,
            userId: widget.course.userId,
            name: name,
            apellidos: surname,
            age: age,
            grade: grade,
            gender: gender,
          ),
        );
      } else {
        throw const ElexisException('Curso sin identificador');
      }
      if (!mounted) return;
      await loadStudents(showGlobalSpinner: false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Alumno agregado')),
      );
    } catch (e, st) {
      noteControlled(e, st, 'agregar alumno');
      if (!mounted) return;
      setState(() {
        students.removeWhere((s) => s.firestoreId == pendingFs);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No se pudo agregar el alumno. ${controlledErrorMessage(e)}',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _creatingStudent = false);
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_loadLocalStudentsFast());
    unawaited(loadStudents(showGlobalSpinner: false));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _openDetectorFor(StudentModel s) async {
    final key = s.sharedStudentKey ??
        ElexisCloudRepository.buildSharedStudentKey(
          name: s.name,
          apellidos: s.apellidos,
          grade: s.grade,
        );
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => DiagnosticoEscritoPage(
          studentSharedKey: key,
          studentDisplayName: s.fullDisplayName,
          studentId: s.id,
          localUserId: s.userId,
          courseFirestoreId: widget.course.firestoreId,
          studentFirestoreId: s.firestoreId,
        ),
      ),
    );
  }

  Future<void> _showAddStudent() async {
    final draft = await showAddStudentSheet(context);
    if (draft == null || !mounted) return;
    await _persistNewStudent(
      name: draft.name,
      surname: draft.apellidos,
      age: draft.age,
      grade: draft.grade,
      gender: draft.gender,
    );
  }

  Future<void> _importFromExcel() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Cargar lista'),
          content: Text(
            'Elige un Excel .xlsx. La primera fila debe decir: '
            'nombre, apellidos, edad, grado, genero. '
            'La edad, si va, debe ser de ${PrimaryAge.min} a ${PrimaryAge.max} años.\n\n'
            'Por seguridad, ese archivo se borra del teléfono al terminar.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Elegir archivo'),
            ),
          ],
        );
      },
    );
    if (accepted != true || !mounted) return;

    final picked = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    final pickedFile = picked.files.single;
    final pickedName = pickedFile.name.toLowerCase();
    if (!pickedName.endsWith('.xlsx')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Elige un archivo Excel .xlsx, no PDF ni foto.'),
        ),
      );
      return;
    }
    List<int>? bytes = pickedFile.bytes;
    if ((bytes == null || bytes.isEmpty) && pickedFile.path != null) {
      bytes = await File(pickedFile.path!).readAsBytes();
    }
    await _deleteImportedFile(pickedFile.path);
    if (!mounted) return;
    if (bytes == null || bytes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo leer el Excel.')),
      );
      return;
    }

    late RosterParseResult parsed;
    try {
      parsed = parseStudentRoster(bytes);
    } catch (e, st) {
      noteControlled(e, st, 'leer excel');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No pude leer ese Excel. Usa un .xlsx con columnas '
            'nombre, apellidos, edad, grado y genero. '
            '${controlledErrorMessage(e)}',
          ),
        ),
      );
      return;
    }

    final existing = students.map(_studentKey).toSet();
    final fresh = <RosterStudentRow>[];
    var duplicated = 0;
    for (final row in parsed.students) {
      final key = _personKey(row.name, row.apellidos);
      if (existing.contains(key)) {
        duplicated++;
        continue;
      }
      existing.add(key);
      fresh.add(row);
    }

    setState(() => _creatingStudent = true);
    if (mounted) {
      unawaited(
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) {
            return const AlertDialog(
              content: Row(
                children: [
                  CircularProgressIndicator(),
                  SizedBox(width: 16),
                  Expanded(child: Text('Cargando estudiantes…')),
                ],
              ),
            );
          },
        ),
      );
    }
    var saved = 0;
    var failed = 0;
    try {
      for (final row in fresh) {
        try {
          await _saveStudent(
            name: row.name,
            surname: row.apellidos,
            age: row.age,
            grade: row.grade,
            gender: row.gender,
          ).timeout(const Duration(seconds: 15));
          saved++;
        } catch (e, st) {
          noteControlled(e, st, 'carga masiva');
          failed++;
        }
      }
      if (!mounted) return;
      await loadStudents(showGlobalSpinner: false);
    } finally {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        setState(() => _creatingStudent = false);
      }
    }
    if (!mounted) return;
    final parts = <String>[
      if (saved == 1) 'Se cargó 1 estudiante' else 'Se cargaron $saved estudiantes',
      if (duplicated > 0) '$duplicated ya estaban en el curso',
      if (parsed.skipped > 0) '${parsed.skipped} filas sin nombre',
      if (parsed.invalidAge > 0)
        '${parsed.invalidAge} con edad fuera de primaria (${PrimaryAge.min} a ${PrimaryAge.max})',
      if (failed > 0) '$failed no se pudieron guardar',
      'El archivo se eliminó.',
    ];
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(parts.join('. '))),
    );
  }

  Future<void> _saveStudent({
    required String name,
    required String surname,
    required int? age,
    required String grade,
    required String gender,
  }) async {
    if (widget.course.firestoreId != null &&
        !widget.course.firestoreId!.startsWith('pending_')) {
      await _cloud.createStudent(
        courseFsId: widget.course.firestoreId!,
        localUserId: widget.course.userId,
        name: name,
        apellidos: surname,
        age: age,
        grade: grade,
        gender: gender,
      );
      return;
    }
    final courseId = widget.course.id ?? await _ensureLocalCourseId();
    if (courseId == null) {
      throw const ElexisException('Curso sin identificador');
    }
    await DBProvider.db.insertStudent(
      StudentModel(
        courseId: courseId,
        userId: widget.course.userId,
        name: name,
        apellidos: surname,
        age: age,
        grade: grade,
        gender: gender,
      ),
    );
  }

  String _studentKey(StudentModel student) {
    return _personKey(student.name, student.apellidos);
  }

  String _personKey(String name, String apellidos) {
    String clean(String value) => value.trim().toLowerCase();
    return '${clean(name)}|${clean(apellidos)}';
  }

  Future<void> _deleteImportedFile(String? path) async {
    if (path == null || path.isEmpty) return;
    final file = File(path);
    if (!await file.exists()) return;
    try {
      await file.delete();
    } catch (e, st) {
      noteControlled(e, st, 'borrar excel');
    }
  }

  Future<void> _confirmDeleteStudent(StudentModel s) async {
    final ok = await showDialog(
      context: context,
      builder: (_) {
        return AlertDialog(
          title: const Text('Eliminar estudiante'),
          content: Text('¿Eliminar ${s.fullDisplayName}?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('No'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Sí'),
            ),
          ],
        );
      },
    );
    if (ok == true) {
      try {
        if (s.firestoreId != null &&
            !s.firestoreId!.startsWith('pending_') &&
            widget.course.firestoreId != null) {
          await _cloud.deleteStudent(
            courseFsId: widget.course.firestoreId!,
            studentFsId: s.firestoreId!,
          );
        }
      } catch (e, st) {
        noteControlled(e, st, 'eliminar estudiante');
      }
      if (s.id != null) {
        await DBProvider.db.deleteStudent(s.id!);
      }
      if (mounted) await loadStudents();
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredStudents;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: ElexisAppBar(
        title: widget.course.name,
        actions: [
          IconButton(
            onPressed: _creatingStudent ? null : _importFromExcel,
            icon: const Icon(Icons.upload_file_rounded),
            tooltip: 'Cargar lista Excel',
          ),
          IconButton(
            onPressed: _creatingStudent ? null : _showAddStudent,
            icon: const Icon(Icons.person_add_rounded),
            tooltip: 'Agregar alumno',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _creatingStudent ? null : _showAddStudent,
        tooltip: 'Agregar alumno',
        icon: _creatingStudent
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.person_add_rounded),
        label: Text(_creatingStudent ? 'Guardando…' : 'Alumno'),
      ),
      body: _loading
          ? Center(
              child: CircularProgressIndicator(
                color: Theme.of(context).colorScheme.primary,
              ),
            )
          : RefreshIndicator(
              onRefresh: () => loadStudents(showGlobalSpinner: false),
              child: students.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [
                        SizedBox(height: 120),
                        EmptyState(
                          showBrandIllustration: true,
                          title: 'Aún no hay estudiantes',
                          subtitle:
                              'Pulsa + para uno, o el icono de archivo para cargar un Excel.',
                        ),
                      ],
                    )
                  : ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 96),
                      children: [
                        TextField(
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: 'Buscar por nombre o grado',
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: _search.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Limpiar',
                                    onPressed: () {
                                      _search.clear();
                                      setState(() {});
                                    },
                                    icon: const Icon(Icons.close_rounded),
                                  ),
                            filled: true,
                            fillColor: cs.surfaceContainerHighest
                                .withValues(alpha: 0.55),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (filtered.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 48),
                            child: EmptyState(
                              icon: Icons.search_off_rounded,
                              title: 'Ningún alumno coincide',
                              subtitle: 'Prueba con otro nombre o grado.',
                            ),
                          )
                        else
                          ...filtered.map((s) {
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Material(
                                color: cs.surface,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                  side: BorderSide(
                                    color: cs.outlineVariant
                                        .withValues(alpha: 0.6),
                                  ),
                                ),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(18),
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => StudentDetailPage(
                                        student: s,
                                        course: widget.course,
                                      ),
                                    ),
                                  ).then((_) => loadStudents()),
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      14,
                                      12,
                                      10,
                                      12,
                                    ),
                                    child: Column(
                                      children: [
                                        Row(
                                          children: [
                                            CircleAvatar(
                                              radius: 26,
                                              backgroundColor:
                                                  _studentAccent(s).withValues(
                                                alpha: 0.18,
                                              ),
                                              child: Text(
                                                s.fullDisplayName.isNotEmpty
                                                    ? s.fullDisplayName[0]
                                                        .toUpperCase()
                                                    : '?',
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  color: _studentAccent(s),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    s.fullDisplayName,
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .titleSmall
                                                        ?.copyWith(
                                                          fontWeight:
                                                              FontWeight.w800,
                                                        ),
                                                  ),
                                                  if (s.genderLabel.isNotEmpty) ...[
                                                    const SizedBox(height: 4),
                                                    Align(
                                                      alignment:
                                                          Alignment.centerLeft,
                                                      child: _GenderChip(
                                                        label: s.genderLabel,
                                                        color: _studentAccent(s),
                                                      ),
                                                    ),
                                                  ],
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    [
                                                      if (s.grade
                                                          .trim()
                                                          .isNotEmpty)
                                                        'Grado: ${s.grade}',
                                                      if (s.age != null)
                                                        'Edad: ${s.age}',
                                                    ].join('  ·  '),
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .bodySmall
                                                        ?.copyWith(
                                                          color: cs
                                                              .onSurfaceVariant,
                                                        ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: 'Eliminar',
                                              onPressed: () =>
                                                  _confirmDeleteStudent(s),
                                              icon: Icon(
                                                Icons.delete_outline_rounded,
                                                color: cs.error,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 10),
                                        SizedBox(
                                          width: double.infinity,
                                          child: FilledButton.icon(
                                            onPressed: () =>
                                                _openDetectorFor(s),
                                            icon: const Icon(
                                              Icons.camera_alt_rounded,
                                            ),
                                            label: const Text('Analizar'),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                      ],
                    ),
            ),
    );
  }
}

// ---------- STUDENT DETAIL (analysis) ----------
class StudentDetailPage extends StatefulWidget {
  final StudentModel student;
  final CourseModel course;
  const StudentDetailPage({
    super.key,
    required this.student,
    required this.course,
  });
  @override
  State<StudentDetailPage> createState() => _StudentDetailPageState();
}

class _StudentDetailPageState extends State<StudentDetailPage> {
  List<AnalysisModel> history = [];
  bool _loading = true;

  String get _sharedStudentKey {
    return widget.student.sharedStudentKey ??
        ElexisCloudRepository.buildSharedStudentKey(
          name: widget.student.name,
          apellidos: widget.student.apellidos,
          grade: widget.student.grade,
        );
  }

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    if (!mounted) return;
    setState(() => _loading = true);
    final merged = <AnalysisModel>[];
    try {
      merged.addAll(
        await ElexisCloudRepository.instance.fetchStudentHistory(
          localUserId: widget.student.userId,
          name: widget.student.name,
          apellidos: widget.student.apellidos,
          grade: widget.student.grade,
          storedSharedKey: widget.student.sharedStudentKey,
          courseFsId: widget.course.firestoreId,
          studentFsId: widget.student.firestoreId,
        ),
      );
    } catch (e, st) {
      noteControlled(e, st, 'historial');
    }

    final courseId = widget.course.id;
    if (courseId != null) {
      final mates = await DBProvider.db.getStudentsByCourse(courseId);
      for (final mate in mates) {
        if (mate.id == null) continue;
        final isSame = mate.id == widget.student.id ||
            ElexisCloudRepository.samePerson(mate, widget.student);
        if (!isSame) continue;
        merged.addAll(await DBProvider.db.getAnalysisByStudent(mate.id!));
      }
    } else if (widget.student.id != null) {
      merged.addAll(
        await DBProvider.db.getAnalysisByStudent(widget.student.id!),
      );
    }

    final seen = <String>{};
    final unique = <AnalysisModel>[];
    for (final item in merged) {
      final image = (item.imagePath ?? item.fallbackImagePath ?? '').trim();
      final stamp = item.date.length >= 16 ? item.date.substring(0, 16) : item.date;
      final key = image.isNotEmpty ? 'img:$image' : 'd:$stamp|${item.result}';
      if (!seen.add(key)) continue;
      unique.add(item);
    }
    unique.sort((a, b) => b.date.compareTo(a.date));
    if (!mounted) return;
    setState(() {
      history = unique;
      _loading = false;
    });
  }

  Future<void> _showLargeImagePreview(
    String? imagePath, {
    String? fallbackImagePath,
  }) async {
    if (!mounted) return;
    await showAnalysisImageDialog(
      context,
      imagePath,
      fallbackSource: fallbackImagePath,
    );
  }

  /// Abre el detector real (TFLite + OCR + reglas) integrado desde e_lexis.
  Future<void> _openDetector() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => DiagnosticoEscritoPage(
          studentSharedKey: _sharedStudentKey,
          studentDisplayName: widget.student.fullDisplayName,
          studentId: widget.student.id,
          localUserId: widget.student.userId,
          courseFirestoreId: widget.course.firestoreId,
          studentFirestoreId: widget.student.firestoreId,
        ),
      ),
    );
    if (mounted) await _loadHistory();
  }

  Future<void> _exportStudentDiagnosisReport() async {
    var dialogOpen = true;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final summary = await ElexisCloudRepository.instance
          .getSharedStudentDiagnosisSummary(_sharedStudentKey);
      if (!mounted) return;
      Navigator.pop(context);
      dialogOpen = false;

      final total = (summary['total'] as int?) ?? 0;
      if (total == 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Este estudiante aún no tiene diagnósticos compartidos.'),
          ),
        );
        return;
      }

      final latest = (summary['latest'] as Map<String, dynamic>?) ??
          <String, dynamic>{};
      final currentTeacherName = (FirebaseAuth.instance.currentUser?.displayName ??
              FirebaseAuth.instance.currentUser?.email ??
              'Profesor')
          .trim();
      final totalsByTeacher = (summary['totalsByTeacher'] as Map<String, int>? ??
          <String, int>{});
      final totalCurrentTeacher = totalsByTeacher[currentTeacherName] ?? 0;

      final doc = pw.Document();
      final fecha = latest['diagnosedAt'] is Timestamp
          ? (latest['diagnosedAt'] as Timestamp).toDate()
          : DateTime.now();

      doc.addPage(
        pw.MultiPage(
          build: (_) => [
            pw.Text(
              'Reporte de diagnóstico por estudiante',
              style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 8),
            pw.Text('Estudiante: ${widget.student.fullDisplayName}'),
            pw.Text('Clave compartida: $_sharedStudentKey'),
            pw.Text('Total de diagnósticos: $total'),
            pw.Text(
              'Total diagnósticos de $currentTeacherName: $totalCurrentTeacher',
            ),
            pw.SizedBox(height: 12),
            pw.Text(
              'Último diagnóstico',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
            pw.Text('Fecha: ${fecha.toLocal()}'),
            pw.Text('Resultado: ${latest['finalDiagnosis'] ?? '-'}'),
            pw.Text(
              'Confianza: ${(((latest['confidence'] as num?) ?? 0) * 100).toStringAsFixed(0)}%',
            ),
            pw.Text('Profesor: ${latest['teacherName'] ?? '-'}'),
          ],
        ),
      );

      await Printing.layoutPdf(onLayout: (_) async => doc.save());
    } catch (e, st) {
      noteControlled(e, st, 'reporte');
      if (!mounted) return;
      if (dialogOpen) Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No se pudo generar el reporte. ${controlledErrorMessage(e)}',
          ),
        ),
      );
    }
  }

  bool _hasImage(AnalysisModel h) {
    final a = h.imagePath?.trim() ?? '';
    final b = h.fallbackImagePath?.trim() ?? '';
    return a.isNotEmpty || b.isNotEmpty;
  }

  String _historySubtitle(AnalysisModel h) {
    final date = h.date.split('T').first;
    final parts = h.result.split('·');
    final teacher = parts.length > 1 ? parts.last.trim() : '';
    if (teacher.isEmpty) return date;
    return '$date  ·  $teacher';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: ElexisAppBar(title: widget.student.fullDisplayName),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            child: Material(
              color: cs.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(
                  color: ElexisBrand.sectionAnalysis.withValues(alpha: 0.28),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 28,
                          backgroundColor: _studentAccent(widget.student)
                              .withValues(alpha: 0.18),
                          child: Text(
                            widget.student.fullDisplayName.isNotEmpty
                                ? widget.student.fullDisplayName[0]
                                    .toUpperCase()
                                : '?',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: _studentAccent(widget.student),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.student.fullDisplayName,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              if (widget.student.genderLabel.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                _GenderChip(
                                  label: widget.student.genderLabel,
                                  color: _studentAccent(widget.student),
                                ),
                              ],
                              const SizedBox(height: 2),
                              Text(
                                [
                                  if (widget.student.grade.trim().isNotEmpty)
                                    'Grado: ${widget.student.grade}',
                                  if (widget.student.age != null)
                                    'Edad: ${widget.student.age}',
                                ].join('  ·  '),
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _openDetector,
                      icon: const Icon(Icons.camera_alt_rounded),
                      label: const Text('Tomar escrito'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _exportStudentDiagnosisReport,
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('Reporte PDF'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                history.isEmpty
                    ? 'Historial'
                    : 'Historial (${history.length})',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : history.isEmpty
                    ? const EmptyState(
                        icon: Icons.photo_camera_outlined,
                        title: 'Sin análisis aún',
                        subtitle:
                            'Pulsa «Tomar escrito» para fotografiar la muestra.',
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
                        itemCount: history.length,
                        itemBuilder: (_, i) {
                          final h = history[i];
                          final color = DiagnosisColors.colorFor(h.result);
                          final label = DiagnosisColors.shortLabel(h.result);
                          final hasImage = _hasImage(h);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Material(
                              color: cs.surface,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(
                                  color: color.withValues(alpha: 0.35),
                                ),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: hasImage
                                    ? () => _showLargeImagePreview(
                                          h.imagePath,
                                          fallbackImagePath:
                                              h.fallbackImagePath,
                                        )
                                    : null,
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: hasImage
                                            ? AnalysisImagePreview(
                                                source: h.imagePath,
                                                fallbackSource:
                                                    h.fallbackImagePath,
                                                width: 92,
                                                height: 92,
                                                fit: BoxFit.cover,
                                              )
                                            : Container(
                                                width: 92,
                                                height: 92,
                                                color: cs
                                                    .surfaceContainerHighest,
                                                alignment: Alignment.center,
                                                child: Icon(
                                                  Icons
                                                      .image_not_supported_outlined,
                                                  color: cs.onSurfaceVariant,
                                                ),
                                              ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color: color.withValues(
                                                  alpha: 0.14,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(20),
                                              ),
                                              child: Text(
                                                label,
                                                style: TextStyle(
                                                  color: color,
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            Text(
                                              _historySubtitle(h),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    color: cs.onSurfaceVariant,
                                                  ),
                                            ),
                                            if (!hasImage) ...[
                                              const SizedBox(height: 6),
                                              Text(
                                                'Sin foto (se guardó antes de activar Storage)',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall
                                                    ?.copyWith(
                                                      color: cs.error,
                                                    ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

Color _studentAccent(StudentModel s) {
  switch (s.gender) {
    case 'femenino':
    case 'nina':
      return const Color(0xFFC45D7A);
    case 'masculino':
    case 'nino':
      return ElexisBrand.sectionCourses;
    case 'no_especificar':
    case 'otro':
      return ElexisBrand.sectionCalendar;
    default:
      return ElexisBrand.sectionCourses;
  }
}

class _GenderChip extends StatelessWidget {
  final String label;
  final Color color;

  const _GenderChip({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

