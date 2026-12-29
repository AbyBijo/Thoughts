<div align="center">

<img src="docs/icon.png" width="112" alt="Thoughts app icon — light lines and a mint dot on deep green" />

# Thoughts

### The thought you almost lost.

**A private notebook for Android that lives entirely on your phone.**
Catch a thought in two seconds. Find it years later.
No account. No cloud. No analytics. No AI reading over your shoulder.

[![Version](https://img.shields.io/badge/version-2.6.0-35685C)](https://github.com/AbyBijo/Thoughts/releases/tag/v2.6.0)
[![Android](https://img.shields.io/badge/Android-7.0%2B-35685C)](#download)
[![On-device only](https://img.shields.io/badge/data-on--device%20only-35685C)](#privacy)
[![License](https://img.shields.io/badge/license-MIT%20NON--AI-35685C)](LICENSE)

[**⬇ Download Thoughts v2.6.0**](https://github.com/AbyBijo/Thoughts/releases/download/v2.6.0/Thoughts-arm64-v8a.apk)
&nbsp;·&nbsp;
[**Visit the webpage**](https://abybijo.github.io/Thoughts/)
&nbsp;·&nbsp;
[**All releases**](https://github.com/AbyBijo/Thoughts/releases)

</div>

---

## Why Thoughts exists

You know the moment. It arrives at 2 a.m., halfway through a lecture,
in the middle of prayer, on a bus watching the road go by — a line, an
idea, a decision suddenly clear. You tell yourself *I'll remember this.*
By morning, it's gone.

Thoughts exists for that exact moment. Open it, write it down in
seconds, close it. The thought is safe — on your phone, under your
control, waiting for the day it matters again.

> Some apps want your attention. Thoughts only wants to give your
> thoughts back to you.

## Download

Requires **Android 7.0 (API 24) or newer**. Thoughts is not on the Play
Store yet; this GitHub Release is the official download.

| File | Who it's for | Signed |
|---|---|---|
| [**Thoughts-arm64-v8a.apk**](https://github.com/AbyBijo/Thoughts/releases/download/v2.6.0/Thoughts-arm64-v8a.apk) | **Most modern phones — start here** (64-bit ARM) | ✅ Release key |
| [Thoughts-armeabi-v7a.apk](https://github.com/AbyBijo/Thoughts/releases/download/v2.6.0/Thoughts-armeabi-v7a.apk) | Older 32-bit ARM phones | ✅ Release key |
| [Thoughts-x86_64.apk](https://github.com/AbyBijo/Thoughts/releases/download/v2.6.0/Thoughts-x86_64.apk) | Emulators and Chromebooks | ✅ Release key |
| [Thoughts-universal.apk](https://github.com/AbyBijo/Thoughts/releases/download/v2.6.0/Thoughts-universal.apk) | Every ABI in one file, larger — the fallback if unsure | ✅ Release key |
| [Thoughts-debug.apk](https://github.com/AbyBijo/Thoughts/releases/download/v2.6.0/Thoughts-debug.apk) | ⚠️ **Testing/development only — not for normal use** (see below) | Debug key |
| [sha256sums.txt](https://github.com/AbyBijo/Thoughts/releases/download/v2.6.0/sha256sums.txt) | SHA-256 checksums for all five APKs | — |

Not sure which file? Download **Thoughts-arm64-v8a.apk**; if Android
refuses it as incompatible, use **Thoughts-universal.apk**. Full notes
are on the [**v2.6.0 Release**](https://github.com/AbyBijo/Thoughts/releases/tag/v2.6.0) page.

> ⚠️ **About Thoughts-debug.apk:** this is a debug build for testing
> and development. It is debug-signed, larger, slower, and — unlike the
> release builds — carries Flutter's debug internet permission. It
> installs **side-by-side** as *Thoughts Debug*
> (`com.thoughts.app.debug`) with its own separate data, so it never
> touches your real Thoughts app. **Do not use it as your notebook.**
> Everyone else: use a signed release APK above.

### Install

1. Download the APK for your device.
2. Open it. Android will ask whether your browser may install apps —
   allow it for this install.
3. Tap **Install**. No account, no setup beyond your name.

### Update

Install the new signed APK over your existing signed Thoughts 2.x
build — your thoughts and settings stay. (If Android refuses because
the signature differs, you have a differently-signed build: export a
backup first, then uninstall and install fresh.)

### Coming from Thoughts 1.5.1

Welcome back. The package name changed
(`com.abybijo.thoughts` → `com.thoughts.app`), so 2.x installs as a new
app — your notes move across in one step:

1. In old Thoughts: Settings → Backup → **Export backup**
2. Install Thoughts 2.6.0
3. In new Thoughts: Settings → Backup → **Import backup**, pick that file

Favorites, dates, edits and Recently deleted all come across.

## Features

| | |
|---|---|
| **Catch** | Composer first, always — optional heading, word count, **draft autosave** (a half-written thought survives closing the app), Markdown toolbar and rendering with tappable links, share text in from any app, "New thought" launcher shortcut, long thoughts collapse gracefully |
| **Find again** | Search with live match highlighting, `#tags` that become filter chips as you write, filters (favorites / pinned / heading / link), **pin** a thought so it stays on top while the rest scrolls, and a quiet **Resurface** card ("On this day / Revisit") — no streaks, no points, no gamification |
| **Keep safe** | On-device storage with atomic writes, optional **app lock** (PIN kept only as a salted PBKDF2 hash, fingerprint/face unlock with PIN fallback, blurred recents), **encrypted backup** (AES-256-GCM, PBKDF2-HMAC-SHA256, 120,000 iterations), plain JSON backup/import that merges by ID and includes Recently deleted, readable text export, Undo + Recently deleted for mistakes |
| **Make it yours** | Warm low-glare light theme and deep green dark theme, Serif / Sans / Mono or **your own imported TTF/OTF typeface**, **greeting customization** (your words for your hours, with alignment, size, typeface, weight and live preview), text size, show-time, haptics, reduce-motion and confirm-before-delete preferences |
| **Feel** | **Magnetic swipe** — pull a card and it stretches with your finger, detaches with a pop and a double haptic past the threshold, re-attaches if you drag back, springs home if released early. Native haptics you actually feel, spring motion throughout, sheets that ride above the keyboard, reduce-motion respected |

### Moments it was made for

| The moment | How Thoughts catches it |
|---|---|
| **2 a.m., half asleep**, an idea too good to lose | Draft autosave — fall asleep mid-thought; it's still there in the morning |
| **In class**, one sentence makes the topic click | Tag it `#exam`; the filter chip finds it the night before the test |
| **After prayer or a homily**, a line that stayed with you | Star it; a year later, *On this day* quietly brings it back |
| **Someone says something** you never want to forget | Share it straight into Thoughts, or long-press the icon → *New thought* |
| **Weighing a decision** that keeps circling | Pin it to the top, in sight while everything else scrolls |
| **A private reflection** nobody else should read | App lock, plus an encrypted backup only your passphrase opens |
| **You deleted something by mistake** | Undo, and Recently deleted keeps it until *you* empty it |

## Privacy

Thoughts was built on a simple conviction: **your inner life is not
data.** There is no account to create, no server to trust, no analytics
SDK, no advertising, and no AI feature — by design, not by omission.

The release app requests exactly two permissions:

| Permission | Why |
|---|---|
| `USE_BIOMETRIC` | Optional fingerprint/face unlock for the app lock |
| `VIBRATE` | Native haptic feedback (gated by the in-app toggle) |

There is **no internet permission** in the release builds — the app
works fully offline because there is nothing for it to phone home to.
Your thoughts are stored only on your device (`allowBackup=false`, so
Android cloud backup excludes them too). If you back up, *you* choose
the file and *you* hold the passphrase. Nobody else can read it —
including the developer.

## Backup & encryption

- **Plain backup** — JSON export/import, merges by ID (importing the
  same backup twice never duplicates), includes Recently deleted, and
  still reads backups from Thoughts 1.5.1.
- **Encrypted backup** — sealed with AES-256-GCM; the key is derived
  from your passphrase with PBKDF2-HMAC-SHA256 (120,000 iterations).
  A wrong passphrase fails cleanly. A forgotten passphrase cannot be
  recovered — not by you, not by us. Keep it somewhere safe.
- **Text export** — a readable copy of your active thoughts, any time.

Backup is manual by design: export one now and then, especially before
changing phones.

## Honest limits

- No cloud sync, accounts, attachments or AI — deliberate, permanent
  choices, not missing features.
- Biometric unlock needs Android 9+ and a secure lock screen; the PIN
  always works as fallback.
- An encrypted backup cannot be recovered without its passphrase.
- Thoughts is verified by CI (analysis, unit and widget tests, signed
  APK packaging with certificate checks) and on the developer's phone;
  some paths — biometrics on varied hardware, share-intent from every
  app — are still being proven across devices. Found a problem?
  [Open an issue](https://github.com/AbyBijo/Thoughts/issues) — it's a gift.

## Build from source

Pinned toolchain (what CI uses):

| Tool | Version |
|---|---|
| Flutter | 3.50.3 (stable) |
| JDK | 17 (Temurin) |
| Gradle | 9.5.0 |
| Android Gradle Plugin | 9.3.1 |
| compileSdk / targetSdk | 37 |
| minSdk | 24 (Android 7.0) |

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release            # universal
flutter build apk --release --split-per-abi
flutter build apk --debug              # side-by-side "Thoughts Debug"
```

The Gradle wrapper jar is binary and not committed; generate it once
with `gradle wrapper --gradle-version 9.5.0` inside `android/`
(CI does this automatically). Note: `flutter pub get` must run before
any Gradle invocation — it creates `android/local.properties`, which
`settings.gradle.kts` reads.

Release signing: `android/key.properties` is never committed. CI writes
it from the `android-release` environment secrets and **fails before
building if any secret is missing**, then verifies every release APK's
certificate — a release asset is never silently debug-signed. Locally,
without `key.properties`, release builds fall back to the debug key for
development only.

There are **zero third-party Dart dependencies**.

## Architecture

```
lib/
  main.dart        UI: home, composer, settings, greeting & About pages
  app_state.dart   state, persistence (atomic JSON), backup/import
  core.dart        models, settings, greeting/tag logic
  crypto.dart      pure-Dart SHA-256, PBKDF2, AES-256-GCM
  platform.dart    Dart side of the native channel
  ui_kit.dart      motion tokens, sheets, magnetic swipe, haptics
android/app/src/main/kotlin/com/thoughts/app/
  MainActivity.kt  SAF file pick/save, share, links, biometrics,
                   native vibration — framework APIs only
test/              unit + widget tests (crypto vs published vectors)
docs/              webpage (index.html), icon, release notes
```

File picking/saving, sharing, links and biometrics are implemented
natively over the Storage Access Framework and framework APIs — no
plugins. Cryptography is pure Dart in `lib/crypto.dart`, tested
against published FIPS-197 / NIST GCM vectors.

<details>
<summary>Device test checklist (for contributors)</summary>

1. Install `Thoughts-arm64-v8a.apk`; onboarding asks your name
2. Write a thought with a heading and a `#tag`; check the stamp,
   tag chip, and word count
3. Kill the app mid-draft; reopen — the draft is still there
4. Long-press a thought: edit, copy, share, favorite, pin, delete;
   Undo the delete
5. Swipe right (favorite) and left (delete) — feel the detach
6. Export a plain backup, delete all, import — everything returns
7. Export an encrypted backup; import with a wrong passphrase
   (clean error), then the right one
8. Import a 1.5.1 backup — notes, favorites and trash arrive
9. Set a PIN, enable app lock, background the app, reopen — locked;
   recents shows a blurred preview
10. Share text from another app into Thoughts; long-press the
    launcher icon for "New thought"

</details>

## About

Thoughts 2.6.0 is a complete Flutter rebuild of Thoughts 1.5.1,
keeping its quiet green identity and its backup format. Designed and
built by [**Aby Bijo**](https://github.com/AbyBijo) — a student who
believes software should serve a person's inner life, not harvest it.

If Thoughts keeps even one idea safe for you — one 2 a.m. line you
would otherwise have lost — a ⭐ on this repo helps another person
find it. That's all. No newsletter, no funnel.

**Support:** [Buy me a coffee](https://www.buymeacoffee.com/AbyBijo) ·
[LinkedIn](https://www.linkedin.com/in/aby-bijo-102359282) ·
[Webpage](https://abybijo.github.io/Thoughts/)

## License

Thoughts is licensed under the [MIT NON-AI License](LICENSE) —
Copyright (c) 2026 Aby Bijo. You may use, copy, modify and distribute
the code under MIT terms, with one addition: the code may not be used
to train or improve AI/ML models, and may not be included in any
AI-training dataset.

---

<div align="center">

**Thoughts** · The thought you almost lost. ·
[Download](https://github.com/AbyBijo/Thoughts/releases/download/v2.6.0/Thoughts-arm64-v8a.apk) ·
[Webpage](https://abybijo.github.io/Thoughts/) ·
[Releases](https://github.com/AbyBijo/Thoughts/releases) ·
[Issues](https://github.com/AbyBijo/Thoughts/issues)

*Catch your thoughts. Revisit anytime.*

</div>
