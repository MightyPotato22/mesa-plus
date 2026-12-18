import 'package:flutter/material.dart';

import '../core/apps.dart';
import '../l10n/l10n.dart';
import 'avatars.dart';

/// The destination stays beside the action even when Send changes to Record.
/// The service and action have independent hit areas. Only a short tap on
/// Send can dispatch a message.
class ComposerActions extends StatelessWidget {
  const ComposerActions({
    super.key,
    required this.packageName,
    required this.action,
    this.onPick,
    this.routeTitle,
  });

  final String packageName;
  final Widget action;
  final VoidCallback? onPick;
  final String? routeTitle;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final label = routeTitle ?? MessagingApp.of(packageName).name;
    return Material(
      color: colors.surfaceContainerHigh,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: "${tr('Yanıt:')} $label",
            child: InkWell(
              key: const ValueKey('composer-service'),
              onTap: onPick,
              child: SizedBox(
                width: 42,
                height: 48,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 4),
                    child: ExcludeSemantics(
                      child: AppIcon(
                        packageName: packageName,
                        size: 20,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          ColoredBox(
            color: colors.outlineVariant,
            child: const SizedBox(width: 1, height: 18),
          ),
          action,
        ],
      ),
    );
  }
}

/// Manual tooltip triggering avoids showing a second popup over the sheet.
class SendAction extends StatelessWidget {
  const SendAction({
    super.key,
    required this.tooltip,
    this.onSend,
    this.onHold,
  });
  final String tooltip;
  final VoidCallback? onSend;
  final VoidCallback? onHold;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      triggerMode: TooltipTriggerMode.manual,
      child: InkWell(
        key: const ValueKey('composer-send'),
        onTap: onSend,
        onLongPress: onHold,
        child: SizedBox.square(
          dimension: 48,
          child: Icon(
            Icons.send_outlined,
            size: 23,
            color: onSend == null ? colors.outline : colors.onSurface,
          ),
        ),
      ),
    );
  }
}
