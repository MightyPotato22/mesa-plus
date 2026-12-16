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
