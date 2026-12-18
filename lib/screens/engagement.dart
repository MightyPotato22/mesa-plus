import 'package:mesaj_merkezi/l10n/l10n.dart';
import 'package:flutter/material.dart';

import '../core/apps.dart';
import '../core/bridge.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../ui/avatars.dart';

/// Keep waiting actions close to the strip that opened them.
Future<T?> showWaitingPanel<T>(
  BuildContext context, {
  required bool bottom,
  required WidgetBuilder builder,
}) {
  if (bottom) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      builder: builder,
    );
  }
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (context, animation, secondaryAnimation) => SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Material(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: const BorderRadius.vertical(
            bottom: Radius.circular(28),
          ),
          clipBehavior: Clip.antiAlias,
          child: builder(context),
        ),
      ),
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) =>
        SlideTransition(
          position: Tween(
            begin: const Offset(0, -0.08),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
          child: FadeTransition(opacity: animation, child: child),
        ),
  );
}

/// "Sonra" seçici: 1 saat, 3 saat, bu akşam, yarın sabah ya da özel zaman.
/// Sonra hatırlat ve planlı mesaj aynı seçiciyi kullanır.
Future<DateTime?> pickLaterTime(
  BuildContext context, {
  required String title,
  DateTime? now,
  bool? anchorBottom,
}) async {
  final at = now ?? DateTime.now();
  final today = DateTime(at.year, at.month, at.day);
  final evening = today.add(const Duration(hours: 20));
  final tomorrowMorning = today.add(const Duration(days: 1, hours: 9));
  final options = <(IconData, String, DateTime)>[
    (
      Icons.timer_outlined,
      tr('1 saat sonra'),
      at.add(const Duration(hours: 1)),
    ),
    (
      Icons.more_time_rounded,
      tr('3 saat sonra'),
      at.add(const Duration(hours: 3)),
    ),
    if (evening.isAfter(at.add(const Duration(minutes: 30))))
      (Icons.nights_stay_outlined, tr('Bu akşam'), evening),
    (Icons.wb_sunny_outlined, tr('Yarın sabah'), tomorrowMorning),
  ];
  Widget buildChoices(BuildContext context) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        for (final (icon, label, time) in options)
          ListTile(
            leading: Icon(icon),
            title: Text(label),
            trailing: Text(
              formatWhen(time, at),
              style: TextStyle(color: Theme.of(context).colorScheme.outline),
            ),
            onTap: () => Navigator.of(context).pop(time),
          ),
        ListTile(
          leading: const Icon(Icons.edit_calendar_outlined),
          title: Text(tr('Tarih ve saat seç')),
          onTap: () => Navigator.of(context).pop('custom'),
        ),
      ],
    ),
  );
  final choice = anchorBottom == null
      ? await showModalBottomSheet<Object>(
          context: context,
          builder: buildChoices,
        )
      : await showWaitingPanel<Object>(
          context,
          bottom: anchorBottom,
          builder: buildChoices,
        );
  if (choice is DateTime) return choice;
  if (choice != 'custom' || !context.mounted) return null;
  final date = await showDatePicker(
    context: context,
    firstDate: today,
    lastDate: today.add(const Duration(days: 365)),
    initialDate: today,
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(at.add(const Duration(hours: 1))),
  );
  if (time == null) return null;
  final picked = DateTime(
    date.year,
    date.month,
    date.day,
    time.hour,
    time.minute,
  );
  return picked.isAfter(at) ? picked : null;
}

/// Sohbetler'in üstünde: size yazıp yanıt bekleyenler ve ne kadardır beklediği.
class WaitingStrip extends StatelessWidget {
  const WaitingStrip({
    super.key,
    required this.people,
    required this.onOpen,
    required this.onLongPress,
    this.onManage,
  });

  final List<WaitingPerson> people;
  final ValueChanged<WaitingPerson> onOpen;
  final ValueChanged<WaitingPerson> onLongPress;
  final VoidCallback? onManage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final scheme = theme.colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tr('Yanıt bekliyor · {count}', {'count': people.length}),
                  style: theme.textTheme.titleSmall!.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (onManage != null)
                IconButton(
                  key: const ValueKey('manage-waiting'),
                  tooltip: tr('Bekleyenleri yönet'),
                  onPressed: onManage,
                  icon: const Icon(Icons.more_horiz_rounded),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 12 + scaler.scale(40),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: people.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final p = people[i];
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => onOpen(p),
                onLongPress: () => onLongPress(p),
                child: SizedBox(
                  width: 48 + scaler.scale(64),
                  child: Row(
                    children: [
                      ConversationAvatar(
                        title: p.title,
                        packageName: p.packageName,
                        avatarPath: p.avatarPath,
                        size: 36,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.title.split(' ').first,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              semanticsLabel: p.title,
                              style: theme.textTheme.labelLarge,
                            ),
                            Text(
                              formatWaiting(p.lastTime, now),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium!.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        const Divider(height: 1, thickness: 1, indent: 20, endIndent: 20),
        const SizedBox(height: 4),
      ],
    );
  }
}

/// Ertelenmiş sohbetler: ne zaman hatırlatılacağı, hemen geri getirme.
Future<void> showSnoozedSheet(
  BuildContext context,
  CoreBridge bridge,
  List<SnoozedConversation> snoozed,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(
            tr('Ertelenen sohbetler'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        for (final s in snoozed)
          ListTile(
            leading: AppIcon(packageName: s.packageName, size: 32),
            title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              '⏰ ${formatWhen(s.until, DateTime.now())} · '
              '${MessagingApp.of(s.packageName).name}',
            ),
            trailing: TextButton(
              onPressed: () async {
                await bridge.unsnooze(s.key);
                if (context.mounted) Navigator.of(context).pop();
              },
              child: Text(tr('Şimdi göster')),
            ),
          ),
      ],
    ),
  ),
);
