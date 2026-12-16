# OneChat 1.5.0 • Phone and SMS

This is a debug build for a spare Android phone. Keep the existing phone and messaging apps installed. Do not rely on OneChat as the default phone app on a daily driver. No calls, texts or carrier operations were performed during development.

## Getting started

1. Open **⋮ → Phone & SMS**. Contacts, Recents and SMS / MMS request separate permissions. You can use the keypad without importing any contacts. The default-phone control is the phone settings icon at the top. Leave the existing default selected for ordinary testing.
2. Open a one-to-one chat and tap the handset. In a merged conversation select the relevant app first. Pick a contact by name **and number** and confirm the link. Android contacts with multiple numbers have separate entries. Reopen the handset to see the saved shortcut and a timeline with calls, texts and that chat. **Unlink contact** removes the shortcut. It never edits the Android address book.
3. **Phone** shows the destination again. The standard path opens your current phone app for final confirmation. In default-phone mode **Call now** places the call. The SIM icon lets you star a preferred route if the phone exposes accounts. Review the star and number each time. The star never places a call on its own.
4. **SMS** opens a composer. **Send SMS** shows the number, text, part count and default SIM warning. Sending may incur charges. Use **Open in Messages · MMS** to finish in the installed messaging app and attach media. Check the recipient and transport there. Android messaging apps vary in how they handle drafts and attachments.
5. Refresh with the circular arrow. Access is checked on return from other apps. Android may restrict call logs, SMS data or sending even when sideloaded. If a permission is refused, check Android app settings. Keep using the original apps where permissions are unavailable.

## Scope and limits

| User step | Local implementation | Outstanding |
|---|---|---|
| 5 • People | Read-only phone contacts, search, separate numbers, explicit reversible chat link, contact actions, preferred calling account, linked timeline. | No automatic country-code conversion or number ownership verification. Links belong to the selected source chat. No address-book writes or third-party VoIP routing. |
| 6 • Phone | DIAL entry points, keypad, default dialer request, Telecom placement, call log, InCallService, incoming notification and call UI independent of Flutter. Answer, decline, end, mute, hold/resume, supported audio routes and DTMF. | Experimental. No hardware evidence yet for ringing, locked screen, other ongoing calls, SIM choice, Bluetooth or OEM behavior. No dedicated missed-call alert, conferencing or video UI. Native controls are in English. |
| 7 • Texts | Read Android SMS and MMS records including outgoing rows. Show MMS text, part labels and first image preview on demand. Send multipart SMS using SmsManager when permitted. Track sent callbacks separately from provider delivery status. | Partial. Android's current messaging app continues receiving SMS and downloading and sending MMS. No OneChat SMS role, carrier MMS transport, RCS, group MMS reply, delivery callback service or manual SMS SIM switch. |

The provider view fetches up to 10,000 dialable contact entries, 500 recent calls, 500 SMS and 80 MMS with up to 32 parts each. Messages and calls are filtered by exact number after removing display punctuation. Very long text may be clipped. Calls with hidden numbers and ambiguous MMS recipients have no automatic dial target. Use the original app for full records. The timeline includes up to 500 messages from the linked chat. When SMS provider access is granted, Google Messages, Samsung Messages and the current SMS handler use the provider view instead of inserting notification copies in that timeline. This can omit RCS. Existing notification inbox rows are unchanged.

Direct SMS is limited to 1,600 characters and 10 parts on the current default SMS subscription. The final confirmation checks the subscription again before dispatch. Android handles persistence for senders outside the SMS role. Each part has a unique one-shot result. OneChat checks the latest batch briefly. “Sent” describes successful send callbacks. A double check appears for provider SMS status complete. Uncertain or partial outcomes require checking Messages before another send. There is no automatic retry.

## Privacy and rollback

Device records are read on demand, without a poller or provider writes. They bypass OneChat rules, message backups and desktop sharing. Existing notification adapters operate independently. The selected file or contact cannot prove who owns a number. Recheck after a number change. Private preferences store the contact data row ID and hashes of the chat and contact fields, the preferred account hash and the last batch ID and part statuses. These are sensitive identifiers. They are outside the encrypted conversation backup. Changing the contact name, lookup reference or number invalidates its link. A recycled number with identical fields cannot be detected.

To roll back, first use Android **Settings → Apps → Default apps → Phone** to select the original dialer. Revoke the new permissions if desired. Clear individual shortcuts via Unlink contact and SIM preferences via Clear before removing access. The database schema remains 16. Make an encrypted backup before upgrading and keep the previous APK. Avoid uninstalling to bypass a signing mismatch.

## Code and device checks

See PhoneChannel.kt for the permission and role flow, DeviceRecords.kt for provider reads, PhoneService.kt for Telecom and phone_screen.dart for the Flutter route. See [device tests](DEVICE_TESTS.md) for acceptance criteria. Verify Android and store policy before any distribution with restricted permissions.
