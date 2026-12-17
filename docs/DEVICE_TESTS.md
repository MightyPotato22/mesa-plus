# Vivo OriginOS 7 China validation

**Status: untested.** A passing APK build provides no evidence about OEM delivery, carrier behavior or battery use. Use a spare device, synthetic contacts and test accounts. No root, private logs, real messages or live emergency calls. Debug APKs are unsuitable for daily use.

## Establish a baseline

Record model, Chinese firmware build, Android API level, security patch, WebView version, Google services availability, app versions, ABI, commit and signing variant. Start with stock power settings. Grant notification access deliberately and allow notifications from the source app. Keep notification replacement, accessibility, web backgrounds, desktop, VPN, automation and AI off. Verify what the source app posts before measuring Mesa capture. Test redacted content separately.

1. With Mesa foregrounded, then backgrounded, post ten numbered incoming test notifications per route. Include identical short text from two senders, one group, edited and reposted notifications. Record source posts, expected events, Mesa rows, duplicates, latency and wrong destinations. Try a valid and expired reply action. Distinguish handoff from confirmed delivery.
2. Repeat after locking for 30 minutes and through an eight-hour idle interval. Test Wi-Fi to cellular, airplane mode recovery, battery saver, low memory/process death, swiping away, reboot plus first unlock and app upgrade. Test force-stop separately. Android may require a manual launch afterward. Active notifications can be recovered, dismissed history cannot be assumed.
3. Revoke notification access, disable a package and re-enable it. Check listener health and stale actions. Once selectors exist, include denied Discord chats and unselected OLX accounts in every run. Verify no capture, source cancellation, auto-reply, cached media or diagnostics for denied events.
4. If delivery fails, verify system notification access and source delivery first. Then change one setting at a time for the affected app. Look for auto-start (自启动), background power management (后台耗电管理), unrestricted background use or recents lock. Names and availability vary. Record exact labels only after observing them. Do not blanket-disable power controls. Repeat after reboot.
5. Compare matched idle intervals with Mesa disabled, listener only and one optional connection at a time. Repeat each twice at similar signal strength, charge, temperature and screen use. Record elapsed time, charge drop per hour, app background time, wakeups and network usage where available. Use aggregate system battery figures. Explain coarse measurements and repeat inconsistent results. Verify improvements on a release-like build before claiming efficiency.

## Proposed acceptance criteria

Zero wrong recipients, excluded captures, duplicate side effects or lost eligible posts in the controlled suite. Record misses due to source silence separately from listener failures. Report p50/p95 arrival time, reconnect time and idle drain against baseline. Agree on a power budget from measured data before release. Leave a failing or unmeasured condition experimental. There is no guarantee against OS force-stop or upstream suppression.

| Run / build | Device / OS | Route / settings changed | Eligible posts / captured / duplicates | p50 / p95 | Reconnect | Hours / drain vs control | Result |
|---|---|---|---|---|---|---|---|
| Pending | Vivo / OriginOS 7 CN | Listener only | — | — | — | — | Untested |

Use a separate row for each condition. Keep serial numbers, account IDs, real package inventories, phone numbers, logcat and screenshots out of public reports.

## Steps 5–7 • phone, contacts and carrier data

Use a spare test phone and synthetic contacts. Keep the existing messaging app as default. Record OS, permissions, role and pass/fail without personal data.

1. Refuse each permission individually. Check search, same names, two numbers, manual link, unlink, number edit, deletion and revocation. Verify that only the exact selected number appears and that stale shortcuts cannot dispatch.
2. Before any role change, verify tel links only prefill the dialer and that cancel places no call. On test hardware only, grant the phone role and verify incoming controls when awake, locked, in another app and after process death. Test blocked notifications, denied full-screen access, hold, call waiting, earpiece, speaker, headset, Bluetooth, DTMF and role removal. Check missing and changed SIM. Verify system emergency handoff only in an approved simulated facility. Never make a live emergency test call.
3. Use authorized test subscriptions. Check unread state before and after viewing. Compare incoming, outgoing, missing and group MMS, attachment previews and the stock app handoff. Test multipart Unicode, missing default SIM, permissions, rejected send, service loss and callbacks arriving out of order. Never retry an uncertain send automatically. Check records on refresh and confirm no duplicate notifications or rule effects caused by reading the provider.
4. Restore the original phone role before removing the build. Repeat background, battery and permission checks on OriginOS 7 CN. Treat carrier MMS and default SMS takeover as unsupported until a separate implementation and test plan are complete.


## 1.7.0 regression checks

Use fictional accounts and synthetic messages. Record counts and timings only.

1. Toggle the bar to the bottom. Restart, combine Groups with WhatsApp, select Direct chats, then clear both filters. Test search, Back, a display cutout, gestures, RTL and a large font. Verify touch targets above the navigation inset.
2. Compare a burst of 30 alerts while reading a thread and scrolling the inbox. Measure frame durations in profile mode. Watch for stale messages, swapped avatars or jumping app tabs. A debug APK cannot establish smoothness.
3. Test WhatsApp and Business separately with previews on. Send a unique text, a repeated text and a group message. While alerts remain visible, return to OneChat twice and pull to refresh. Expect one copy per event, no replayed rules and no new sound on recovery. Repeat with capture disabled, notification permission revoked, screen locked, then after Vivo battery restrictions and reboot.
4. Sign in to OLX.ro through **+**. Check restart, sign-out and session isolation. Confirm the shortcut from a generic native alert opens the chosen account. Test one web notification source separately with another account sending a fictional message. Record whether the signed-in site emits a message body or only a counter. Never record cookies or message text.
5. In Settings expand each import guide, cancel the picker, then try the [migration checks](MIGRATION.md).

## MP-UI-04 · Group chats, reactions and Messenger

1. Save a 1.7.0 encrypted backup. Upgrade in place with a matching signer. Verify old rows and attachments. Restore a fresh 1.7.1 backup on an isolated installation, expect private reactions to survive and cached group icons to be absent.
2. In WhatsApp and Messenger, test two group senders with the same name, a missing icon, a photo attachment and repeated notifications. Check the header, initials, sender changes and attachment viewer. Repeat with large text, AMOLED and the keyboard open.
3. In a linked timeline, switch the composer to another service and long-press a message. Add, replace and remove a locked reaction. Check the exact row after restart. Verify the other account gets no text or reaction. In a separately configured Telegram build, test cancel, confirm, remove, rejected emoji and disconnection against a second test account.
4. Send A from OneChat and B from inside Messenger. Receive C with notifications enabled, refresh twice and check for a single A, B if exposed and one C. Confirm no rule ran for historic messages. Record Messenger’s own toasts separately from OneChat banners. Repeat with previews disabled, capture off, and Messenger foregrounded. Record gaps without copying personal data.
