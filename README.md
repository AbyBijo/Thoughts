# Thoughts

<img src="docs/icon.png" width="96" alt="Thoughts icon" />

**Catch your thoughts. Revisit anytime.**

A private, on-device notebook for Android. No account, no cloud, no
analytics — everything you write stays on your phone.

Thoughts 2.6.0 is a complete Flutter rebuild of Thoughts 1.5.1,
keeping its quiet green identity and its backup format, while
adding the features and feel a daily notebook deserves. The 2.5
update added greeting customization, an importable custom
typeface, a warmer low-glare light theme, and fixes for sheet
keyboard handling and deleted-note persistence. The 2.6 update
gives greeting customization and About their own pages, adds a
magnetic-detachment swipe, native haptics that are actually
felt, and declutters Settings and the composer.

- Package: `com.thoughts.app`
- Version: 2.6.0
- Minimum Android: 7.0 (API 24)

## Features

### Writing
- Composer with optional heading, word count, and a Markdown toolbar
  (bold, italic, strike, code, heading, list, quote, link, #tag)
- **Draft autosave** — a half-written thought survives closing the app
- Markdown rendering: emphasis, headings, lists, quotes, code,
  dividers, and tappable links (can be turned off)
- Long thoughts collapse after 12 lines with Show more / Show less
- Edit any thought in place; edited stamp shown under the date

### Finding
- Search with live match highlighting
- Filters: favorites, pinned, has heading, has link
- **Tags** — write `#idea` in a thought and a filter chip appears
- **Pin** a thought to keep it at the top
- **Resurface** — a quiet "On this day / Revisit" card. No streaks,
  no gamification

### Keeping
- Favorites, copy with check feedback, share any thought
- **Share into Thoughts** from any app; "New thought" launcher shortcut
- Swipe right to favorite, swipe left to delete, **Undo** after deleting
- Recently deleted with per-thought Restore and Empty
- Delete all moves everything to Recently deleted, never erases

### Privacy
- Everything on-device only; atomic local storage
- Optional **app lock**: PIN (stored only as a salted PBKDF2 hash),
  fingerprint/face unlock with PIN fallback, recents blur while locked
- **Encrypted backup**: AES-256-GCM with a passphrase
  (PBKDF2-HMAC-SHA256, 120,000 iterations), alongside plain JSON
- JSON backup/import merges by ID and includes Recently deleted;
  version 1 backups from older Thoughts still import
- Readable text export of active thoughts

### Feel
- Spring motion on every touch: press-scale buttons, animated list,
  morphing send/copy icons, popping stars, draggable sheets,
  theme cross-fade, swipe actions with haptics
- System / Light / Dark themes (warm, low-glare light palette),
  Serif / Sans / Mono typefaces plus your own imported
  **custom TTF/OTF typeface**, kept on-device until you delete it
- **Greeting customization**: time-based greeting periods with
  your own hours and words (`{name}` placeholder), greeting size,
  live preview in Settings
- Text size, show-time, haptics, reduce-motion and
  confirm-before-delete preferences

## Coming from Thoughts 1.5.1

The package name changed (`com.abybijo.thoughts` → `com.thoughts.app`),
so 2.x installs as a new app and cannot read the old app's private
storage. Your notes move in one step:

1. In old Thoughts: Settings → Backup → **Export backup**
2. Install Thoughts 2.6.0
3. In new Thoughts: Settings → Backup → **Import backup**, pick that file

Favorites, dates, edits and Recently deleted all come across.

## Download

CI builds four APKs on every push (GitHub Actions → latest run →
Artifacts):

- `Thoughts-phone-arm64.apk` — recommended for most phones
- `Thoughts-armeabi-v7a.apk` — older 32-bit ARM phones
- `Thoughts-x86_64.apk` — x86_64 devices and emulators
- `Thoughts-universal.apk` — all architectures

These are release builds signed with the Thoughts release key.
Signing secrets live in the `android-release` GitHub Environment
(`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`,
`ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`), entered by the owner
through the GitHub website; CI fails before building if any is
missing, so a CI APK is never silently debug-signed. No GitHub
Release is published by the CI workflow yet.

## Build from source

Requires Flutter 3.50.3 (stable) and JDK 17.

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

There are no third-party Dart dependencies. File picking/saving,
sharing, links and biometrics are implemented natively in
`MainActivity.kt` over the Storage Access Framework and framework
APIs; cryptography (SHA-256, PBKDF2, AES-256-GCM) is pure Dart in
`lib/crypto.dart` and tested against published vectors.

The Gradle wrapper jar is binary and not committed; generate it once
with `gradle wrapper --gradle-version 9.5.0` inside `android/`
(CI does this automatically).

## Honest limitations

- No cloud sync, accounts, attachments or AI — by design
- Biometric unlock needs Android 9+ and a secure lock screen;
  the PIN always works as fallback
- Encrypted backups cannot be recovered without the passphrase
- Device testing is still outstanding for: biometric prompt on real
  hardware, share-intent from other apps, launcher shortcut, and
  recents blur. CI proves compile, analysis, unit/widget tests and
  APK packaging only

## Device test checklist

1. Install `Thoughts-phone-arm64.apk`; onboarding asks your name
2. Write a thought with a heading and a `#tag`; check the stamp,
   tag chip, and word count
3. Kill the app mid-draft; reopen — the draft is still there
4. Long-press a thought: edit, copy, share, favorite, pin, delete;
   Undo the delete
5. Swipe right (favorite) and left (delete)
6. Export a plain backup, delete all, import — everything returns
7. Export an encrypted backup; import with a wrong passphrase
   (clean error), then the right one
8. Import a 1.5.1 backup — notes, favorites and trash arrive
9. Set a PIN, enable app lock, background the app, reopen — locked;
   recents shows a blurred preview
10. Share text from another app into Thoughts; long-press the
    launcher icon for "New thought"

## About

Designed and built by [Aby Bijo](https://github.com/abybijo).

## License

Thoughts is licensed under the [MIT NON-AI License](LICENSE) —
Copyright (c) 2026 Aby Bijo. You may use, copy, modify and distribute
the code under MIT terms, with one addition: the code may not be used
to train or improve AI/ML models, and may not be included in any
AI-training dataset.
