# OneChat interface review

OneChat 1.3.0 uses solid white headings on dark backgrounds and theme foreground text on light backgrounds. The accent stays ink blue. The [notification source picker](ONECHAT.md) is reachable from Services or the inbox add sheet. The promo test renders the picker and consent dialog with fictitious app IDs. Earlier baseline observations below describe the initial redesign.

Reviewed the Flutter UI at de8e433 using synthetic conversations. The design review used [Unslop by Damir Sokolovsky](https://github.com/heydamir/unslop/tree/896748a3220f50b16070b065941d9abba9e9b4f3/skills/unslop) (CC BY 4.0). The skill is a development aid, with no Android runtime dependency.

## Reproducing the screens

After [Flutter setup](BUILD.md), run the screenshot suites from the repository root.

```bash
flutter test --no-pub test_screens/screens_test.dart test_screens/promo_test.dart
```

Look in build/screens for Turkish, English and Arabic views and build/promo for English examples. These tests read Roboto and Material Icons from the resolved Flutter SDK. On Linux, install the Noto Color Emoji and DejaVu Sans fonts or set MESA_EMOJI_FONT and MESA_ARABIC_FONT to suitable TrueType files. Windows defaults to Segoe UI Emoji and Segoe UI. Other platforms should supply both paths. Use fictional accounts only.

## MP-UI-02 · Compact inbox and AMOLED

The previous layout devoted a title row, a permanent search field and a category row to controls, with a second navigation surface below the chats. The new inbox uses one pinned row. Search and the three-dot menu stay in place while the app labels scroll. The active label has a short ink-blue underline. App labels come from conversations, ranked by chat count. Custom app names load at startup. The row mirrors in RTL languages.

- Search opens a top dialog with keyboard focus. Results cover all sources. Clear, tap outside or use Back. A filter stays selected while search is open. It falls back to All if the last conversation from a selected source disappears.
- The menu opens Saved, Statistics (weekly summary), Archive, Services, Rules and Settings as routes. Mark all as read remains a separate action. Services retains its unread badge. The menu remains available before notification access is granted.
- Settings → Theme selects System default, Light, Dark or AMOLED. The last choice uses pure black for the Flutter scaffold, toolbar and chat backdrop. Raised menus and bubbles keep contrast. The local preference `theme_choice` takes effect immediately and is read on launch, including the Flutter bubble entry point. System UI and external websites can have their own colors. No new Android permissions, data migration or network service.
- Check `test/inbox_features_test.dart` for the 320 logical pixel navigation and search regression, and `test/onechat_title_test.dart` for theme persistence and color checks. The synthetic promo runner adds `amoled.png`, `menu.png`, `search.png`, `theme.png` and `chat_amoled.png`. Use the reproduction command above. Physical display, keyboard, gesture navigation and battery behavior still need device checks.

## MP-UI-01 · Ink blue

The inbox and chat use white or graphite surfaces with ink blue for selection, unread counts and outgoing messages. The flat chat surface replaces the custom dot painter. Service colors stay on their icons. Theme and avatar styling also apply to other Flutter screens. The Android launcher icon is unchanged.

- The inbox shows live unread counts. Tap setup progress to reveal every pending action, optional Telegram setup when available and **Later**. Opening the list has no permission side effects. **Later** uses the existing three-day snooze. Listener warnings stay visible separately.
- A merged row shows source icons beside the name. The reply destination sits above the composer. Two short app names have inline choices. Smaller screens, enlarged text, longer labels and additional routes use a picker listing the conversation titles. Changing routes preserves the draft. Check the selected destination before sending. This UI cannot disambiguate a collision in the underlying source key. See [the audit](AUDIT.md).
- Open the paperclip for media, camera, files, scheduling, quick replies when the field is empty and stickers or GIFs for native Telegram. Available actions depend on the source. Scheduling also appears while typing. The microphone retains press-and-hold recording.
- Use the screenshot command above to inspect `inbox.png`, `inbox_dark.png`, `merged.png` and `merged_dark.png` in build/promo. The screenshot runner uses a fake bridge and synthetic conversations. It does not connect to any messaging service.

Focus checks are in [people](../test/people_test.dart), [setup](../test/setup_checklist_test.dart), [engagement](../test/engagement_test.dart) and [sharing](../test/share_kinds_test.dart). On a test device, verify keyboard and emoji panel insets, TalkBack focus, recording gestures, source handoff, setup after permission refusal and right-to-left labels. The permission copy and secondary screen review remain open.

### Local validation

On the UI branch, `flutter analyze --no-pub --no-fatal-infos` reported 77 informational deprecations. All 246 tests passed with `flutter test --no-pub`, including switching between two same-app destinations at width 320 with 150% text in both directions. Both screenshot suites passed. The local ARM64 debug APK passed signature, archive, debug ID, Flutter runtime and TDLib checks. No device or live provider was used.

When working around low disk space, keep Flutter's output path on a regular directory. With the entire Android intermediates directory symlinked to another volume, a local build reported success but omitted the Dart kernel. After limiting temporary links to the large native library folders and Gradle transforms, the rebuilt APK contained the expected kernel. For debug builds, verify it with `unzip -tq build/app/outputs/flutter-apk/app-debug.apk assets/flutter_assets/kernel_blob.bin`.

## Original findings

| Surface | Observation | Check for the next design pass |
|---|---|---|
| Permission screen | Five equally prominent benefits precede the action. One heading stays Turkish in English. The privacy text gives an unconditional server guarantee even though optional network features exist. | State what access exposes, clarify which apps are captured by default and distinguish device storage from optional sharing. Check all eight translations. |
| Inbox | In a 412 × 892 English preview with six setup steps and three people waiting, the first chat starts about 575 logical pixels down. At width 320 with 130% text, setup occupies the remaining viewport. | Keep setup discoverable, preserve all setup actions and make conversations easy to reach. |
| Waiting for replies | A fixed 104-pixel height clipped enlarged labels. The section title could overflow its row. | Check 150% text in both directions and tap a contact to verify the route. |
| Search | A delayed result can appear during the 300 ms debounce after the field is cleared. | Delay a response, clear the field and verify no stale conversation appears. |
| Conversations | Avatars, reply rings, timestamps, pills and source marks compete. A merged conversation can repeat the same service mark. | Keep identity and destination clear. Test duplicate app names, truncated names, failed sends and disabled reply routes. |
| Chat | The dotted gradient, bright hint, bubbles and controls all compete with message text. At small widths several actions leave little room to type. | Check typing, scheduling, quick replies, attachments, voice input, direction changes and switching apps with a draft. |
| Other tabs | Services, rules and settings use gradient headings and an emphasis scale different from the inbox. Some spacing and positions are left/right specific. | Review shared theme, heading, spacing, focus and selected states in light, dark and right-to-left layouts. |

Flutter previews do not test physical touch accuracy, the real keyboard, TalkBack or Vivo firmware. Check those on a device before wider use.

## MP-UI-04 · Chat layout and reactions

OneChat 1.7.1 keeps a compact header and places secondary actions under **⋮**. Direct and group chats use inline times, connected bubble runs, subtle wallpaper in light and dark themes and solid black in AMOLED. Sender images and initials reserve the same space. The long-press sheet shows the destination above the emoji, with a lock for a private reaction. Native Telegram sends require confirmation.

The synthetic promo fixtures are `group_dark.png`, `react_picker.png`, `chat_amoled.png` and `chat.png`. Check the heart under Sophie’s message as well as the quick choices in the sheet. Use an Android device to validate emoji fonts, keyboard transitions, larger text, media permissions and scrolling under load.
