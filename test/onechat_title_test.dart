import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mesaj_merkezi/core/settings.dart';
import 'package:mesaj_merkezi/screens/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mesaj_merkezi/ui/large_title.dart';
import 'package:mesaj_merkezi/ui/theme.dart';

void main() {
  testWidgets(
    'AMOLED is pure black in the inbox and chat and persists across launches',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await LocalPrefs.load();
      expect(prefs.themeChoice.value, ThemeChoice.system);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ThemeTile(prefs: prefs)),
        ),
      );
      await tester.tap(find.text('Tema'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('AMOLED'));
      await tester.pumpAndSettle();
      expect(find.text('AMOLED'), findsOneWidget);
      expect((await LocalPrefs.load()).themeChoice.value, ThemeChoice.amoled);
      final theme = AppTheme.amoled();
      expect(theme.scaffoldBackgroundColor, Colors.black);
      expect(theme.appBarTheme.backgroundColor, Colors.black);
      expect(AppTheme.backdrop(theme.colorScheme), Colors.black);
      expect(AppTheme.dark().scaffoldBackgroundColor, isNot(Colors.black));
      await prefs.setThemeChoice(ThemeChoice.system);
      expect((await LocalPrefs.load()).themeChoice.value, ThemeChoice.system);
    },
  );
  for (final dark in [false, true]) {
    testWidgets('Solid tab heading in ${dark ? "dark" : "light"} mode', (
      tester,
    ) async {
      final theme = dark ? AppTheme.dark() : AppTheme.light();
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Builder(
            builder: (context) =>
                Scaffold(appBar: largeTitleAppBar(context, title: 'Services')),
          ),
        ),
      );
      final title = find.text('Services');
      expect(
        find.ancestor(of: title, matching: find.byType(ShaderMask)),
        findsNothing,
      );
      expect(
        tester.widget<Text>(title).style?.color,
        dark ? Colors.white : theme.colorScheme.onSurface,
      );
    });
  }
}
