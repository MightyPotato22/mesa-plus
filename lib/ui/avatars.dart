import 'dart:io';

import 'package:flutter/material.dart';

import '../core/apps.dart';
import 'service_mark.dart';

class AppIcon extends StatelessWidget {
  const AppIcon({
    super.key,
    required this.packageName,
    this.size = 20,
    this.color,
    this.name,
  });
  final String packageName;
  final double size;
  final Color? color;
  final String? name;

  @override
  Widget build(BuildContext context) => ServiceMark(
    name: name ?? MessagingApp.of(packageName).name,
    packageName: packageName,
    size: size,
    color: color,
  );
}

class ConversationAvatar extends StatelessWidget {
  const ConversationAvatar({
    super.key,
    required this.title,
    required this.packageName,
    this.avatarPath,
    this.size = 48,
    this.showAppBadge = true,
  });

  final String title;
  final String packageName;
  final String? avatarPath;
  final double size;
  final bool showAppBadge;

  @override
  Widget build(BuildContext context) {
    final initials = InitialsAvatar(title: title, size: size);
    final badge = size * 0.36;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ClipOval(
            child: switch (avatarPath) {
              final path? => Image.file(
                File(path),
                width: size,
                height: size,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                // Listede ekrandaki boyutta çözülür (kaydırma akıcı kalsın).
                cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                    .round(),
                errorBuilder: (_, _, _) => initials,
              ),
              null => initials,
            },
          ),
          if (showAppBadge)
            PositionedDirectional(
              end: -4,
              bottom: -4,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  shape: BoxShape.circle,
                ),
                child: AppIcon(packageName: packageName, size: badge),
              ),
            ),
        ],
      ),
    );
  }
}

/// Fotoğrafı olmayan kişiler için iki harfli avatar.
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({super.key, required this.title, required this.size});

  final String title;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: scheme.surfaceContainerHigh,
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: .65)),
      ),
      child: Text(
        initialsOf(title),
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          color: scheme.onSurface,
          fontSize: size * .355,
          fontWeight: FontWeight.w500,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

/// "Ali Veli" → "AV", "aile" → "A", "😀 Grup" → "😀G", boş → "?".
String initialsOf(String title) {
  final words = title
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return '?';
  final first = words.first.characters.first;
  final second = words.length > 1 ? words[1].characters.first : '';
  return (first + second).toUpperCase();
}
