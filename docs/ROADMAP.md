# OneChat roadmap

The first milestone is an auditable, buildable fork. The next engineering priority is correct message identity. Every phase keeps the local inbox usable without root, a server or any new optional permission. See [current support](AUDIT.md), [integration contracts](INTEGRATIONS.md) and [device tests](DEVICE_TESTS.md).

| Phase | Deliverable | Exit evidence |
|---|---|---|
| 0 · Baseline complete | Source audit, development APK, reproducible setup, contributor handoff. | A clean build with no private files, tests and a retrievable APK with checksum. Record limitations in [BUILD](BUILD.md). |
| 1 · Identity and privacy | Stable endpoint IDs, account-aware routing, source selection, consent, idempotent storage, outgoing state. Migrate schema 15 without breaking restore, merges or reply actions. | Synthetic replay suite passes for both arrival orders, cold starts, repeats and revoked sources. One canonical row, unread increment and rule effect per new message. No unintended recipients. |
| 2 · Adapters | User-selected packages, safe mapping preview, regional OLX pilot and per-conversation Discord selection. Apply policy to every ingress and removal path. | With selected and excluded conversations active at once, excluded content never reaches DB, caches, UI, logs, rules, notification cancellation or desktop. Missing IDs fail closed. Verify a real regional OLX version with consent before advertising it. |
| 3 · People and calling shortcuts | Opt-in contact import, reversible links, number and channel picker, per-contact call route and optional SIM preference. Merge timelines while preserving provider and account badges. | Same-name and recycled-number fixtures stay distinct. Deleted contact, revoked permission, unavailable app and missing SIM always prompt or offer a safe handoff. |
| 4 · Native phone | Build incoming and active call UI, Telecom integration, then request default dialer. Reconcile system call history by provider ID with person timelines. | Test ringing when locked, answer/reject, missed and ongoing calls, audio routing, hold, call waiting, dual SIM, role loss and platform emergency handoff with approved test facilities. Never place live emergency test calls. |
| 5 · Native messaging | Implement SMS role requirements and provider import, then multipart send/receive, delivery state, MMS PDU and attachment handling. Disable matching notification ingestion when the role owns the stream. | Device tests cover two carriers where available, long Unicode, dual SIM, offline recovery, duplicate broadcasts, MMS size/download failures, group messages, revocation and no duplicate sent rows. Keep RCS out of scope unless an eligible API is verified. |
| 6 · Provider pilots | Improve TDLib account failover. Evaluate authorized OLX or business APIs separately. Prototype an optional bridge only after a written go/no-go review. | Document supported account types, terms, secrets, operating cost, server requirement, outbound evidence, reconnect/backfill and deletion. Keep unsupported integrations off. |
| 7 · Release readiness | Complete OriginOS 7 field validation, address battery regressions, review permissions, debug components, dependencies, licenses, privacy copy, upgrade and recovery. Select an independent release ID and signing strategy. | Publish a redacted device report and a supported-features table. Verify reproducible installation and upgrade with a stable signing key held outside the repository. No production release from debug CI. |

Device measurement begins in phase 0 and repeats after each change to background behavior. Phone and messaging work can be developed on separate branches after the shared identity contract is agreed. Never ask a user to switch defaults to a stub.

## Interface work

MP-UI-02 adds a single-row inbox toolbar, menu navigation, pop-up search and a saved AMOLED preference in 1.3.1. See [visual and test notes](UI_REVIEW.md). This is a Flutter-only increment with the same provider limits and database as 1.3.0. Test keyboard, Android Back, app filtering and theme switching on Vivo during MP-06.

MP-UI-01 implements the [ink-blue inbox and chat](UI_REVIEW.md) in Flutter. It changes no provider, permission or storage contract. Device validation remains part of MP-06. The consent flow still depends on MP-04 and MP-05.

## Current increment

**MP-UI-04 · OneChat 1.7.1** adds compact group and direct chat bubbles, cached sender thumbnails, private emoji markers and an experimental TDLib reaction path. Messenger recovery uses visible notifications and outgoing text included in later replies. No new permission or polling. Database 17 requires a [backup before upgrade](ONECHAT.md#upgrade-and-rollback) for rollback. Next check real Messenger events, group images and the signed-in Telegram path using the [device matrix](DEVICE_TESTS.md). Real-time personal Messenger sync and cross-client reaction reconciliation remain open.

**MP-UI-03 · OneChat 1.7.0** adds independent group filtering, bar placement and guided import in Settings. Inbox and chat reads now coalesce bursts. This increment also covers visible WhatsApp alert recovery and a foreground OLX.ro catalog pilot. See [walkthrough](ONECHAT.md). Next run the [device checks](DEVICE_TESTS.md) and profile scrolling on a physical phone. OLX.ro content sync and automatic cross-app migration remain open. No new permission, server, background timer or schema change.

[OneChat 1.6.0](MIGRATION.md) expands MP-07 and starts user step 8. The local import flow covers TXT, JSON and bounded ZIP selection, previews, new history-only chats and conservative backfill. Next test the picker and replay on devices, then add a review screen for overlapping ranges. MP-02 and MP-03 remain prerequisites for automatic history reconciliation across accounts. Native Telegram credentials, an authorized WhatsApp linked-device evaluation, and per-conversation Discord consent are separate work.

[OneChat 1.5.0](PHONE.md) starts phases 3, 4 and 5, corresponding to user steps 5, 6 and 7. All three are partial until the device exit checks pass. The phone role is experimental. The SMS role is unavailable. The current messaging app retains carrier delivery and MMS. Follow-ups include contact and SIM change fixtures, locked-screen and concurrent call validation, a carrier MMS transport review and role-loss testing before requesting the SMS role.

[OneChat 1.4.0](ONECHAT.md) implements the first part of MP-01–03 and an experimental package selector from MP-04–05. The scope is Android notification capture. Phase 1 remains open for account-aware routing and multiple writers. Phase 2 needs device fixtures and individual Discord selection. MP-07 now previews and imports older, non-overlapping WhatsApp text exports into an existing direct chat. Reaction badges are a local presentation feature. The app does not import arbitrary chat databases.

## Work ready to claim

Use these IDs in a draft PR targeting **MightyPotato22/mesa-plus:main**. Check open PRs first. A branch alone does not reserve a task. Each row is a proposed change, not a feature claim.

| ID | Depends on | First small PR | Done when |
|---|---|---|---|
| MP-01 | Partial | Add integration tests for both web-first and phone-first ordering using real ingestion entry points. | Preserve distinct events with the same body. Test reboot and restored state. |
| MP-02 | Schema 16 available | Add account-scoped endpoint bindings and reject stale cached routes on revocation. | No ambiguous auto-send, verify old data and rollback. |
| MP-03 | MP-02 | Define one active writer per account and conversation. Handle outages, Telegram multi-account and event reordering. | Exercise replay, history and live overlap without repeating actions. |
| MP-04 | Baseline | Design consent and selector policy using synthetic notification snapshots. Keep independent of UI and integration code. | A pure policy test table covers profile, account, package, channel, shortcut, missing ID and denied defaults. |
| MP-05 | MP-03, MP-04 | Wire the selector into listener, web, diagnostics and cached actions before side effects. Add Discord and OLX fixtures separately. | Phase 2 negative tests pass across reboot, reconnect and permission changes. |
| MP-06 | Baseline | Run the [Vivo baseline](DEVICE_TESTS.md) and submit a redacted report. | Include counts and battery observations for default settings and one changed setting. Mark unavailable scenarios untested. |
| MP-07 | Baseline | Partial. Validate the text picker and preview on Android, then design review of same-minute overlaps and missing ranges with reversible batches. | Preview counts without writing. Re-import the same file with zero extra rows. Keep ambiguous overlaps for review. No rules or notifications on import. |

Suggested split for two contributors is MP-04 and MP-07 in separate PRs. Document changes to shared contracts in the same PR as the code. Later work should link the PR, commit and test evidence here.
