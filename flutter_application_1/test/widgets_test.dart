import 'package:elexis/theme/app_theme.dart';
import 'package:elexis/widgets/empty_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('EmptyState muestra título y subtítulo', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: EmptyState(
            icon: Icons.folder_open,
            title: 'Aún no hay cursos',
            subtitle: 'Crea el primero para empezar',
          ),
        ),
      ),
    );
    expect(find.text('Aún no hay cursos'), findsOneWidget);
    expect(find.text('Crea el primero para empezar'), findsOneWidget);
    expect(find.byIcon(Icons.folder_open), findsOneWidget);
  });

  test('los tres temas de la app se construyen', () {
    expect(AppTheme.light().useMaterial3, isTrue);
    expect(AppTheme.dark().brightness, Brightness.dark);
    expect(AppTheme.pastel().colorScheme.primary, isNotNull);
  });
}
