# OneChat 1.7.1 development handoff

For the guided **⋮ → Settings → Import chats** flow, see [migration instructions and format limits](MIGRATION.md).

See [Phone & SMS](PHONE.md) for contacts, linking, call handling, messaging and rollback. Use a spare phone. The dialer is experimental and OneChat cannot be the default SMS handler.

The [compact inbox](UI_REVIEW.md) has one bar. Move it as a unit with **⋮ → Settings → Move inbox bar to bottom**. Use the filter beside **⋮** to choose **All**, **Groups** or **Direct chats** independently of the app tab. Group membership relies on the source metadata. A plain alert with no group hint can appear under direct chats. Use **⋮ → Settings → Theme → AMOLED** for a black background. **⋮ → Statistics** opens the weekly summary. Tap the search icon to open the search bar. Swipe horizontally through the app names to reach the **+** button. These are interface changes. A generic OLX alert still cannot show message text that OLX withholds.

The Android app is branded OneChat. The fork stays at MightyPotato22/mesa-plus and uses the existing debug package. Work on this branch covers parts of MP-01 through MP-05 and MP-07. See [roadmap](ROADMAP.md) for the open tasks and [build notes](BUILD.md) for reproducible checks. A GitHub run or earlier main build only reflects its own commit.

## Group chats and emoji

Messages from the same sender within five minutes share a heading. OneChat uses the group member image supplied with the message or shows an initial. A group icon belongs in the header. Photos sent as attachments remain separate. Use **⋮** for media or to open the original app. AMOLED keeps the background black.

Long-press a message and pick a quick reaction or **+** for more emoji. Tap your badge to change or remove it. Failed, pending and deleted messages have no picker.

- **Only in OneChat** with a lock means a private marker. WhatsApp, Messenger, notification-only Telegram, web, custom apps and imported conversations use this mode. Nobody receives a text or a reaction. For a shared reaction, open the original service.
- **React on Telegram** requires a configured native TDLib build and a signed-in account. Confirm before sending or removing a reaction. Only one personal reaction is tracked per message. Remove it before adding another. This is experimental. The service may reject an emoji. Later changes on other clients are not reconciled. The distributed debug APK lacks Telegram API credentials.

## Sending and missing Messenger replies

OneChat records its own direct replies locally. The source app controls delivery. Sending a reply through Messenger’s Android action can trigger “Sending reply…” and “Reply sent.” with Messenger’s icon. Android does not let OneChat suppress those toasts. Routine successful media sends, retries and confirmed WhatsApp handoffs no longer show an extra OneChat banner. Failures and manual handoffs that need confirmation or allow undo still show guidance.

For text written inside Messenger or Messenger Lite, OneChat can capture sent messages in the current notification or in the conversation context attached to a later message. If Messenger posts neither, there is no event for OneChat to read. Returning to the inbox checks still-visible alerts. For older conversations use an eligible [Meta JSON export](MIGRATION.md). This is a manual snapshot with overlap limits.

## Missing WhatsApp messages

Keep Android notifications and previews enabled for WhatsApp. Silent notifications can still be read. Grant OneChat notification access and enable the correct WhatsApp source in OneChat settings. Check the archive and snoozed conversations, then reset both filters to **All**. Return to the inbox or pull down to refresh while the alert is still present. A disconnected listener prompts a rebind request. If the warning persists, check Android notification access and OriginOS background restrictions.

On a connected listener, a status refresh checks visible notifications from WhatsApp, WhatsApp Business, Messenger and Messenger Lite in this profile. Recovery uses the normal identity checks. It does not fire automation, cancel originals or send new alerts. It can recover text, media labels and images whose notification links still grant access. Ordinary notification capture continues separately. Disabled previews, muted or foreground conversations without notifications, expired alerts, ambiguous keys and other profiles can leave gaps. An imported archive is separate from the live notification thread. To see both together, use manual person linking.

## OLX Romania

Choose **+ → OLX.ro** in the bar and sign in on the official site. Reopen it under **⋮ → Services**. If the native OLX Romania app is also enabled as a custom source, its captured alerts offer a web inbox shortcut for each configured OLX.ro web session. Select the conversation on the site to read and reply. A generic “Mesaj nou” alert cannot identify a buyer reliably.

This is an experimental web view. Sign-in persistence depends on the website and Android WebView. Background activity, autoplay and web notifications start off. Keep them off to avoid a second notification source. If explicitly enabled, site notifications depend on the site supplying text. Automatic message retrieval, thread matching, backfill and native outgoing synchronization are unverified or unavailable. No credentials or private APIs are needed by OneChat. Sign out on the site before removing the service, especially on devices without isolated WebView profiles.

## Get one alert

Open **⋮ → Settings → Notifications**. To keep only the original apps’ alerts, turn **Unified notifications** off. For OneChat alerts, turn it on, allow OneChat to post notifications, then open **Keep its own notification too** and uncheck the built-in apps you want OneChat to replace. This applies to newly captured messages. Dismissing an original alert can cost the quick reply action after a restart.

Leave notifications enabled for the original app in Android so capture still works. If it makes a sound before OneChat can dismiss it, set its message channel to silent. Custom sources like OLX keep the original alert. If you have connected a web copy of the same account, turn off its separate notifications in Services.

## Reactions in chat

Tap an emoji below a bubble to see who reacted. This works on existing and new messages. OneChat recognizes some English and Romanian notices, including “Bob reacted ❤️ to:come here”. It looks for a single earlier matching text within the loaded messages of that source conversation, even in a merged timeline. A later reaction by the same displayed name replaces the earlier badge for that message.

This is an experimental display rule. Names and quoted text cannot verify identity. A typed imitation can look like a reaction. Missing, ambiguous or truncated matches stay visible as text. Alerts, search and stored messages retain the original wording. The badges from received notifications are separate from your own reactions.

## Import older WhatsApp texts (MP-07, experimental)

1. Make an encrypted OneChat backup. In WhatsApp, export **one direct chat without media**. Extract the text file first if you receive a ZIP. Keep it private. The export itself is readable without a password.
2. Open the **same existing conversation** in OneChat. For a merged contact, select the WhatsApp or WhatsApp Business route. Tap the **paperclip → Import WhatsApp history → Choose file**.
3. Pick the UTF-8 text file. Confirm date order if asked and choose your own name. Check the recipient, dates, preview rows and skipped count. OneChat cannot authenticate the file or tell if it belongs to that person. Back out before tapping **Import** to cancel without writing messages.
4. Tap **Import**. Scroll up and use **Load earlier messages** to expand the latest 500 rows in batches up to 5,500 per source. Reopening the same file with the same interpretation should offer zero new rows. Remove the exported file from the device and any cloud destination when finished.

Only texts strictly before the first stored minute are eligible. This deliberately skips that whole minute and any later gaps to avoid copying existing messages. The importer keeps repeated texts in the earlier range, rechecks the target and cutoff on save, and writes atomically without triggering rules, alerts or new unread counts. Imported messages follow ordinary storage, backup and sharing settings. There is no separate undo for a batch. Restore the pre-import backup to revert it, remembering that later changes will also be lost.

The picker reads the selected file on demand, with no persistent storage grant. Use a local file for offline use. The parser supports common numeric Android and iOS timestamps in device local time, two distinct author names, up to 2 MiB and 5,000 text rows. It skips recognized system and attachment markers. Unfamiliar formats, time zone changes and text resembling a timestamp can produce incorrect previews or cause rejection. Groups, attachments, direct database access and ongoing synchronization are unsupported. No database migration is needed from 1.3.1.

## Try a custom app

1. Keep the original app installed and signed in. Allow it to show message previews. Android notification access is broad. Built-in supported apps are enabled by default, so disable unwanted sources in OneChat settings before granting access where possible. Test with synthetic chats.
2. Open **⋮ → Services → Add or manage apps** or the inbox **+** menu. Search by label or package. This list contains other launcher apps visible in this Android profile. Built-in services such as WhatsApp and Discord have their own settings.
3. For OLX select the actual regional app on the phone. Check the package, leave **Include other text alerts** off and the optional channel field empty, then tap **Save**. Grant notification access to OneChat if needed. Send a new test message from another account with the receiving app in the background.
4. Tap a captured chat to read it. Open the original app to reply. Its own notifications stay active. If only a plain title and body are available, the optional broader mode accepts uncategorized, social and email text alerts. Those can contain codes or sensitive information. A channel filter requires the exact Android notification channel ID on Android 8 or later.
5. To stop collection, open the same entry and choose **Disable**. Previously stored messages remain until deleted. Disable before replacing an app. The selection identifies a package in the current profile, without distinguishing accounts or checking the signing identity of a reinstallation.

**Experimental.** The device and the app decide what reaches the listener. Private previews, muted chats, foreground conversations or stopped services can leave gaps. Never assume a notification is complete history or proof of delivery. The picker adds no background poller, root access or server. It queries launcher activities on demand and validates a selection when saved. No broad package inventory permission is requested.

## Implementation and limits

- **Custom sources** live in CustomSources.kt and MessageListenerService.kt. The web platform channel exposes the settings to notification_sources_screen.dart. The listener rechecks configuration on its serialized worker and skips other profiles, earlier timestamps, group summaries, ongoing alerts and excluded categories. It saves eligible text only. It never uses a custom app's notification actions, copies its attachments, runs message rules for it or cancels its notifications. Saved rows participate in the ordinary inbox, retention, backup and optional sharing features.
- **Conversation identity** uses a package-scoped Android conversation shortcut if present. A second shortcut with the same title gets a separate key. Multiple stored targets make title-only lookup fail closed. Telegram TDLib keys stay separate. Two unidentifiable threads that have always shared one title can still collide. The same shortcut reused by multiple accounts is not an account identifier.
- **Message identity** retains stable provider IDs. Other rows use a scoped SHA-256 fingerprint with time, direction, sender, content, media and available notification identity. Repeated identical rows in one snapshot get occurrence numbers. The same snapshot is idempotent. One outgoing notification can match one nearby local send. This is a heuristic. Changed timestamps, identifiers or attachment URIs can cause duplicates. Identical notifications observed separately can be indistinguishable. Optional WhatsApp screen observation still uses a time window.
- **Web and phone** no longer suppress unrelated identical text. A new web catalog session with its recognized phone app installed and capture enabled starts with background and web notifications off. Existing web preferences remain unchanged. Keep one source per account active. There is no general cross-account or cross-bridge reconciliation yet.
- **History** from TDLib pages and chat snapshots does not increment local unread counts or run live rules. New-message updates are the live path. Listener reconnection can recover active notifications without replaying rules or sounding a second alert. CI and this local debug build have no Telegram credentials. OneChat cannot read WhatsApp's private database or fetch arbitrary app histories. MP-07 adds the manual WhatsApp text flow above.
- **Unverified** on real OLX and Vivo OriginOS 7 CN. Follow [device checks](DEVICE_TESTS.md). Record counts only. Also test revocation, reconnect, two phones sending identical text, an app that changes notification IDs and battery consumption with each optional integration off.

## Upgrade and rollback

Make an encrypted backup in the old app and keep its password and APK before upgrading. Compare package and signing certificate. A debug build from another machine or CI can use a different key. Do not uninstall a working installation just to bypass a signature mismatch.

SQLite migrates from version 15 to 16 by adding a nullable notification alias, a unique index on populated aliases and indexes for conversation shortcuts and titles. Existing IDs and media paths stay intact. Old matching rows can absorb notification replays. Alias data is inside encrypted database backups. Custom source selections live separately in private preferences, so a fresh install needs new selections. Restoring a database on an existing installation does not reset those choices.

Version 1.7.1 upgrades SQLite 16 to 17 with a nullable own_reaction column. Old messages start without markers. Encrypted backups include markers. Group sender icons are disposable cache files, excluded from backup and cleared on restore. OneChat 1.7.0 cannot read a version 17 backup.

There is no in-place downgrade. To go back, use an isolated clean installation of the prior APK and restore its pre-upgrade backup. A version 16 backup cannot be restored by a version 15 app. Changes made after the backup will be absent. Preserve the current installation until the restored data has been checked.
