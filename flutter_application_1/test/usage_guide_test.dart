import 'package:elexis/pages/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('repetir guía abre los pasos en el momento', (tester) async {
    SharedPreferences.setMockInitialValues({'themeMode': 'light'});
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          userId: 1,
          onThemeChange: (_) {},
          onThemeModeChange: (_) {},
          onUserChange: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Repetir guía de uso'));
    await tester.pumpAndSettle();

    expect(find.text('Guía de uso'), findsOneWidget);
    expect(find.text('Bienvenida'), findsOneWidget);
    expect(find.textContaining('Paso 1 de'), findsOneWidget);
  });
}
