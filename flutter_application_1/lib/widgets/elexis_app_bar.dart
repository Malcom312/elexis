import 'package:flutter/material.dart';

/// AppBar con gradiente acorde al [ColorScheme] (claro/oscuro).
///
/// En tema claro, Material 3 aplica `surfaceTint` sobre la AppBar y puede
/// dejar iconos `onPrimary` casi invisibles; forzamos contraste según luminancia.
class ElexisAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final List<Widget>? actions;

  const ElexisAppBar({
    super.key,
    required this.title,
    this.actions,
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final gradEnd = Color.lerp(cs.primary, cs.tertiary, 0.45)!;
    final lum = (cs.primary.computeLuminance() + gradEnd.computeLuminance()) / 2;
    final onGradient = lum > 0.55 ? const Color(0xFF1A1A1A) : Colors.white;

    return AppBar(
      title: Text(
        title,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: onGradient,
          shadows: lum <= 0.55
              ? const [Shadow(color: Color(0x40000000), blurRadius: 6)]
              : null,
        ),
      ),
      centerTitle: true,
      actions: actions,
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      flexibleSpace: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [cs.primary, gradEnd],
          ),
        ),
      ),
      foregroundColor: onGradient,
      iconTheme: IconThemeData(color: onGradient),
      actionsIconTheme: IconThemeData(color: onGradient),
    );
  }
}
