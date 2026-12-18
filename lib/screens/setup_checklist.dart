import 'package:mesaj_merkezi/l10n/l10n.dart';
import 'package:flutter/material.dart';

import '../core/apps.dart';
import '../core/bridge.dart';
import '../core/models.dart';
import '../core/settings.dart';
import '../core/telegram.dart';
import 'telegram_screen.dart';

/// Uygulamanın (ve aynı adı taşıyan eşinin, ör. WhatsApp Business) kendi
/// bildirimi çubukta kalsın: yanıtlar uygulama yeniden başlasa da kaynak
/// uygulamaya geçmeden gider.
Future<void> keepSourceFor(CoreBridge bridge, String packageName) async {
  final settings = await bridge.settings();
  final packages =
      MessagingApp.packagesByName[MessagingApp.of(packageName).name] ??
      [packageName];
  await bridge.updateSettings(
    settings.copyWith(
      keepSourcePackages: {...settings.keepSourcePackages, ...packages},
    ),
  );
}

class _Step {
  const _Step({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.action,
    required this.done,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String action;
  final bool done;
  final Future<void> Function() onTap;
}

/// Gelen kutusunun üstünde "Kurulumu tamamla": mesajların eksiksiz ve
/// gecikmesiz gelmesi için gereken ayarlar, ilerlemesiyle. Her adım tek
/// dokunuş; hepsi tamamlanınca kart kaybolur. Sistemin bize söylemediği
/// adımlar (Xiaomi otomatik başlatma, son uygulamalarda kilit) elle onaylanır.
class SetupChecklist extends StatefulWidget {
  const SetupChecklist({
    super.key,
    required this.bridge,
    required this.prefs,
    required this.health,
    required this.settings,
    required this.usesWhatsApp,
    required this.onChanged,
    this.telegram,
  });

  final CoreBridge bridge;
  final LocalPrefs prefs;
  final SystemHealth health;
  final AppSettings settings;

  /// Gelen kutusunda WhatsApp sohbeti var mı (doğrudan yanıt adımı için).
  final bool usesWhatsApp;
  final TelegramStatus? telegram;

  /// Bir adım değişti: gelen kutusu durumu yeniden okusun.
  final VoidCallback onChanged;

  List<_Step> get _steps => [
    _Step(
      icon: Icons.notifications_active_outlined,
      title: tr('Birleşik bildirimler'),
      subtitle: tr('Tüm mesajlar tek tip, buradan yanıtlanabilen bildirimle'),
      action: tr('Aç'),
      done: settings.unifiedNotifications,
      onTap: () async {
        await bridge.requestNotificationPermission();
        await bridge.updateSettings(
          (await bridge.settings()).copyWith(unifiedNotifications: true),
        );
      },
    ),
    _Step(
      icon: Icons.notifications_outlined,
      title: tr('Bildirim izni'),
      subtitle: tr('Kapalıysa yeni mesajları fark etmezsiniz'),
      action: tr('Aç'),
      done: health.notificationsAllowed,
      onTap: () async {
        await bridge.requestNotificationPermission();
        await bridge.openNotificationSettings();
      },
    ),
    _Step(
      icon: Icons.battery_full_outlined,
      title: tr('Pil kısıtlamasını kaldır'),
      subtitle: tr('Arka planda kapatılmasın, mesajlar gecikmesin'),
      action: tr('Kaldır'),
      done: health.batteryUnrestricted,
      onTap: bridge.openBatterySettings,
    ),
    if (health.xiaomi) ...[
      _Step(
        icon: Icons.rocket_launch_outlined,
        title: tr('Otomatik başlatma'),
        subtitle: tr('Telefon yeniden açılınca da çalışsın'),
        action: tr('Aç'),
        done: prefs.autostartConfirmed,
        onTap: () async {
          await bridge.openAutostartSettings();
          await prefs.confirmAutostart();
        },
      ),
      _Step(
        icon: Icons.lock_outline_rounded,
        title: tr('Son uygulamalarda kilitle'),
        subtitle: tr(
          'Son uygulamalarda karta basılı tutup kilide dokunun; kilitsizken kaydırınca kapanıyor',
        ),
        action: tr('Yaptım'),
        done: prefs.recentsLockConfirmed,
        onTap: prefs.confirmRecentsLock,
      ),
    ],
    if (usesWhatsApp && settings.unifiedNotifications)
      _Step(
        icon: Icons.send_outlined,
        title: tr('WhatsApp\'a geçmeden yanıt'),
        subtitle: tr('Uygulama yeniden başlasa da yanıtlar doğrudan gitsin'),
        action: tr('Aç'),
        done: settings.keepSourcePackages.contains('com.whatsapp'),
        onTap: () => keepSourceFor(bridge, 'com.whatsapp'),
      ),
  ];

  /// Kart gösterilmeli mi: eksik adım var ve kullanıcı ertelemedi.
  bool visible(DateTime now) {
    final snoozed = prefs.setupSnoozedUntil;
    if (snoozed != null && now.isBefore(snoozed)) return false;
    return _steps.any((s) => !s.done);
  }

  @override
  State<SetupChecklist> createState() => _SetupChecklistState();
}

class _SetupChecklistState extends State<SetupChecklist> {
  /// İlk açılışta yalnızca ilerlemeyi göster, sohbetleri aşağı itme.
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final steps = w._steps;
    final done = steps.where((s) => s.done).length;
    if (done == steps.length) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pending = steps.where((s) => !s.done).toList();
    final telegram = w.telegram;
    final telegramPending =
        telegram != null &&
        telegram.configured &&
        telegram.state != TelegramState.ready;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Column(
        children: [
          Semantics(
            expanded: _expanded,
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _expanded = !_expanded),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      ExcludeSemantics(
                        child: SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            value: done / steps.length,
                            strokeWidth: 2.5,
                            strokeCap: StrokeCap.round,
                            backgroundColor: scheme.outlineVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          tr('Kurulumu tamamla · {done}/{count}', {
                            'done': done,
                            'count': steps.length,
                          }),
                          style: theme.textTheme.labelLarge,
                        ),
                      ),
                      Icon(
                        _expanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_expanded)
            Material(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
              child: Column(
                children: [
                  for (final step in pending)
                    _action(
                      context,
                      step.icon,
                      step.title,
                      step.subtitle,
                      step.action,
                      step.onTap,
                    ),
                  if (telegramPending)
                    _action(
                      context,
                      Icons.send_outlined,
                      tr("Telegram'ı bağla · isteğe bağlı"),
                      tr('Sessiz gruplar ve geçmiş de gelsin'),
                      tr('Bağla'),
                      () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => TelegramScreen(bridge: w.bridge),
                          ),
                        );
                      },
                    ),
                  TextButton(
                    onPressed: () async {
                      await w.prefs.snoozeSetup(
                        DateTime.now().add(const Duration(days: 3)),
                      );
                      if (mounted) w.onChanged();
                    },
                    child: Text(tr('Sonra')),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _action(
    BuildContext context,
    IconData icon,
    String title,
    String subtitle,
    String action,
    Future<void> Function() onTap,
  ) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: theme.textTheme.bodyMedium!.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton.tonal(
                  onPressed: () async {
                    await onTap();
                    if (mounted) widget.onChanged();
                  },
                  child: Text(action),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
