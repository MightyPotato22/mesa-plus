import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mesaj_merkezi/core/bridge.dart';
import 'package:mesaj_merkezi/core/models.dart';
import 'package:mesaj_merkezi/core/settings.dart';
import 'package:mesaj_merkezi/l10n/stored_labels.dart';
import 'package:mesaj_merkezi/screens/chat_screen.dart';

class _FakeBridge implements CoreBridge {
  final _messages = [
    Message(
      id: 'm1',
      sender: 'Deniz',
      text: 'Are you coming tonight?',
      time: DateTime(2026, 11, 27, 18),
      outgoing: false,
    ),
    Message(
      id: 'm2',
      sender: 'Deniz',
      text: 'Yarın akşam geliyorum, sen de gel',
      time: DateTime(2026, 11, 27, 18, 1),
      outgoing: false,
    ),
  ];

  @override
  Stream<String> get changes => const Stream.empty();
  @override
  Future<List<Message>> messages(String key) async => _messages;
  @override
  Future<ReplyMode> replyMode(Conversation c) async => ReplyMode.app;
  @override
  Future<List<ScheduledMessage>> scheduledMessages({String? key}) async =>
      const [];
  @override
  Future<void> markRead(String key) async {}
  @override
  Future<void> setActiveConversation(String? key) async {}
  @override
  Future<AppSettings> settings() async => const AppSettings();
  @override
  Future<Set<String>> shareKinds(String packageName) async => {'photo'};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _openChat(WidgetTester tester, _FakeBridge bridge) async {
  await tester.pumpWidget(
    MaterialApp(
      home: ChatScreen(
        bridge: bridge,
        conversation: Conversation(
          key: 'com.instagram.android|Deniz',
          packageName: 'com.instagram.android',
          title: 'Deniz',
          isGroup: false,
          lastText: '',
          lastTime: DateTime(2026, 11, 27),
          unread: 0,
          canReply: false,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('No translate controls under messages or in their action menu', (
    tester,
  ) async {
    await _openChat(tester, _FakeBridge());
    expect(find.text('Çevir'), findsNothing);
    await tester.longPress(find.text('Are you coming tonight?'));
    await tester.pumpAndSettle();
    expect(find.text('Kopyala'), findsOneWidget);
    expect(find.text('Çevir'), findsNothing);
    expect(find.byIcon(Icons.translate_rounded), findsNothing);
  });

  test('mesaj haritasından çeviri okunur', () {
    final m = Message.fromMap({
      'id': '1',
      'sender': 'Deniz',
      'text': 'Hello',
      'time': 0,
      'outgoing': false,
      'translation': 'Merhaba',
      'translationTo': 'tr',
      'translationFromName': 'İngilizce',
    });
    expect(m.translation, 'Merhaba');
    expect(m.translationTo, 'tr');
    expect(m.translationFromName, 'İngilizce');
  });

  test('medya etiketi çevrilmez', () {
    expect(storedCaption('📷 Fotoğraf: Look at this'), 'Look at this');
    expect(storedCaption('📷 Fotoğraf'), '');
    expect(storedCaption('😀 Çıkartma'), '');
    expect(storedCaption('See you'), 'See you');
  });
}
