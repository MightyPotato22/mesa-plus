# OneChat

[![OneChat APK](https://github.com/MightyPotato22/mesa-plus/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/MightyPotato22/mesa-plus/actions/workflows/ci.yml)

OneChat (formerly Mesa Plus) is an Android fork of [lemuxon/mesa](https://github.com/lemuxon/mesa). The goal is a single timeline for a person's messages and calls, with explicit control over which accounts, conversations and apps participate. The local inbox needs no root or Mesa server.

**Development build only.** Version 1.7.1 adds [group photos and emoji reactions](docs/ONECHAT.md#group-chats-and-emoji) and improves recovery of sent text in Messenger alerts. **Keep a pre-upgrade encrypted backup** for rollback from database version 17. Version 1.7.0 added a chat type filter, a movable inbox bar, [guided imports](docs/MIGRATION.md), recovery for visible WhatsApp alerts and an experimental [OLX.ro web inbox](docs/ONECHAT.md#olx-romania). See also [Phone & SMS](docs/PHONE.md). Use a spare device. Leave your everyday default apps unchanged. See the [walkthrough](docs/ONECHAT.md) for limits and how to avoid duplicate alerts. Keep your current phone, SMS and messaging apps installed.

| Status | Coverage |
|---|---|
| Implemented | Notification inbox for a fixed app list including WhatsApp, Messenger, Instagram and Discord. Reply when the source provides a valid action. Merge and split local chats. Telegram via TDLib in locally configured builds. |
| Experimental | Contact shortcuts, linked call and message history, Telecom dialer, multipart SMS and MMS previews. Matching reaction notices to earlier messages in chat, bulk text import for WhatsApp, Messenger, Instagram and Telegram Desktop, custom notification sources for launcher apps such as OLX, web notification capture, optional WhatsApp accessibility features, cross-source duplicate handling and OEM background recovery. Outgoing history varies by source. |
| Unsupported so far | Default SMS role, direct MMS sending and downloading, individual Discord chat selection, direct OLX sync, universal history import, Matrix bridges. Vivo OriginOS 7 CN has not been validated. |

## Navigate the inbox

Tap the magnifying glass to search across apps. Swipe the row of app names to reach more filters. Use the filter next to **⋮** to show groups or direct chats within any app. Set both filters to **All** for the complete inbox. Under **⋮ → Settings**, choose **Move inbox bar to bottom** or **Import chats**. The **⋮** menu contains Phone & SMS, Saved, Statistics, Archive, Services, Rules, Settings and Mark all as read. To use true black, open **⋮ → Settings → Theme → AMOLED**. The default follows your phone.

## Add an app

Open **⋮ → Services → Add or manage apps**, search for the installed app, check the package and tap **Save**. You can also use **+** in the inbox. Notification access must be enabled. The app keeps its own alerts. Open it to reply. Existing conversations are not imported. See [settings, limits and upgrade notes](docs/ONECHAT.md) before testing.

## Get a test APK

Open [OneChat APK runs](https://github.com/MightyPotato22/mesa-plus/actions/workflows/ci.yml), choose a successful trusted main build and download the ARM64 debug artifact. Unzip it and verify SHA256SUMS. See [build instructions and evidence](docs/BUILD.md) for signing, retention and troubleshooting.

The launcher label on this branch is **OneChat**. Verify that the run contains this revision. Earlier builds use Mesa Plus branding. CI includes no Telegram API credentials or release key. Use a test device with synthetic chats. Notification access can expose private content across multiple apps. Grant it only on a device where importing from all supported apps is acceptable. Disable unwanted packages in settings. Keep optional web, AI, desktop and accessibility features off unless you understand what they access.

## Project guide

- [Source audit and current limitations](docs/AUDIT.md)
- [Provider decisions and duplicate handling](docs/INTEGRATIONS.md)
- [Phased roadmap and tasks to claim](docs/ROADMAP.md)
- [Ink-blue interface and screenshot tests](docs/UI_REVIEW.md)
- [Vivo OriginOS 7 test protocol](docs/DEVICE_TESTS.md)
- [Human and AI contribution guide](CONTRIBUTING.md) and [agent instructions](AGENTS.md)

To co-develop, share this repository link. Use the same revision and claim separate tasks such as MP-04 and MP-07. Submit pull requests to **MightyPotato22/mesa-plus**. Each contributor can use their own fork and AI assistant without sharing account access.

## Upstream

The [original README and screenshots](https://github.com/lemuxon/mesa/blob/6c91aaced1251b4a5d2bea169ff55272afbdac46/README.md) describe upstream Mesa. Its releases and signing certificates belong to that project. The inherited [changelog](CHANGELOG.md) covers the original app.

[MIT license](LICENSE), original copyright 2026 lemuxon. [TDLib](https://github.com/tdlib/td) uses the Boost Software License 1.0. Service icons and names belong to their owners. OneChat is independent of the services it connects to.
