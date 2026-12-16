import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/bridge.dart';
import '../core/web_services.dart';
import '../l10n/l10n.dart';
import '../ui/large_title.dart';

Future<void> openNotificationSources(BuildContext context, WebBridge bridge) =>
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => NotificationSourcesScreen(bridge: bridge),
      ),
    );

class NotificationSourcesScreen extends StatefulWidget {
  const NotificationSourcesScreen({super.key, required this.bridge});
  final WebBridge bridge;

  @override
  State<NotificationSourcesScreen> createState() => _NotificationSourcesState();
}

class _NotificationSourcesState extends State<NotificationSourcesScreen>
    with WidgetsBindingObserver {
  List<NotificationSource>? _items;
  bool _failed = false;
  bool _saving = false;
  bool _needsAccess = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _checkAccess();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkAccess();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _checkAccess() async {
    try {
      final status = await CoreBridge().listenerStatus();
      if (mounted) setState(() => _needsAccess = !status.enabled);
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      final items = [...await widget.bridge.notificationSources()];
      items.sort(
        (a, b) => a.enabled == b.enabled
            ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
            : a.enabled
            ? -1
            : 1,
      );
      if (mounted) setState(() => _items = items);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _configure(NotificationSource item) async {
    final change = await showDialog<({String? mode, String? channel})>(
      context: context,
      builder: (_) => _SourceSettings(item: item),
    );
    if (!mounted || change == null) return;
    setState(() => _saving = true);
    try {
      final ok = await widget.bridge.setNotificationSource(
        item.packageName,
        change.mode,
        channel: change.channel,
      );
      if (!ok) throw StateError('setNotificationSource');
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Değişiklik kaydedilemedi.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _items
        ?.where(
          (item) =>
              item.name.toLowerCase().contains(_query) ||
              item.packageName.toLowerCase().contains(_query),
        )
        .toList();
    return Scaffold(
      appBar: largeTitleAppBar(context, title: tr('Uygulamalar')),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_needsAccess)
              TextButton.icon(
                onPressed: () => CoreBridge().openNotificationSettings(),
                icon: const Icon(Icons.notifications_off_outlined),
                label: Text(tr('Bildirim erişimini aç')),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 16),
              child: TextField(
                decoration: InputDecoration(
                  hintText: tr('Uygulama ara'),
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide.none,
                  ),
                ),
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
              ),
            ),
            if (_saving) const LinearProgressIndicator(),
            Expanded(
              child: _failed
                  ? Center(
                      child: TextButton.icon(
                        onPressed: _load,
                        icon: const Icon(Icons.refresh),
                        label: Text(tr('Yeniden dene')),
                      ),
                    )
                  : items == null
                  ? const Center(child: CircularProgressIndicator())
                  : items.isEmpty
                  ? Center(child: Text(tr('Sonuç bulunamadı.')))
                  : ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: items.length,
                      itemBuilder: (_, i) {
                        final item = items[i];
                        final first =
                            i == 0 || items[i - 1].enabled != item.enabled;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (first)
                              Padding(
                                padding: const EdgeInsetsDirectional.fromSTEB(
                                  22,
                                  10,
                                  20,
                                  6,
                                ),
                                child: Text(
                                  item.enabled
                                      ? tr('Etkin')
                                      : tr('Bu telefonda'),
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ),
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                              leading: CircleAvatar(
                                backgroundColor: item.enabled
                                    ? theme.colorScheme.primaryContainer
                                    : theme.colorScheme.surfaceContainerHigh,
                                foregroundColor: item.enabled
                                    ? theme.colorScheme.onPrimaryContainer
                                    : theme.colorScheme.onSurfaceVariant,
                                child: Text(
                                  item.name.characters.first.toUpperCase(),
                                ),
                              ),
                              title: Text(
                                item.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                item.installed
                                    ? item.packageName
                                    : tr('{name} telefonda kurulu değil.', {
                                        'name': item.name,
                                      }),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: Icon(
                                item.enabled
                                    ? Icons.check_circle_rounded
                                    : Icons.add_rounded,
                                color: item.enabled
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                              onTap: _saving ? null : () => _configure(item),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SourceSettings extends StatefulWidget {
  const _SourceSettings({required this.item});
  final NotificationSource item;

  @override
  State<_SourceSettings> createState() => _SourceSettingsState();
}

class _SourceSettingsState extends State<_SourceSettings> {
  late bool _plain = widget.item.mode == 'text';
  late String _channel = widget.item.channel ?? '';

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return AlertDialog(
      scrollable: true,
      title: Text(item.name),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(item.packageName, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 14),
          Text(
            tr(
              'Bildirim erişimiyle yalnızca yeni mesaj metinleri kaydedilir. Geçmiş aktarılmaz. Yanıtlar kaynak uygulamadan gönderilir. Kapatmak kayıtları silmez.',
            ),
          ),
          if (item.installed) ...[
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Diğer metin bildirimlerini de al')),
              subtitle: Text(tr('Hassas bilgiler içerebilir.')),
              value: _plain,
              onChanged: (value) => setState(() => _plain = value),
            ),
            TextFormField(
              initialValue: _channel,
              autocorrect: false,
              enableSuggestions: false,
              maxLength: 200,
              decoration: InputDecoration(
                labelText: tr('Kanal kimliği (isteğe bağlı)'),
                counterText: '',
              ),
              onChanged: (value) => _channel = value.trim(),
            ),
          ],
        ],
      ),
      actions: [
        if (item.enabled)
          TextButton(
            onPressed: () =>
                Navigator.pop(context, (mode: null, channel: null)),
            child: Text(tr('Devre dışı bırak')),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Vazgeç')),
        ),
        if (item.installed)
          FilledButton(
            onPressed: () => Navigator.pop(context, (
              mode: _plain ? 'text' : 'messages',
              channel: _channel.isEmpty ? null : _channel,
            )),
            child: Text(tr('Kaydet')),
          ),
      ],
    );
  }
}
