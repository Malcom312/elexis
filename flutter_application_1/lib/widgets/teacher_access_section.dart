import 'dart:async';

import 'package:flutter/material.dart';

import '../services/admin_overview.dart';
import '../services/controlled_exception.dart';
import '../services/teacher_access.dart';
import '../theme/elexis_brand.dart';

/// Lista de docentes con interruptor para restringir el acceso.
class TeacherAccessSection extends StatefulWidget {
  final List<AdminDiagnosticRecord> records;

  const TeacherAccessSection({super.key, required this.records});

  @override
  State<TeacherAccessSection> createState() => _TeacherAccessSectionState();
}

class _TeacherAccessSectionState extends State<TeacherAccessSection> {
  StreamSubscription<Set<String>>? _sub;
  Set<String> _restricted = {};
  String? _busyUid;
  String? _error;

  @override
  void initState() {
    super.initState();
    _sub = TeacherAccess.watchRestrictedUids().listen(
      (uids) {
        if (!mounted) return;
        setState(() {
          _restricted = uids;
          _error = null;
        });
      },
      onError: (Object err) {
        if (!mounted) return;
        setState(() => _error = 'No se pudo leer quién está restringido.');
      },
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _toggle(TeacherIdentity teacher, bool restricted) async {
    setState(() {
      _busyUid = teacher.uid;
      _error = null;
    });
    try {
      await TeacherAccess.setRestricted(
        uid: teacher.uid,
        name: teacher.name,
        restricted: restricted,
      );
    } catch (e, st) {
      noteControlled(e, st, 'restringir docente');
      if (!mounted) return;
      setState(() {
        _error = restricted
            ? 'No se pudo restringir a ${teacher.name}.'
            : 'No se pudo activar a ${teacher.name}.';
      });
    } finally {
      if (mounted) setState(() => _busyUid = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = TeacherAccess.currentUid;
    final teachers = teachersFromRecords(widget.records)
        .where((teacher) => teacher.uid != me)
        .toList();
    final tt = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Docentes',
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 2),
            Text(
              'Restringir cierra el acceso a cursos y diagnósticos. '
              'Activar lo devuelve.',
              style: tt.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            if (_error != null) ...[
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              const SizedBox(height: 8),
            ],
            if (teachers.isEmpty)
              const Text('Todavía no hay docentes con diagnósticos.')
            else
              for (final teacher in teachers)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: CircleAvatar(
                    backgroundColor: ElexisBrand.sectionAdmin.withValues(alpha: 0.16),
                    child: Icon(
                      _restricted.contains(teacher.uid)
                          ? Icons.lock_outline_rounded
                          : Icons.person_outline_rounded,
                      color: ElexisBrand.sectionAdmin,
                    ),
                  ),
                  title: Text(teacher.name),
                  subtitle: Text(
                    _restricted.contains(teacher.uid) ? 'Restringido' : 'Puede entrar',
                  ),
                  value: _restricted.contains(teacher.uid),
                  onChanged: _busyUid == null
                      ? (value) => _toggle(teacher, value)
                      : null,
                ),
          ],
        ),
      ),
    );
  }
}
