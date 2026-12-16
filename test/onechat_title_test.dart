import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mesaj_merkezi/ui/large_title.dart';
import 'package:mesaj_merkezi/ui/theme.dart';

void main() {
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
