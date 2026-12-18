import 'package:flutter/material.dart';
import '../l10n/l10n.dart';

/// A successful Android reply action only hands a message to the source app.
/// Neither elapsed time nor opening this chat is a delivery or read receipt.
class MessageStatus extends StatelessWidget {
  const MessageStatus({
    super.key,
    required this.foreground,
    this.state,
    this.delivered = false,
    this.read = false,
    this.handoff = false,
  });

  final Color foreground;
  final String? state;
  final bool delivered, read, handoff;

  @override
  Widget build(BuildContext context) {
    final (icon, label) = switch (state) {
      'failed' => (Icons.error_outlined, tr('Gönderilemedi')),
      'pending' => (Icons.schedule_rounded, tr('Gönderiliyor')),
      _ when read => (Icons.done_all_rounded, tr('Görüldü')),
      _ when delivered => (Icons.done_all_rounded, tr('Teslim edildi')),
      _ when handoff => (Icons.done_rounded, tr('Uygulamaya aktarıldı')),
      _ => (Icons.done_rounded, tr('Gönderildi')),
    };
    final blue = read && icon == Icons.done_all_rounded;
    return Icon(
      icon,
      size: blue || delivered ? 18 : 15,
      color: blue ? const Color(0xff70deff) : foreground.withValues(alpha: .85),
      shadows: blue
          ? const [Shadow(color: Color(0xff032f69), blurRadius: 2)]
          : null,
      semanticLabel: label,
    );
  }
}
