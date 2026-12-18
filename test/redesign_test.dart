import 'package:flutter/services.dart';
import 'package:mesaj_merkezi/core/web_services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mesaj_merkezi/core/bridge.dart';
import 'package:mesaj_merkezi/core/format.dart';
import 'package:mesaj_merkezi/core/models.dart';
import 'package:mesaj_merkezi/core/settings.dart';
import 'package:mesaj_merkezi/screens/chat_screen.dart';
import 'package:mesaj_merkezi/screens/inbox_screen.dart';
import 'package:mesaj_merkezi/screens/settings_screen.dart';
import 'package:mesaj_merkezi/ui/avatars.dart';

final _now = DateTime.now();

Message _msg(
  String id,
  String text, {
  DateTime? time,
  bool outgoing = false,
  String? sender = 'Ali',
  String? mediaPath,
  String? mediaKind,
  bool downloadable = false,
}) => Message(
  id: id,
  sender: outgoing ? null : sender,
  text: text,
  time: time ?? _now,
  outgoing: outgoing,
  mediaPath: mediaPath,
  mediaKind: mediaKind,
  downloadable: downloadable,
);

class _FakeBridge implements CoreBridge {
  _FakeBridge({
    this.messageList = const [],
    this.unified = false,
    this.mode = ReplyMode.direct,
  });

  final List<Message> messageList;
  bool unified;
  final ReplyMode mode;

  /// WhatsApp yanıt servisi; null: eski yerel taraf gibi okunamaz.
  bool? ownReplies;
  final opened = <String>[];
  final sentViaApp = <String>[];
  final replies = <String>[];
  final reactions = <(String, String, String, bool, bool)>[];
  @override
  Future<bool> reactToMessage(
    String key,
    String id,
    String emoji, {
    required bool remove,
    required bool telegram,
  }) async {
    reactions.add((key, id, emoji, remove, telegram));
    return true;
  }

  @override
  Future<void> telegramLoadHistory(String key) async {}
  final updates = <AppSettings>[];
  int permissionRequests = 0;

  @override
  Stream<String> get changes => const Stream.empty();
  @override
  Stream<bool> get listenerStatusChanges => const Stream.empty();
  @override
  Stream<String> get openRequests => const Stream.empty();
  @override
  Future<String?> takeLaunchConversation() async => null;
  @override
  Future<ListenerStatus> listenerStatus() async =>
      const ListenerStatus(enabled: true, connected: true);
  @override
  Future<List<Conversation>> conversations({bool archived = false}) async =>
      const [];
  @override
  Future<int> archivedCount() async => 0;
  @override
  Future<AppSettings> settings() async =>
      AppSettings(unifiedNotifications: unified);
  @override
  Future<void> updateSettings(AppSettings settings) async {
    updates.add(settings);
    unified = settings.unifiedNotifications;
  }

  @override
  Future<void> requestNotificationPermission() async => permissionRequests++;
  @override
  Future<List<Message>> messages(String key) async => messageList;
  @override
  Future<bool> canReply(String key) async => mode == ReplyMode.direct;
  @override
  Future<ReplyMode> replyMode(Conversation c) async => mode;
  @override
  Future<bool> sendViaApp(Conversation c, String text) async {
    sentViaApp.add(text);
    return true;
  }

  @override
  Future<bool> ownRepliesEnabled() async =>
      ownReplies ?? (throw UnimplementedError());

  @override
  Future<void> sendReply(String key, String text) async => replies.add(text);
  @override
  Future<void> markRead(String key) async {}
  @override
  Future<void> setActiveConversation(String? key) async {}
  @override
  Future<bool> openInSourceApp(Conversation c) async {
    opened.add(c.key);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('biçimlendirme', () {
    final now = DateTime(2026, 10, 10, 15); // cumartesi

    test('gün ayracı', () {
      expect(formatDayLabel(DateTime(2026, 10, 10, 1), now), 'Bugün');
      expect(formatDayLabel(DateTime(2026, 10, 9, 23), now), 'Dün');
      expect(formatDayLabel(DateTime(2026, 10, 6, 12), now), 'Salı');
      expect(formatDayLabel(DateTime(2026, 9, 1), now), '1 Eylül');
      expect(formatDayLabel(DateTime(2025, 12, 31), now), '31 Aralık 2025');
    });

    test('baş harfler', () {
      expect(initialsOf('Ali Veli'), 'AV');
      expect(initialsOf('aile'), 'A');
      expect(initialsOf('  çelik  hat  grubu '), 'ÇH');
      expect(initialsOf(''), '?');
    });
  });

  group('medya kararları', () {
    test('video ve GIF oynatılır', () {
      expect(_msg('1', '🎥 Video', mediaKind: 'video').isVideo, isTrue);
      expect(_msg('2', 'GIF', mediaKind: 'animation').isVideo, isTrue);
      expect(_msg('3', '📷 Fotoğraf', mediaKind: 'photo').isVideo, isFalse);
    });

    test('görseli gelmeyen medya kaynak uygulamada açılır', () {
      expect(_msg('1', '🎥 Video').mediaOnlyInSourceApp, isTrue);
      expect(
        _msg('2', '📷 Fotoğraf', mediaPath: '/x.jpg').mediaOnlyInSourceApp,
        isFalse,
      );
      expect(
        _msg('3', '🎥 Video', downloadable: true).mediaOnlyInSourceApp,
        isFalse,
      );
      expect(_msg('4', 'merhaba').mediaOnlyInSourceApp, isFalse);
    });

    test('indirilen medya türü', () {
      expect(const MediaFile(path: '/a', kind: 'video').isVideo, isTrue);
      expect(const MediaFile(path: '/a', kind: 'photo').isVideo, isFalse);
    });
  });

  group('sohbet ekranı', () {
    Future<_FakeBridge> pump(
      WidgetTester tester,
      List<Message> messages, {
      ReplyMode mode = ReplyMode.direct,
      bool? ownReplies,
      bool custom = false,
      bool group = false,
      String source = 'example.market',
      bool telegram = false,
    }) async {
      final bridge = _FakeBridge(messageList: messages, mode: mode)
        ..ownReplies = ownReplies;
      await tester.pumpWidget(
        MaterialApp(
          home: ChatScreen(
            bridge: bridge,
            conversation: Conversation(
              key: telegram
                  ? 'tg|123'
                  : custom
                  ? 'local:$source|Ali'
                  : 'com.whatsapp|Ali',
              packageName: telegram
                  ? 'org.telegram.messenger'
                  : custom
                  ? source
                  : 'com.whatsapp',
              title: 'Ali',
              isGroup: group,
              lastText: '',
              lastTime: _now,
              unread: 0,
              canReply: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return bridge;
    }

    testWidgets(
      'Opening the source from reactions never sends an emoji message',
      (t) async {
        final bridge = await pump(t, [_msg('r1', 'Hello')]);
        await t.longPress(find.text('Hello'));
        await t.pumpAndSettle();
        await t.tap(find.text('WhatsApp uygulamasında aç'));
        await t.pumpAndSettle();
        expect(bridge.opened, ['com.whatsapp|Ali']);
        expect(bridge.reactions, isEmpty);
        expect(bridge.replies, isEmpty);
      },
    );

    testWidgets('private reactions do not send a text reply', (t) async {
      final bridge = await pump(t, [_msg('r1', 'Hello')]);
      await t.longPress(find.text('Hello'));
      await t.pumpAndSettle();
      expect(find.text('Yalnızca OneChat’te'), findsOneWidget);
      await t.tap(find.text('👍'));
      await t.pumpAndSettle();
      expect(bridge.reactions, [
        ('com.whatsapp|Ali', 'r1', '👍', false, false),
      ]);
      expect(bridge.replies, isEmpty);
      expect(bridge.sentViaApp, isEmpty);
    });

    testWidgets('badges remove the reaction on the selected row', (t) async {
      final bridge = await pump(t, [
        Message.fromMap({
          'id': 'r2',
          'text': 'Hello',
          'outgoing': false,
          'time': 123,
          'ownReaction': '👍',
          'conversationKey': 'com.whatsapp|Ali',
        }),
      ]);
      await t.tap(find.byKey(const ValueKey('own-reaction-r2')));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('Kaldır'));
      await t.pumpAndSettle();
      expect(bridge.reactions, [('com.whatsapp|Ali', 'r2', '👍', true, false)]);
    });

    testWidgets('native Telegram requests confirmation before reacting', (
      t,
    ) async {
      final bridge = await pump(t, [
        _msg('tg-123-45', 'Hello'),
      ], telegram: true);
      await t.longPress(find.text('Hello'));
      await t.pumpAndSettle();
      expect(find.text('Telegram’da tepki ver'), findsOneWidget);
      await t.tap(find.text('👍'));
      await t.pumpAndSettle();
      expect(bridge.reactions, isEmpty);
      await t.tap(find.widgetWithText(FilledButton, 'Gönder'));
      await t.pumpAndSettle();
      expect(bridge.reactions, [('tg|123', 'tg-123-45', '👍', false, true)]);
      expect(bridge.replies, isEmpty);
    });

    testWidgets('one group avatar per sender run and no avatar for me', (
      t,
    ) async {
      final rows = [
        _msg('g1', 'Hello', sender: 'Nora'),
        _msg('g2', 'How are you?', sender: 'Nora'),
        _msg('g3', 'Fine', sender: 'Dana'),
        _msg('g4', 'Welcome', outgoing: true),
      ];
      await pump(t, rows, group: true);
      expect(find.text('N'), findsOneWidget);
      expect(find.text('D'), findsOneWidget);
      expect(find.text('Nora'), findsOneWidget);
      expect(find.text('Dana'), findsOneWidget);
      await t.tap(find.byTooltip('Diğer'));
      await t.pumpAndSettle();
      expect(find.text('Medya'), findsOneWidget);
      expect(find.text('WhatsApp uygulamasında aç'), findsOneWidget);
    });

    testWidgets(
      'same-name senders with different thumbnails start separate runs',
      (t) async {
        await pump(t, [
          for (final id in ['a', 'b'])
            Message.fromMap({
              'id': id,
              'sender': 'Nora',
              'text': 'Hi',
              'time': 123,
              'outgoing': false,
              'senderAvatarToken': id,
            }),
        ], group: true);
        expect(find.text('Nora'), findsNWidgets(2));
      },
    );

    test('sender avatar path is independent of photo attachments', () {
      final row = Message.fromMap({
        'id': 'g',
        'sender': 'Nora',
        'text': 'Hi',
        'time': 123,
        'outgoing': false,
        'senderAvatarPath': '/cache/avatar.png',
        'mediaPath': '/media/photo.jpg',
      });
      expect(row.senderAvatarPath, '/cache/avatar.png');
      expect(row.mediaPath, '/media/photo.jpg');
    });

    testWidgets(
      'OLX alerts open only the selected web session without sending content',
      (t) async {
        const channel = MethodChannel('mesaj_merkezi/web');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final calls = <MethodCall>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
        WebRegistry.update([
          for (final id in ['olxro', 'olxro-2'])
            WebService(
              id: id,
              catalogId: 'olxro',
              name: id,
              url: 'https://www.olx.ro/myaccount/answers/',
              color: Colors.teal,
              notify: false,
              background: false,
            ),
        ]);
        addTearDown(() {
          messenger.setMockMethodCallHandler(channel, null);
          WebRegistry.update([]);
        });
        await pump(
          t,
          [_msg('1', 'Generic listing notice')],
          custom: true,
          source: 'ro.mercador',
        );
        expect(calls, isEmpty);
        await t.tap(find.text('olxro-2 · Web mesajları'));
        await t.pumpAndSettle();
        expect(calls.single.method, 'open');
        expect(calls.single.arguments, {'id': 'olxro-2'});
      },
    );

    testWidgets('custom sources only offer the original app for replies', (
      tester,
    ) async {
      final bridge = await pump(tester, [_msg('1', 'hello')], custom: true);
      expect(find.byType(TextField), findsNothing);
      expect(
        find.text('Yanıtlamak için kaynak uygulamayı açın.'),
        findsOneWidget,
      );
      await tester.tap(find.text('example.market uygulamasında aç'));
      await tester.pumpAndSettle();
      expect(bridge.opened, ['local:example.market|Ali']);
      expect(bridge.sentViaApp, isEmpty);
      expect(bridge.replies, isEmpty);
    });

    testWidgets(
      'reaction replaces the notification line and reveals the actor',
      (tester) async {
        await pump(tester, [
          _msg('1', 'come here', outgoing: true),
          _msg('2', 'Bob reacted ❤️ to:come here'),
          _msg('3', 'Ana reacted ❤️ to:come here'),
        ]);
        expect(find.text('Bob reacted ❤️ to:come here'), findsNothing);
        await tester.tap(find.text('❤️ 2'));
        await tester.pumpAndSettle();
        expect(find.text('Bob'), findsOneWidget);
        expect(find.text('Ana'), findsOneWidget);
      },
    );

    testWidgets('gün ayraçları gösterilir', (tester) async {
      await pump(tester, [
        _msg('1', 'dünkü', time: _now.subtract(const Duration(days: 1))),
        _msg('2', 'bugünkü'),
      ]);
      expect(find.text('Dün'), findsOneWidget);
      expect(find.text('Bugün'), findsOneWidget);
    });

    testWidgets('WhatsApp videosu için kaynakta aç kartı', (tester) async {
      final bridge = await pump(tester, [_msg('1', '🎥 Video')]);
      final link = find.text("WhatsApp'ta aç");
      expect(link, findsOneWidget);
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(bridge.opened, ['com.whatsapp|Ali']);
    });

    testWidgets('boş metinde mikrofon, yazınca gönder', (tester) async {
      final bridge = await pump(tester, [_msg('1', 'selam')]);
      expect(
        find.byTooltip('Sesli mesaj: dokunun ya da basılı tutun'),
        findsOneWidget,
      );
      expect(find.byTooltip('Fotoğraf, video, dosya'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'merhaba');
      await tester.pump();
      expect(
        find.byTooltip('Sesli mesaj: dokunun ya da basılı tutun'),
        findsNothing,
      );
      await tester.tap(find.byTooltip('Gönder (basılı tutun: zamanla)'));
      await tester.pumpAndSettle();
      expect(bridge.replies, ['merhaba']);
    });

    testWidgets(
      'yanıt yolu yokken mesaj uygulamada hazır açılır (karşı taraf yazmadan)',
      (tester) async {
        final bridge = await pump(tester, [
          _msg('1', 'selam'),
        ], mode: ReplyMode.app);
        expect(find.textContaining('hazır açılır'), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'nasılsın');
        await tester.pump();
        await tester.tap(find.byTooltip('Gönder (basılı tutun: zamanla)'));
        await tester.pumpAndSettle();
        expect(bridge.sentViaApp, ['nasılsın']);
        expect(bridge.replies, isEmpty);
      },
    );

    testWidgets('yanıt servisi açıksa mesaj WhatsApp\'ta kendiliğinden gider', (
      tester,
    ) async {
      await pump(
        tester,
        [_msg('1', 'selam')],
        mode: ReplyMode.app,
        ownReplies: true,
      );
      expect(find.textContaining('OneChat\'ten çıkmadan'), findsOneWidget);
      expect(find.text('Otomatik gönder'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await pump(
        tester,
        [_msg('1', 'selam')],
        mode: ReplyMode.app,
        ownReplies: false,
      );
      expect(find.textContaining('hazır açılır'), findsOneWidget);
      expect(find.text('Otomatik gönder'), findsOneWidget);
    });

    testWidgets('web servisinde yazma alanı yerine servis sayfası', (
      tester,
    ) async {
      await pump(tester, [_msg('1', 'selam')], mode: ReplyMode.web);
      expect(find.byType(TextField), findsNothing);
      expect(find.textContaining('sayfasında yanıtla'), findsOneWidget);
    });
  });

  group('birleşik bildirimler', () {
    testWidgets('gelen kutusundaki öneriden açılır', (tester) async {
      final bridge = _FakeBridge();
      await tester.pumpWidget(MaterialApp(home: InboxScreen(bridge: bridge)));
      await tester.pumpAndSettle();
      expect(find.text('Bildirimleri birleştir'), findsOneWidget);
      await tester.tap(find.text('Aç'));
      await tester.pumpAndSettle();
      expect(bridge.permissionRequests, 1);
      expect(bridge.updates.single.unifiedNotifications, isTrue);
      expect(find.text('Bildirimleri birleştir'), findsNothing);
    });

    testWidgets('açıksa öneri gösterilmez', (tester) async {
      final bridge = _FakeBridge(unified: true);
      await tester.pumpWidget(MaterialApp(home: InboxScreen(bridge: bridge)));
      await tester.pumpAndSettle();
      expect(find.text('Bildirimleri birleştir'), findsNothing);
    });

    testWidgets('ayarlardaki anahtar izin ister ve kaydeder', (tester) async {
      final bridge = _FakeBridge();
      await tester.pumpWidget(
        MaterialApp(home: SettingsScreen(bridge: bridge)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bildirimler'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(SwitchListTile, 'Birleşik bildirimler'),
      );
      await tester.pumpAndSettle();
      expect(bridge.permissionRequests, 1);
      expect(bridge.updates.single.unifiedNotifications, isTrue);
    });
  });
}
