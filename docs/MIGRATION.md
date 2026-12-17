# Moving existing conversations into OneChat

Open **⋮ → Settings → Import chats** in 1.7.0. Tap the source name to expand the export steps. This experimental importer reads selected files on the phone. It works before the first notification arrives. You can read saved history without granting notification access. You do not need a bridge, an account password or root.

## First import

1. Make an encrypted OneChat backup and keep its password. Exports are readable files. Keep them private and remove temporary copies when finished.
2. Export direct conversations from the original app. Choose text or JSON without media. In OneChat choose **⋮ → Settings → Import chats → Choose files**. Select one or several local files. A cloud document provider may download the selection.
3. Tap a conversation to review it. Choose the app for ambiguous formats, confirm the date order if prompted, then select **your** name. The other name identifies the proposed contact. Check the names and dates against the original. Files cannot authenticate a person or account.
4. Choose an existing chat from the same app, or select a new read-only chat when available. Inspect the preview and skipped count. Tap **Add to list**. No messages have been written yet.
5. Where offered, add other new chats using the same name and app. This shortcut skips ambiguous dates, repeated contact names and matches to existing titles. A Meta export does not reliably distinguish Messenger from Instagram. Only use the shortcut for files from the same account and app. Check each selected conversation and remove unwanted ones with **×**.
6. Tap **Import** once. Only checked chats are written. A changed target or cutoff cancels the entire batch. Refresh the selection before retrying. Imported rows have no new unread count, notifications or auto-replies. They participate in normal local retention, backups and any enabled sharing features.

## Supported inputs

| Service | Files and limits |
|---|---|
| WhatsApp and WhatsApp Business | UTF-8 chat TXT with numeric dates. Local device time zone. Supported Android and iOS date patterns. The original paperclip flow still accepts a single TXT for a direct chat. |
| Messenger and Instagram | Meta messages JSON with two participants, sender names, millisecond timestamps and text content. Choose the correct app. HTML, deleted content and media-only entries are outside this format. |
| Telegram Desktop | JSON for a personal chat, or personal chats in the combined result.json. Supports Unix timestamps and text entities. TDLib conversations have their own provider identity and are excluded as targets. |
| ZIP | Unencrypted ZIP with TXT, result.json or message JSON files such as message_1.json. No nested archive expansion. Files are read in memory. Paths are never written to disk. |
| Phone | **⋮ → Phone & SMS** uses on-demand Android records with permission. See [phone and SMS](PHONE.md). |

Use files with two distinct text authors. This build handles up to 30 files and 30 previews, 2 MiB per document and 8 MiB of selected text and JSON overall. ZIP scanning stops at 500 entries or 32 MiB of expanded data including ignored media. Large archives can be extracted first in a trusted file manager. Select the relevant message files in smaller groups. Each chat can contain up to 5,000 text messages and each import up to 10,000. Some exports are split into several files for one conversation. Import the newest first, then select that existing destination for each older file. Only one file per destination is accepted per batch. If a batch exceeds limits or contains a corrupt ZIP, retry with fewer files.

## Identity and duplicate handling

Existing conversations accept only rows strictly before their earliest saved minute. The entire overlapping range is skipped, including missing messages inside it. Selecting the same file with the same destination and interpretation adds no rows on a second pass. Identical texts in the eligible range are preserved as separate occurrences. Different dates, time zones, display names or destinations can defeat duplicate prevention.

A new archive is read-only. A later notification with the same title will not inherit its key. To display both histories together, use OneChat's manual person merge. Linking histories does not deduplicate overlapping rows from separate conversations. Where a live chat already exists, select that chat during import instead. Same-name ambiguity requires manual review.

There is no general private database reader, gap filling, media migration, Discord or OLX history import, linked-device pairing or new live sync in this build. The earlier notification, web and optional TDLib paths remain separate. For automatic reconciliation, contributors should first implement account-scoped provider IDs and review uncertain matches before inserting them.

## Reverting and testing

Schema 16 is unchanged. There is no batch undo. Restoring the pre-import encrypted backup also reverts subsequent changes. Use synthetic data before personal exports. On device, test cancellation, malformed files, repeated imports, time zones, two accounts with the same display names, a new message arriving during preview, restored backups and listener reconnection. Verify the original app is the only sender for a read-only archive.
