# Mesa Plus interface review

Reviewed the Flutter UI at de8e433 using synthetic conversations. The design review used [Unslop by Damir Sokolovsky](https://github.com/heydamir/unslop/tree/896748a3220f50b16070b065941d9abba9e9b4f3/skills/unslop) (CC BY 4.0). The skill is a development aid, with no Android runtime dependency.

## Reproducing the screens

After [Flutter setup](BUILD.md), run the screenshot suites from the repository root.

```bash
flutter test --no-pub test_screens/screens_test.dart test_screens/promo_test.dart
```

Look in build/screens for Turkish, English and Arabic views and build/promo for English examples. These tests read Roboto and Material Icons from the resolved Flutter SDK. On Linux, install the Noto Color Emoji and DejaVu Sans fonts or set MESA_EMOJI_FONT and MESA_ARABIC_FONT to suitable TrueType files. Windows defaults to Segoe UI Emoji and Segoe UI. Other platforms should supply both paths. Use fictional accounts only.

## Findings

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
