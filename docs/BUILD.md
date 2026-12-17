# Building and checking OneChat

See [OneChat upgrade and rollback](ONECHAT.md) for schemas 16 and 17 and the distinction between local and CI signing keys.

## GitHub Actions

[OneChat APK](https://github.com/MightyPotato22/mesa-plus/actions/workflows/ci.yml) runs on branch pushes that change more than Markdown or docs, on pull requests and by manual dispatch. Maintainers can choose **Run workflow → main**. New forks may require enabling Actions first. A newer run on the same ref cancels the previous one.

The [workflow](../.github/workflows/ci.yml) uses a read-only token, pinned action commits and the checked-in Dart lockfile. It analyzes and tests Flutter, verifies TDLib, builds an ARM64 debug APK, checks its signature, OneChat label, application ID, Dart kernel and native libraries, then uploads it and runs Android unit tests. An APK may exist even when Android tests fail. Use a **green run from a reviewed commit**.

1. Sign in to GitHub. Under the run summary, download the artifact named OneChat-arm64-debug followed by the commit and attempt. Retention is 14 days. Rebuild if it has expired.
2. Extract the archive and run `sha256sum -c SHA256SUMS` inside it. Compare the digest to the run summary. On Windows use `Get-FileHash .\OneChat-arm64-debug.apk -Algorithm SHA256`. A digest checks file integrity. Review the source and build provenance separately.
3. On an ARM64 test device, verify with Android build-tools `apksigner verify --print-certs OneChat-arm64-debug.apk` and install with `adb install OneChat-arm64-debug.apk`. Debug identity is `com.mesajmerkezi.mesaj_merkezi.plus.debug`, separate from upstream. CI uses disposable debug signing keys. Different runs may not install over one another. Uninstalling deletes local data. Use a stable local debug key for repeated testing.

No deployment, production signing, Telegram API ID or API hash is needed. The inherited release configuration still uses upstream's application ID and defaults to debug signing without explicit release setup. Do not distribute that variant as OneChat. Before release, choose a unique production ID, review data migration and control signing keys outside CI for untrusted PRs.

## Clean developer build

Use Flutter 3.50.1 stable (Dart 3.14.0), a full JDK 21 with javac, Android command-line tools, platform-tools, SDK platforms 35 and 36, build-tools 36.0.0, NDK 28.2.13676358, curl and unzip. The emoji picker plugin also needs platform 35. Set JAVA_HOME and ANDROID_HOME and put the tools on PATH. Use an ASCII path outside synced folders on Windows. The Gradle distribution is 9.5.0, Android Gradle Plugin 9.3.1 and Kotlin 2.4.20.

```bash
git clone https://github.com/MightyPotato22/mesa-plus.git
cd mesa-plus
flutter doctor -v
sdkmanager "platform-tools" "platforms;android-35" "platforms;android-36" "build-tools;36.0.0" "ndk;28.2.13676358"
flutter doctor --android-licenses
flutter pub get --enforce-lockfile
flutter analyze --no-pub --no-fatal-infos
flutter test --no-pub
bash scripts/tdlib_indir.sh
flutter build apk --debug --target-platform android-arm64 --no-pub
(cd android && ./gradlew :app:testDebugUnitTest --no-daemon)
```

On Windows use `scripts\tdlib_indir.ps1` in PowerShell instead of the Bash installer and run `.\gradlew.bat :app:testDebugUnitTest --no-daemon` in android after building. Flutter generates the ignored Gradle launcher and local.properties. The local APK is at `build/app/outputs/flutter-apk/app-debug.apk`. Reports go under `build/app/reports/tests/`. If dependencies fail, inspect the first network or checksum error. Do not disable TLS, remove a checksum or regenerate the lockfile merely to get a passing build.

For focused work try `flutter test test/people_test.dart` or run `./gradlew :app:testDebugUnitTest --tests '*MessageStoreTest'` from android after setup. Run `actionlint` from the repository root for workflow changes.

## Native dependency and credentials

The complete checkout still needs [upstream TDLib 1.8.68](https://github.com/lemuxon/mesa/releases/tag/tdlib-1.8.68-c15d3f5). Both installers compare its archive with [the pinned digest](../scripts/tdlib.sha256) before replacing the ignored jniLibs and org/drinkless trees. Do not put custom files in those directories. This verifies the selected upstream archive, without independently reproducing the native build.

The separate [TDLib Android workflow](../.github/workflows/tdlib-android.yml) is manual and can publish a library release. It is unnecessary for APK builds. For upgrades review the source commit, OpenSSL and NDK, compare the ABI outputs and Java bindings, and update both installers and digest together. Never silently replace a published tag.

Only for private TDLib testing, obtain your own app credentials from [Telegram](https://my.telegram.org) and set telegram.apiId and telegram.apiHash in ignored android/local.properties. BuildConfig embeds them in that APK. Keep it private. Do not commit credentials, session files, backups, key.properties or keystores.

## Build evidence

Upstream [run 45998209513](https://github.com/lemuxon/mesa/actions/runs/45998209513) passed at 6c91aac. [Run 45999583160](https://github.com/lemuxon/mesa/actions/runs/45999583160) built the APK at the same revision and failed at Robolectric. The failure cause was not established. The inherited CI retained failure reports only.

Mesa Plus [run 49718011969](https://github.com/MightyPotato22/mesa-plus/actions/runs/49718011969) passed on [fc5e24c](https://github.com/MightyPotato22/mesa-plus/commit/fc5e24cc0c7bf46b48a5f43d2cbf67b4c96b46cd) by manual dispatch. Locked dependency resolution, analysis, Flutter tests, TDLib verification, APK build, signature and native library checks, artifact upload and Robolectric all passed. The [first test archive](https://github.com/MightyPotato22/mesa-plus/actions/runs/49718011969/artifacts/16961179959) was downloadable. After it expires, use the workflow link above.

A separate Linux build passed locally with JDK 21, Flutter 3.50.1, the pinned TDLib archive and no Telegram credentials. The local Flutter suite passed 239 tests. Analysis produced 77 informational deprecations. Both workflows passed actionlint 1.7.12. The local manifest and APK checks confirmed min SDK 24, target SDK 36, OneChat Dev, debug signing and ARM64 Flutter and TDLib libraries. Other ABI folders can contain dependencies without the Flutter engine. Treat this as ARM64 only. The two debug-only probe receivers now require the DUMP permission to restrict invocation to privileged callers such as ADB shell.

Budget ample temporary disk space. A clean local build exceeded the available 7.5 GiB volume until intermediates were moved to separate temporary storage. The emoji_picker_flutter plugin still uses the legacy Kotlin Gradle plugin. Check built-in Kotlin compatibility and Flutter Material deprecations before raising Flutter. The Windows installer and physical devices were not tested.

## OneChat 1.3.0 local checks

Local Linux verification for the notification sources increment used Flutter 3.50.1 and JDK 21. The Android package stayed at com.mesajmerkezi.mesaj_merkezi.plus.debug with version code 6. The label is OneChat. The local certificate matched the previous local Ink Blue build. Other builds can have different certificates.

- `flutter test --no-pub -r expanded` passed 251 tests. The welcome and localization tests were run again after the copy edit and all 23 passed.
- `flutter test --no-pub test_screens/promo_test.dart test_screens/screens_test.dart` passed both rendering suites. These use synthetic data.
- `flutter analyze --no-pub --no-fatal-infos` returned success with 79 deprecation notices.
- `./gradlew :app:robolectricJars` prepared the dependencies. The full Android suite passed 204 tests using `./gradlew :app:testDebugUnitTest -x :app:robolectricJars -Ptarget-platform=android-arm64 --max-workers=2` with the prepared jars. Temporary build caches and intermediates used extra storage to fit the local filesystem.
- `flutter build apk --debug --target-platform android-arm64 --no-pub` succeeded. Android build-tools 36 verified the signature and label. ZIP integrity, Flutter kernel and ARM64 Flutter and TDLib libraries were checked. Other TDLib ABIs are bundled, but this APK only includes the ARM64 Flutter runtime.
- Both workflows passed actionlint. No hosted Actions run for this revision, hardware install, real account test, power measurement or Vivo validation is claimed.

## OneChat 1.3.1 compact inbox checks (MP-UI-02)

On the local Linux branch, `flutter test --no-pub --concurrency=2 -r expanded test_screens/promo_test.dart test_screens/screens_test.dart test/` passed 255 checks, including the two screenshot runners. The compact navigation test uses a 320 logical pixel viewport and synthetic WhatsApp and OLX data. The screenshots use demo conversations and fake services. Both AMOLED screenshots had black backgrounds at the sampled blank pixel (4, 400). The standard dark inbox had RGB (21, 24, 29) at the same point.

`flutter analyze --no-pub --no-fatal-infos` succeeded with 79 informational deprecation notices. No Android service or database code changed. Native unit tests were not repeated for this UI increment. On-device rendering and navigation remain unverified. See [UI review](UI_REVIEW.md) for reproduction and device checks.

## OneChat 1.4.0 reaction and WhatsApp history checks (MP-07)

- `flutter test --no-pub --concurrency=2 -r expanded test_screens/promo_test.dart test_screens/screens_test.dart test/` passed 263 checks. The demo renderer produces `build/promo/reactions.png` and `build/promo/history_preview.png`. Both use synthetic data.
- `flutter analyze --no-pub --no-fatal-infos` succeeded with 81 deprecation notices. Flutter also warns that the emoji picker plugin needs a future Kotlin build migration.
- From android, `./gradlew :app:robolectricJars --max-workers=2` prepared dependencies. `./gradlew :app:testDebugUnitTest -x :app:robolectricJars -Ptarget-platform=android-arm64 --max-workers=2` passed 206 checks, including invalid destinations, a stale cutoff and repeated messages.
- `flutter build apk --debug --target-platform android-arm64 --no-pub` built version 1.4.0-debug (8). Verified package, label, signature, ZIP integrity, Flutter kernel, ARM64 Flutter and TDLib libraries. The local certificate matched the previous local 1.3.1 APK. CI and other installations may use different keys.
- Pending device work includes the Android document picker, an in-place upgrade with a backup, source-specific alerts and reaction formats, and background recovery on Vivo. Test overlapping exports with fictional messages before using personal data. No hosted CI or physical phone run is claimed for this revision.

## OneChat 1.5.0 • user steps 5–7

Local branch `onechat/phone-and-texts`. See [Phone & SMS](PHONE.md) for role, permission and carrier limitations.

- `flutter test --no-pub --concurrency=2 -r expanded test_screens/promo_test.dart test_screens/screens_test.dart test/` passed 266 checks. Includes denial, explicit linking and unlinking, exact number separation, chat history and cancelling an SMS confirmation. Synthetic previews are in build/promo/phone_contacts.png and phone_timeline.png.
- `flutter analyze --no-pub --no-fatal-infos` succeeded with 83 deprecation notices.
- From android, `./gradlew :app:robolectricJars --max-workers=2` prepared dependencies. The first run ran out of temporary storage. After moving build caches and intermediates to temporary storage, `./gradlew :app:testDebugUnitTest -x :app:robolectricJars -Ptarget-platform=android-arm64 --max-workers=2` passed 209 checks. Native additions cover number validation, contact fingerprints and multipart status aggregation.
- `flutter build apk --debug --target-platform android-arm64 --no-pub` built OneChat 1.5.0-debug (9). Verified ZIP integrity, label, package, merged Telecom manifest entries and permissions, Flutter kernel and native libraries. The APK signature matches the previous local 1.4.0 build. No hosted Actions run, hardware install, live provider, carrier or OEM validation is claimed.

## OneChat 1.6.0 • MP-07 history migration

For the single-ABI debug build use `ONECHAT_ARM64=1 flutter build apk --debug --target-platform android-arm64 --no-pub` after the normal setup. The switch enables compressed JNI libraries that Android extracts during installation. It is optional and does not change standard CI or release signing. Compare the certificate to the installed APK before attempting an upgrade.

- In android, `ONECHAT_ARM64=1 ./gradlew :app:robolectricJars --max-workers=2` followed by `ONECHAT_ARM64=1 ./gradlew :app:testDebugUnitTest -x :app:robolectricJars -Ptarget-platform=android-arm64 --max-workers=2` passed 211 tests. Includes multi-chat rollback, repeated messages, notification routing isolation and bounded ZIP handling.
- `flutter test --no-pub -r expanded test/migration_test.dart test/whatsapp_export_test.dart test/l10n_test.dart` passed 26 checks. The demo screenshot runner writes build/promo/migration.png using synthetic chats.
- `flutter test --no-pub --concurrency=2 -r expanded test_screens/promo_test.dart test_screens/screens_test.dart test/` passed 269 checks. After changing the inbox to show saved chats without notification access, the same command with `test/inbox_service_warning_test.dart test/migration_test.dart test/redesign_test.dart` passed 27 checks, including the new regression test.
- `flutter analyze --no-pub --no-fatal-infos` succeeded with 85 deprecation notices. The final incremental build succeeded when run separately after a memory-constrained parallel attempt stopped the Gradle daemon.
- Verified OneChat 1.6.0-debug (10), ARM64 only, 76,854,678 bytes. Checked APK integrity, v2 signature matching the prior local signing certificate, manifest, native libraries and packaged Flutter screens. Local APK SHA-256 `3ba4a22b351e82b7535b66902ac54f8c01fb15812ba76958e4ee74f4f5c67f6f`. No hosted Actions run or physical device test. The Android picker, upgrade, backup restore, import replay and OriginOS behavior still require device verification.

## OneChat 1.7.0 • MP-UI-03

- From android, `ONECHAT_ARM64=1 ./gradlew :app:robolectricJars --max-workers=2` and `ONECHAT_ARM64=1 ./gradlew :app:testDebugUnitTest -x :app:robolectricJars -Ptarget-platform=android-arm64 --max-workers=2` passed 216 checks. Two early attempts exhausted local scratch storage while preparing the jars and running Robolectric. The successful run used temporary cache space and a local Gradle init script to set java.io.tmpdir for test workers. Checks include duplicate replay, other-package exclusion, WhatsApp channel recognition and OLX defaults.
- Focused Flutter tests covered chat type and app combinations, bar persistence, import navigation and coalescing 30 changes. After prioritizing WhatsApp and OLX, the narrow-screen test now swipes through the row to reach OLX and back to All. The OLX shortcut test records the session ID passed to the web channel using synthetic data.
- `flutter analyze --no-pub --no-fatal-infos` succeeded with 85 deprecation notices. `flutter test --no-pub --concurrency=3 -r expanded test_screens/promo_test.dart test_screens/screens_test.dart test/` passed 274 checks on the final revision. Reviewed synthetic renders in build/promo/inbox_dark.png, inbox_bottom.png and import_guide.png.
- `ONECHAT_ARM64=1 flutter build apk --debug --target-platform android-arm64 --no-pub` built OneChat 1.7.0-debug (11), 76,869,214 bytes. Verified ARM64 libraries, ZIP integrity, label, package, manifest and v2 signature matching 1.6.0. Checked the inbox source in the packaged kernel and OLX route in the Android bytecode. SHA-256 `b21a25a793f6026b2a0a884abd9e3e8a557fccb33244f4460aefe5e4f41e1e72`. No hosted Actions run, hardware performance measurement, Vivo validation or signed-in OLX test.

## OneChat 1.7.1 • MP-UI-04

- `flutter test --no-pub --concurrency=2 -r expanded test/redesign_test.dart test/handoff_test.dart test/l10n_test.dart` passed 43 focused checks. The final `flutter test --no-pub --concurrency=3 -r expanded test_screens/promo_test.dart test_screens/screens_test.dart test/` passed 280 tests. Reviewed the four synthetic [chat and reaction fixtures](UI_REVIEW.md). The first preview showed a missing heart glyph on the chip. The rerender uses the theme’s body style and shows the emoji.
- `flutter analyze --no-pub --no-fatal-infos` reported 85 deprecation notices, no warnings or errors.
- From android, `ONECHAT_ARM64=1 ./gradlew :app:testDebugUnitTest -x :app:robolectricJars -Ptarget-platform=android-arm64 --max-workers=2` passed 222 tests using separately prepared Robolectric jars and the same temporary storage setup as 1.7.0. Tests cover the SQLite 16 to 17 upgrade, encrypted reaction restore, wrong conversation keys, group icons, typed Messenger context and visible notification replay. No physical device, signed-in provider or hosted Actions run was used.
- Flutter warns that the pinned emoji_picker_flutter plugin still applies the Kotlin Gradle plugin. Check built-in Kotlin compatibility before a Flutter SDK upgrade.
- `ONECHAT_ARM64=1 flutter build apk --debug --target-platform android-arm64 --no-pub` built OneChat 1.7.1-debug (12), 76,891,834 bytes. Verified the package, label, ARM64 libraries, ZIP integrity, v2 signature, Flutter kernel and Android classes. The signer and requested permissions match the previous local APK. SHA-256 `3d37fa01207699704b458698725fc6f1c0705b960201adb4b9706b1f12981cca`.
