import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mesaj_merkezi/ui/avatars.dart';

void main() {
  Future<void> pump(WidgetTester tester, String packageName) async {
    // Önceki simgenin durumu taşınmasın.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        home: Center(child: AppIcon(packageName: packageName, size: 28)),
      ),
    );
    await tester.pump();
  }

  testWidgets('Services have monochrome marks without loading PNGs', (
    tester,
  ) async {
    for (final entry in {
      'com.zhiliaoapp.musically': 'tiktok',
      'org.telegram.messenger': 'telegram',
      'com.whatsapp': 'whatsapp',
      'com.instagram.android': 'instagram',
      'com.facebook.orca': 'messenger',
      'web:discord': 'discord',
      'ro.mercador': 'olxro',
      'com.whatsapp.w4b': 'business',
      'web:messenger': 'messenger',
    }.entries) {
      await pump(tester, entry.key);
      expect(find.byKey(ValueKey('mark-${entry.value}')), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    }
    await pump(tester, 'onechat.sms');
    expect(find.byIcon(Icons.sms_outlined), findsOneWidget);
    await pump(tester, 'Example');
    expect(find.text('E'), findsOneWidget);
  });
}
