import 'package:flutter/material.dart';
import '../core/bridge.dart';
import '../ui/composer_actions.dart';
import '../core/device_inbox.dart';
import '../l10n/l10n.dart';

/// Both device threads and cross-app chats use exactly the same dispatch,
/// default-SIM validation and confirmation flow.
class SmsComposer extends StatefulWidget {
  const SmsComposer({
    super.key,
    required this.api,
    required this.person,
    required this.input,
    required this.onBusy,
    required this.refresh,
    this.onPick,
  });
  final VoidCallback? onPick;
  final CoreBridge api;
  final DeviceRow person;
  final TextEditingController input;
  final ValueChanged<bool> onBusy;
  final Future<void> Function() refresh;
  @override
  State<SmsComposer> createState() => _SmsComposerState();
}

class _SmsComposerState extends State<SmsComposer> {
  bool busy = false;
  CoreBridge get api => widget.api;
  String get unavailable => tr('Erişim yok veya kayıt değişti.');
  void notice(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<bool> confirm(String heading, String detail, String yes) async {
    if (!mounted) return false;
    return await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(heading),
                content: SingleChildScrollView(child: Text(detail)),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(tr('Vazgeç')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(yes),
                  ),
                ],
              ),
            ) ==
            true &&
        mounted;
  }

  Future<bool> allow(String id) async {
    final status = deviceRow(await api.phone('status'));
    if (!mounted) return false;
    return status[id] == true ||
        await api.phone('access', {'section': id}) == true && mounted;
  }

  Future<void> run(bool external) async {
    if (busy) return;
    final onBusy = widget.onBusy;
    setState(() => busy = true);
    onBusy(true);
    try {
      await compose(widget.person, widget.input.text, external);
    } catch (_) {
      notice(unavailable);
    } finally {
      onBusy(false);
      if (mounted) {
        setState(() => busy = false);
        await widget.refresh();
      }
    }
  }

  Future<void> compose(DeviceRow person, String body, bool external) async {
    final args = {...person, 'body': body};
    if (external) {
      await api.phone('compose', args);
      return;
    }
    if (body.trim().isEmpty) return;
    final plan = deviceRow(await api.phone('smsPlan', {'body': body}));
    if ((plan['subscription'] as int) < 0 || (plan['parts'] as int) > 10) {
      if (await confirm(
        tr('Mesajlarda aç · MMS'),
        '${person["number"]}\n\n$body',
        tr('Devam'),
      )) {
        await api.phone('compose', args);
      }
      return;
    }
    if (!await confirm(
      tr('SMS gönder'),
      '${person["number"]}\n${plan["parts"]} × SMS · ${tr("Varsayılan SIM · Ücret uygulanabilir")}\n\n$body',
      tr('Gönder'),
    )) {
      return;
    }
    if (!await allow('send')) {
      if (await confirm(
        tr('Mesajlarda aç · MMS'),
        '${person["number"]}\n\n$body',
        tr('Devam'),
      )) {
        await api.phone('compose', args);
      }
      return;
    }
    Object? batch;
    try {
      batch = await api.phone('send', {
        ...args,
        'subscription': plan['subscription'],
      });
    } catch (_) {
      notice(tr('Durum bilinmiyor. Mesajları kontrol edin.'));
      return;
    }
    if (!mounted) return;
    if (widget.input.text == body) widget.input.clear();
    var result = 'pending';
    for (var i = 0; i < 6 && mounted && result == 'pending'; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      result = await api.phone('receipt', {'batch': batch}) as String;
    }
    if (result == 'sent') return;
    notice(switch (result) {
      'failed' => tr('Gönderilemedi.'),
      _ => tr('Durum bilinmiyor. Mesajları kontrol edin.'),
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 4, 8, 8),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.add_rounded, size: 29),
            tooltip: tr('Mesajlarda aç · MMS'),
            onPressed: busy ? null : () => run(true),
          ),
          Expanded(
            child: TextField(
              controller: widget.input,
              readOnly: busy,
              minLines: 1,
              maxLines: 4,
              maxLength: 1600,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: 'SMS/MMS',
                counterText: '',
                filled: true,
                fillColor: colors.surfaceContainerHigh,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(22),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(22),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          ComposerActions(
            packageName: smsPackage,
            onPick: busy ? null : widget.onPick,
            action: ValueListenableBuilder(
              valueListenable: widget.input,
              builder: (context, value, _) => SendAction(
                tooltip: widget.onPick == null
                    ? tr('Gönder')
                    : tr('Gönder (basılı tutun: seçenekler)'),
                onSend: busy || value.text.trim().isEmpty
                    ? null
                    : () => run(false),
                onHold: busy ? null : widget.onPick,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
