import 'dart:async';

import 'package:flutter/material.dart';

import '../core/bridge.dart';
import '../core/presence.dart';
import '../core/web_services.dart';
import '../ui/avatars.dart';
import 'inbox_screen.dart';

/// Alt ekranlar gerektiğinde açılır. Filtre ve kaydırma gelen kutusunda kalır.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.bridge, required this.web});

  final CoreBridge bridge;
  final WebBridge web;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// Servisler menüsündeki okunmamış sayısı.
  int _webUnread = 0;
  StreamSubscription<void>? _webChanges;

  @override
  void initState() {
    super.initState();
    _webChanges = widget.web.changes.listen((_) => _loadWebUnread());
    PresenceHub.instance.attach(widget.bridge);
    _loadWebUnread();
    _loadApps();
  }

  @override
  void dispose() {
    _webChanges?.cancel();
    super.dispose();
  }

  // Özel kaynak adları, Servisler ekranı açılmadan da görünsün.
  Future<void> _loadApps() async {
    await widget.web.apps();
    if (mounted) setState(() {});
  }

  Future<void> _loadWebUnread() async {
    final services = await widget.web.services();
    if (!mounted) return;
    // Sohbetler'deki web sohbetlerinin rozetleri de güncel simgeyi göstersin.
    for (final s in services) {
      AppIcons.refreshIfChanged(s.packageName, s.iconVersion);
    }
    final total = services
        .where((s) => s.unread > 0)
        .fold<int>(0, (sum, s) => sum + s.unread);
    final dot = services.any((s) => s.unread == WebService.unreadDot);
    setState(() => _webUnread = total > 0 ? total : (dot ? -1 : 0));
  }

  @override
  Widget build(BuildContext context) => InboxScreen(
    bridge: widget.bridge,
    web: widget.web,
    webUnread: _webUnread,
  );
}
