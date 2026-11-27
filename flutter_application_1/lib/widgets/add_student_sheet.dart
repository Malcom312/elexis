import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/primary_age.dart';
import '../theme/elexis_brand.dart';

class NewStudentDraft {
  final String name;
  final String apellidos;
  final int? age;
  final String grade;
  final String gender;

  const NewStudentDraft({
    required this.name,
    required this.apellidos,
    required this.age,
    required this.grade,
    required this.gender,
  });
}

Future<NewStudentDraft?> showAddStudentSheet(BuildContext context) {
  return showModalBottomSheet<NewStudentDraft>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => const _AddStudentSheet(),
  );
}

class _AddStudentSheet extends StatefulWidget {
  const _AddStudentSheet();

  @override
  State<_AddStudentSheet> createState() => _AddStudentSheetState();
}

class _AddStudentSheetState extends State<_AddStudentSheet> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _surname = TextEditingController();
  final _age = TextEditingController();
  final _grade = TextEditingController();
  String _gender = 'no_especificar';

  @override
  void dispose() {
    _name.dispose();
    _surname.dispose();
    _age.dispose();
    _grade.dispose();
    super.dispose();
  }

  InputDecoration _field(String label, {String? hint, IconData? icon}) {
    final cs = Theme.of(context).colorScheme;
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: icon == null ? null : Icon(icon),
      filled: true,
      fillColor: cs.surfaceContainerHighest.withValues(alpha: 0.55),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
    );
  }

  void _toggleGender(String value) {
    setState(() {
      _gender = _gender == value ? 'no_especificar' : value;
    });
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.pop(
      context,
      NewStudentDraft(
        name: _name.text.trim(),
        apellidos: _surname.text.trim(),
        age: int.tryParse(_age.text.trim()),
        grade: _grade.text.trim(),
        gender: _gender.isEmpty ? 'no_especificar' : _gender,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 12 + bottom),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Nuevo estudiante',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: _field(
                  'Nombre',
                  hint: 'Ej. Ana',
                  icon: Icons.badge_outlined,
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Escribe el nombre' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _surname,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: _field(
                  'Apellidos',
                  hint: 'Opcional',
                  icon: Icons.family_restroom_outlined,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _grade,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: _field(
                  'Grado',
                  hint: 'Ej. Transición',
                  icon: Icons.school_outlined,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _age,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(2),
                ],
                decoration: _field(
                  'Edad',
                  hint: 'De ${PrimaryAge.min} a ${PrimaryAge.max}',
                  icon: Icons.cake_outlined,
                ),
                validator: (value) => PrimaryAge.messageFor(value ?? ''),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _MiniGender(
                      selected: _gender == 'femenino',
                      label: 'Femenino',
                      tooltip: 'Femenino',
                      icon: Icons.female_rounded,
                      accent: const Color(0xFFC45D7A),
                      onTap: () => _toggleGender('femenino'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MiniGender(
                      selected: _gender == 'masculino',
                      label: 'Masculino',
                      tooltip: 'Masculino',
                      icon: Icons.male_rounded,
                      accent: ElexisBrand.sectionCourses,
                      onTap: () => _toggleGender('masculino'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              SizedBox(
                height: 54,
                child: FilledButton.icon(
                  onPressed: _submit,
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Guardar'),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniGender extends StatelessWidget {
  final bool selected;
  final String label;
  final String tooltip;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;

  const _MiniGender({
    required this.selected,
    required this.label,
    required this.tooltip,
    required this.icon,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
      color: selected
          ? accent.withValues(alpha: 0.16)
          : cs.surfaceContainerHighest.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 52,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? accent
                  : cs.outlineVariant.withValues(alpha: 0.4),
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                color: selected ? accent : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                  color: selected ? accent : cs.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
