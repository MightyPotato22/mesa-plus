import 'package:flutter/material.dart';

import '../core/apps.dart';

/// Local, single-ink service marks. No bitmap decode or platform-channel
/// lookup while scrolling. Unknown services keep a legible monogram.
class ServiceMark extends StatelessWidget {
  const ServiceMark({
    super.key,
    required this.name,
    this.packageName,
    this.catalogId,
    this.size = 20,
    this.color,
  });

  final String name;
  final String? packageName;
  final String? catalogId;
  final double size;
  final Color? color;

  String get _id {
    final app = packageName == null ? null : MessagingApp.of(packageName!);
    return switch (packageName) {
      'com.whatsapp' => 'whatsapp',
      'com.whatsapp.w4b' => 'business',
      'org.telegram.messenger' ||
      'org.telegram.messenger.web' ||
      'org.thunderdog.challegram' => 'telegram',
      'ro.mercador' || 'web:olxro' => 'olxro',
      'onechat.calls' => 'calls',
      'com.google.android.apps.messaging' ||
      'com.samsung.android.messaging' ||
      'onechat.sms' => 'sms',
      'org.thoughtcrime.securesms' => 'signal',
      _ => catalogId ?? app?.iconId ?? name.toLowerCase(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final ink = color ?? Theme.of(context).colorScheme.onSurface;
    final id = _id;
    final icon = switch (id) {
      'sms' => Icons.sms_outlined,
      'calls' => Icons.call_outlined,
      'web' => Icons.language_outlined,
      'line' || 'kakaotalk' => Icons.chat_bubble_outline,
      'viber' => Icons.phone_in_talk_outlined,
      _ => null,
    };
    final label = name.trim();
    final glyph = label.isEmpty ? '?' : label.characters.first.toUpperCase();
    return Semantics(
      image: true,
      label: name,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: icon != null
            ? Icon(icon, size: size, color: ink)
            : _MarkPainter.supported.contains(id)
            ? CustomPaint(
                key: ValueKey('mark-$id'),
                painter: _MarkPainter(id, ink),
              )
            : DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: ink,
                    width: (size * .07).clamp(1, 2),
                  ),
                  borderRadius: BorderRadius.circular(size * .28),
                ),
                child: Center(
                  child: Text(
                    glyph,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      color: ink,
                      fontWeight: FontWeight.w600,
                      fontSize: size * .60,
                      height: 1,
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// A common 24-unit grid, round joins and slightly heavier strokes at
/// timestamp sizes keep the same marks readable at 14 and 40 dp.
class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.id, this.ink);
  final String id;
  final Color ink;
  static const supported = {
    'instagram',
    'messenger',
    'whatsapp',
    'business',
    'telegram',
    'discord',
    'olxro',
    'olx',
    'olx.ro',
    'signal',
    'slack',
    'x',
    'linkedin',
    'tiktok',
    'teams',
    'reddit',
    'snapchat',
  };

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24);
    final pen = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width < 18 ? 2 : 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = ink;
    void stroke(Path path) => canvas.drawPath(path, pen);
    void line(double x, double y, double u, double v) =>
        canvas.drawLine(Offset(x, y), Offset(u, v), pen);
    void dot(double x, double y, [double radius = 1.2]) =>
        canvas.drawCircle(Offset(x, y), radius, fill);
    void ring(double x, double y, double radius) =>
        canvas.drawCircle(Offset(x, y), radius, pen);
    void box(double l, double t, double w, double h, double r) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(l, t, w, h),
            Radius.circular(r),
          ),
          pen,
        );
    switch (id) {
      case 'instagram':
        box(2.5, 2.5, 19, 19, 5.5);
        ring(12, 12, 4.4);
        dot(17.6, 6.6);
      case 'whatsapp':
      case 'business':
      case 'messenger':
        stroke(
          Path()
            ..moveTo(3, 21.5)
            ..lineTo(4.1, 16.9)
            ..cubicTo(-.3, 10.2, 4.1, 2.4, 12, 2.4)
            ..cubicTo(17.9, 2.4, 21.7, 6.4, 21.7, 11.7)
            ..cubicTo(21.7, 18.9, 14.1, 23.5, 7.6, 20.1)
            ..close(),
        );
        if (id == 'messenger') {
          stroke(
            Path()
              ..moveTo(6.7, 14)
              ..lineTo(10.6, 9.7)
              ..lineTo(13.9, 13)
              ..lineTo(17.5, 9.2),
          );
        } else if (id == 'business') {
          stroke(
            Path()
              ..moveTo(9.5, 7.4)
              ..lineTo(12.7, 7.4)
              ..cubicTo(16.1, 7.4, 16, 11.6, 12.7, 11.6)
              ..lineTo(9.5, 11.6)
              ..lineTo(13, 11.6)
              ..cubicTo(16.7, 11.6, 16.6, 16.1, 13, 16.1)
              ..lineTo(9.5, 16.1)
              ..close(),
          );
        } else {
          canvas.drawPath(
            Path()
              ..moveTo(7, 8)
              ..quadraticBezierTo(8, 6.2, 9.5, 7.3)
              ..lineTo(10.8, 10)
              ..lineTo(9.6, 11.3)
              ..quadraticBezierTo(11, 14, 13.2, 14.4)
              ..lineTo(14.5, 13)
              ..lineTo(17.2, 14.3)
              ..quadraticBezierTo(17.6, 17.4, 14, 17)
              ..cubicTo(10.2, 16.5, 5.6, 11.1, 7, 8)
              ..close(),
            fill,
          );
        }
      case 'telegram':
        stroke(
          Path()
            ..moveTo(2, 10.7)
            ..lineTo(21.5, 3.2)
            ..lineTo(18, 20.6)
            ..lineTo(9.5, 14)
            ..lineTo(15.7, 8.9)
            ..lineTo(7.7, 12.6)
            ..close(),
        );
        line(9.5, 14, 9.3, 18.5);
        line(9.3, 18.5, 12, 16);
      case 'discord':
        stroke(
          Path()
            ..moveTo(8, 5.6)
            ..quadraticBezierTo(6.2, 5.8, 4.6, 6.6)
            ..quadraticBezierTo(1.7, 11, 1.9, 16.7)
            ..lineTo(7, 19.1)
            ..lineTo(8.5, 17)
            ..quadraticBezierTo(12, 18, 15.5, 17)
            ..lineTo(17, 19.1)
            ..lineTo(22.1, 16.7)
            ..quadraticBezierTo(22.3, 11, 19.4, 6.6)
            ..quadraticBezierTo(17.8, 5.8, 16, 5.6)
            ..lineTo(15.2, 7)
            ..quadraticBezierTo(12, 6.4, 8.8, 7)
            ..close(),
        );
        dot(8.6, 12.4, 1.6);
        dot(15.4, 12.4, 1.6);
      case 'olxro':
      case 'olx.ro':
      case 'olx':
        ring(5.5, 12, 4.1);
        line(12, 5, 12, 19);
        line(15.9, 8, 22, 16);
        line(15.9, 16, 22, 8);
      case 'signal':
        ring(12, 12, 7.2);
        for (var i = 0; i < 16; i++) {
          canvas.drawArc(
            const Rect.fromLTWH(1.6, 1.6, 20.8, 20.8),
            i * .3927,
            .115,
            false,
            pen,
          );
        }
      case 'slack':
        for (var i = 0; i < 4; i++) {
          box(2, 7.4, 8.6, 3.3, 1.65);
          dot(9, 4, 1.6);
          canvas.translate(24, 0);
          canvas.rotate(1.57079632679);
        }
      case 'x':
        stroke(
          Path()
            ..moveTo(3, 3)
            ..lineTo(8, 3)
            ..lineTo(21, 21)
            ..lineTo(16, 21)
            ..close(),
        );
        line(3, 21, 10.4, 13.3);
        line(13.8, 10, 20.6, 3);
      case 'linkedin':
        box(2.5, 2.5, 19, 19, 3.6);
        dot(7.4, 7.3);
        line(7.4, 10.8, 7.4, 17);
        line(11.4, 10.8, 11.4, 17);
        stroke(
          Path()
            ..moveTo(11.4, 13.6)
            ..cubicTo(11.4, 9.5, 17, 9.3, 17, 13.4)
            ..lineTo(17, 17),
        );
      case 'tiktok':
        stroke(
          Path()
            ..moveTo(12.1, 3)
            ..lineTo(15.4, 3)
            ..quadraticBezierTo(16, 7, 20.2, 7.4)
            ..lineTo(20.2, 10.3)
            ..quadraticBezierTo(17.3, 10.3, 15.4, 8.8)
            ..lineTo(15.4, 15.9)
            ..cubicTo(15.4, 23.5, 4, 23.4, 4, 15.9)
            ..quadraticBezierTo(4, 10.6, 9.5, 10.1)
            ..lineTo(9.5, 13.5)
            ..cubicTo(6, 13.7, 6.5, 18.5, 9.7, 18.5)
            ..quadraticBezierTo(12.1, 18.5, 12.1, 15.9)
            ..close(),
        );
      case 'teams':
        box(2, 8, 12, 12, 2);
        line(5, 11.5, 11, 11.5);
        line(8, 11.5, 8, 17);
        ring(15, 5, 2.8);
        dot(20.4, 7, 1.6);
        stroke(
          Path()
            ..moveTo(14, 11)
            ..lineTo(21.6, 11)
            ..lineTo(21.6, 15)
            ..quadraticBezierTo(21.6, 21, 14, 19),
        );
      case 'reddit':
        canvas.drawOval(const Rect.fromLTWH(2, 8, 20, 13), pen);
        dot(8, 13);
        dot(16, 13);
        stroke(
          Path()
            ..moveTo(9, 16.6)
            ..quadraticBezierTo(12, 18, 15, 16.6),
        );
        stroke(
          Path()
            ..moveTo(12, 8)
            ..lineTo(13.5, 3)
            ..lineTo(17, 4),
        );
        ring(19, 4.5, 1.7);
      case 'snapchat':
        stroke(
          Path()
            ..moveTo(12, 2.5)
            ..quadraticBezierTo(5.7, 2.5, 6.1, 10.4)
            ..lineTo(3.2, 10.2)
            ..lineTo(5.8, 12.6)
            ..quadraticBezierTo(5, 16, 2, 17)
            ..lineTo(6, 18.1)
            ..lineTo(6, 19.8)
            ..quadraticBezierTo(9, 19.1, 12, 21.6)
            ..quadraticBezierTo(15, 19.1, 18, 19.8)
            ..lineTo(18, 18.1)
            ..lineTo(22, 17)
            ..quadraticBezierTo(19, 16, 18.2, 12.6)
            ..lineTo(20.8, 10.2)
            ..lineTo(17.9, 10.4)
            ..quadraticBezierTo(18.3, 2.5, 12, 2.5)
            ..close(),
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) => id != old.id || ink != old.ink;
}
