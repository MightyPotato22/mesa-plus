# Mesa Plus

[![Mesa Plus APK](https://github.com/MightyPotato22/mesa-plus/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/MightyPotato22/mesa-plus/actions/workflows/ci.yml)

Mesa Plus is an Android fork of [lemuxon/mesa](https://github.com/lemuxon/mesa). The goal is a single timeline for a person's messages and calls, with explicit control over which accounts, conversations and apps participate. The local inbox needs no root or Mesa server.

**Development build only.** This milestone audits the inherited Flutter and Kotlin app and sets up APK builds. It does not replace your phone or SMS app.

| Status | Coverage |
|---|---|
| Implemented | Notification inbox for a fixed app list including WhatsApp, Messenger, Instagram and Discord. Reply when the source provides a valid action. Merge and split local chats. Telegram via TDLib in locally configured builds. |
| Experimental | Web notification capture, optional WhatsApp accessibility features, cross-source duplicate handling and OEM background recovery. Outgoing history varies by source. |
| Unsupported so far | Default dialer, native SMS/MMS, Android contacts and call history, contact calling shortcuts, individual Discord chat selection, custom notification adapters including OLX, Matrix bridges. Vivo OriginOS 7 CN has not been validated. |

## Get a test APK

Open [Mesa Plus APK runs](https://github.com/MightyPotato22/mesa-plus/actions/workflows/ci.yml), choose a successful trusted main build and download the ARM64 debug artifact. Unzip it and verify SHA256SUMS. See [build instructions and evidence](docs/BUILD.md) for signing, retention and troubleshooting.

The launcher label is **Mesa Plus Dev**. Some screens still carry Mesa branding. CI includes no Telegram API credentials or release key. Use a test device with synthetic chats. Notification access can expose private content across multiple apps. Grant it only on a device where importing from all supported apps is acceptable. Disable unwanted packages in settings. Keep optional web, AI, desktop and accessibility features off unless you understand what they access.

## Project guide

- [Source audit and current limitations](docs/AUDIT.md)
- [Provider decisions and duplicate handling](docs/INTEGRATIONS.md)
- [Phased roadmap and tasks to claim](docs/ROADMAP.md)
- [Ink-blue interface and screenshot tests](docs/UI_REVIEW.md)
- [Vivo OriginOS 7 test protocol](docs/DEVICE_TESTS.md)
- [Human and AI contribution guide](CONTRIBUTING.md) and [agent instructions](AGENTS.md)

To co-develop, share this repository link. Start with separate tasks MP-01 and MP-04. Submit pull requests to **MightyPotato22/mesa-plus**. Each contributor can use their own fork and AI assistant without sharing account access.

## Upstream

The [original README and screenshots](https://github.com/lemuxon/mesa/blob/6c91aaced1251b4a5d2bea169ff55272afbdac46/README.md) describe upstream Mesa. Its releases and signing certificates belong to that project. The inherited [changelog](CHANGELOG.md) covers the original app.

[MIT license](LICENSE), original copyright 2026 lemuxon. [TDLib](https://github.com/tdlib/td) uses the Boost Software License 1.0. Service icons and names belong to their owners. Mesa Plus is independent of the services it connects to.
