import 'merge_chats_screen.dart';
import 'package:mesaj_merkezi/l10n/l10n.dart';
import 'package:flutter/material.dart';

import 'engagement.dart';
import '../ui/bidi.dart';
import '../l10n/stored_labels.dart';
import '../core/presence.dart';
import '../ui/theme.dart';
import '../core/apps.dart';
import '../core/bridge.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/people.dart';
import '../ui/avatars.dart';
import '../ui/text_dialog.dart';

/// Gelen kutusu ve arşivde bir sohbet satırı.
class ConversationTile extends StatelessWidget {
  const ConversationTile({
    super.key,
    required this.conversation,
    required this.onTap,
    required this.onLongPress,
    this.members = const [],
  });

  final Conversation conversation;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  /// Kişi satırı: kişinin sohbetleri (uygulama simgeleri ve "yazıyor…" için).
  final List<Conversation> members;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final unread = conversation.unread > 0;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(
          children: [
            ConversationAvatar(
              title: conversation.title,
              packageName: conversation.packageName,
              avatarPath: conversation.avatarPath,
              showAppBadge: members.length < 2,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                conversation.title,
                                textDirection: textDirectionOf(
                                  conversation.title,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: unread
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                            // Kişi: hangi uygulamalarda yazışıldığı.
                            if (members.length > 1)
                              for (final pkg
                                  in <String>{
                                    for (final m in members) m.packageName,
                                  }.take(
                                    MediaQuery.sizeOf(context).width < 360
                                        ? 2
                                        : 4,
                                  ))
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    start: 4,
                                  ),
                                  child: AppIcon(packageName: pkg, size: 15),
                                ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatListTime(conversation.lastTime, DateTime.now()),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: unread ? scheme.primary : scheme.outline,
                          fontWeight: unread ? FontWeight.w600 : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        // Telegram'da karşı taraf yazarken son mesaj yerine "yazıyor…".
                        child:
                            ValueListenableBuilder<Map<String, PresenceState>>(
                              valueListenable: PresenceHub.instance,
                              builder: (context, presence, _) {
                                final typing =
                                    [
                                          if (members.isEmpty) conversation,
                                          ...members,
                                        ]
                                        .map((m) => presence[m.key]?.typing)
                                        .whereType<String>()
                                        .firstOrNull;
                                return Text(
                                  typing ??
                                      localizeStored(conversation.lastText),
                                  textDirection: typing != null
                                      ? null
                                      : textDirectionOf(conversation.lastText),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: typing != null
                                        ? AppTheme.online
                                        : unread
                                        ? scheme.onSurface
                                        : scheme.onSurfaceVariant,
                                    fontWeight: typing != null
                                        ? FontWeight.w600
                                        : null,
                                  ),
                                );
                              },
                            ),
                      ),
                      if (conversation.reminded)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 6),
                          child: Icon(
                            Icons.alarm_rounded,
                            size: 16,
                            color: scheme.primary,
                            semanticLabel: tr('Hatırlatma'),
                          ),
                        ),
                      if (conversation.pinned)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 6),
                          child: Icon(
                            Icons.push_pin,
                            size: 16,
                            color: scheme.outline,
                            semanticLabel: tr('Sabitlendi'),
                          ),
                        ),
                      if (conversation.important)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 6),
                          child: Icon(
                            Icons.star_rounded,
                            size: 18,
                            color: Colors.amber.shade700,
                            semanticLabel: tr('Önemli'),
                          ),
                        ),
                      if (unread)
                        Container(
                          margin: const EdgeInsetsDirectional.only(start: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 22,
                            minHeight: 20,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primary,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Text(
                            conversation.unread > 99
                                ? '99+'
                                : '${conversation.unread}',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _ConversationAction {
  snooze,
  pin,
  archive,
  merge,
  unmerge,
  openInApp,
  delete,
}

/// Uzun basınca açılan işlem menüsü. Sohbette değişiklik yapıldıysa true.
Future<bool> showConversationActions(
  BuildContext context,
  CoreBridge bridge,
  Conversation c,
) async {
  final app = MessagingApp.of(c.packageName);
  final action = await showModalBottomSheet<_ConversationAction>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // Küçük ekranda eylemler sığmazsa kaydırılır.
    builder: (context) => SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: ConversationAvatar(
              title: c.title,
              packageName: c.packageName,
              avatarPath: c.avatarPath,
              size: 40,
            ),
            title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(app.name),
          ),
          const Divider(height: 8),
          ListTile(
            leading: Icon(c.pinned ? Icons.push_pin_outlined : Icons.push_pin),
            title: Text(c.pinned ? tr('Sabitlemeyi kaldır') : tr('Sabitle')),
            onTap: () => Navigator.of(context).pop(_ConversationAction.pin),
          ),
          ListTile(
            leading: const Icon(Icons.alarm_rounded),
            title: Text(tr('Sonra hatırlat')),
            onTap: () => Navigator.of(context).pop(_ConversationAction.snooze),
          ),
          ListTile(
            leading: Icon(
              c.archived ? Icons.unarchive_outlined : Icons.archive_outlined,
            ),
            title: Text(c.archived ? tr('Arşivden çıkar') : tr('Arşivle')),
            onTap: () => Navigator.of(context).pop(_ConversationAction.archive),
          ),
          if (!c.isGroup && !c.archived)
            ListTile(
              leading: const Icon(Icons.people_alt_outlined),
              title: Text(tr('Sohbetleri birleştir')),
              subtitle: Text(
                tr('Aynı kişinin başka uygulamadaki sohbetiyle tek yerde'),
              ),
              onTap: () => Navigator.of(context).pop(_ConversationAction.merge),
            ),
          if (c.personId != null)
            ListTile(
              leading: const Icon(Icons.call_split_rounded),
              title: Text(
                tr('{name} kişisinden ayır', {
                  'name': c.personName ?? tr('Kişi'),
                }),
              ),
              onTap: () =>
                  Navigator.of(context).pop(_ConversationAction.unmerge),
            ),
          ListTile(
            leading: const Icon(Icons.open_in_new),
            title: Text(tr('{name} uygulamasında aç', {'name': app.name})),
            onTap: () =>
                Navigator.of(context).pop(_ConversationAction.openInApp),
          ),
          ListTile(
            leading: Icon(
              Icons.delete_outline,
              color: Theme.of(context).colorScheme.error,
            ),
            title: Text(
              tr('Sil'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            onTap: () => Navigator.of(context).pop(_ConversationAction.delete),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted) return false;
  switch (action) {
    case null:
      return false;
    case _ConversationAction.pin:
      await bridge.setPinned(c.key, !c.pinned);
      return true;
    case _ConversationAction.archive:
      await bridge.setArchived(c.key, !c.archived);
      return true;
    case _ConversationAction.snooze:
      final at = await pickLaterTime(
        context,
        title: tr('Ne zaman hatırlatılsın?'),
      );
      if (at == null) return false;
      await bridge.snooze(c.key, at);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('⏰ {when} hatırlatılacak', {
                'when': formatWhen(at, DateTime.now()),
              }),
            ),
          ),
        );
      }
      return true;
    case _ConversationAction.merge:
      return await showMergeChats(context, bridge, anchor: c) != null;
    case _ConversationAction.unmerge:
      await bridge.unmergePerson(c.key);
      return true;
    case _ConversationAction.openInApp:
      await bridge.openInSourceApp(c);
      return false;
    case _ConversationAction.delete:
      return _confirmDelete(context, bridge, c);
  }
}

Future<bool> _confirmDelete(
  BuildContext context,
  CoreBridge bridge,
  Conversation c,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('"{title}" silinsin mi?', {'title': c.title})),
      content: Text(
        tr(
          'Sohbet ve mesajları yalnızca OneChat\'ten silinir; {name} uygulamasındaki sohbete dokunulmaz.',
          {'name': MessagingApp.of(c.packageName).name},
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(tr('Vazgeç')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(tr('Sil')),
        ),
      ],
    ),
  );
  if (!(confirmed ?? false)) return false;
  await bridge.deleteConversation(c.key);
  return true;
}

enum _PersonAction { merge, rename, pin, snooze, archive }

/// Kişi satırına uzun basınca: ad, sabitleme, hatırlatma, arşiv ve
/// sohbetleri ayırma. Değişiklik yapıldıysa true.
Future<bool> showPersonActions(
  BuildContext context,
  CoreBridge bridge,
  InboxEntry person,
) async {
  final summary = person.summary;
  final name = summary.title;
  final result = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: ConversationAvatar(
              title: name,
              packageName: summary.packageName,
              avatarPath: summary.avatarPath,
              size: 40,
            ),
            title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              person.packages.map((p) => MessagingApp.of(p).name).join(' · '),
            ),
          ),
          const Divider(height: 8),
          ListTile(
            leading: const Icon(Icons.people_alt_outlined),
            title: Text(tr('Sohbetleri birleştir')),
            onTap: () => Navigator.of(context).pop(_PersonAction.merge),
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: Text(tr('Adını değiştir')),
            onTap: () => Navigator.of(context).pop(_PersonAction.rename),
          ),
          ListTile(
            leading: Icon(
              summary.pinned ? Icons.push_pin_outlined : Icons.push_pin,
            ),
            title: Text(
              summary.pinned ? tr('Sabitlemeyi kaldır') : tr('Sabitle'),
            ),
            onTap: () => Navigator.of(context).pop(_PersonAction.pin),
          ),
          ListTile(
            leading: const Icon(Icons.alarm_rounded),
            title: Text(tr('Sonra hatırlat')),
            onTap: () => Navigator.of(context).pop(_PersonAction.snooze),
          ),
          ListTile(
            leading: const Icon(Icons.archive_outlined),
            title: Text(tr('Arşivle')),
            onTap: () => Navigator.of(context).pop(_PersonAction.archive),
          ),
          const Divider(height: 8),
          for (final m in person.members)
            ListTile(
              leading: AppIcon(packageName: m.packageName, size: 24),
              title: Text(
                tr('{name} sohbetini ayır', {
                  'name': MessagingApp.of(m.packageName).name,
                }),
              ),
              subtitle: Text(
                m.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => Navigator.of(context).pop(m),
            ),
        ],
      ),
    ),
  );
  if (!context.mounted) return false;
  final keys = [for (final m in person.members) m.key];
  switch (result) {
    case Conversation member:
      await bridge.unmergePerson(member.key);
      return true;
    case _PersonAction.merge:
      return await showMergeChats(context, bridge, anchor: person.latest) !=
          null;
    case _PersonAction.rename:
      final id = person.personId;
      if (id == null) return false;
      final text = await showTextDialog(
        context,
        title: tr('Kişinin adı'),
        confirmLabel: tr('Kaydet'),
        initial: name,
      );
      if (text == null || text.isEmpty) return false;
      await bridge.renamePerson(id, text);
      return true;
    case _PersonAction.pin:
      for (final key in keys) {
        await bridge.setPinned(key, !summary.pinned);
      }
      return true;
    case _PersonAction.archive:
      for (final key in keys) {
        await bridge.setArchived(key, true);
      }
      return true;
    case _PersonAction.snooze:
      final at = await pickLaterTime(
        context,
        title: tr('Ne zaman hatırlatılsın?'),
      );
      if (at == null) return false;
      for (final key in keys) {
        await bridge.snooze(key, at);
      }
      return true;
    default:
      return false;
  }
}
