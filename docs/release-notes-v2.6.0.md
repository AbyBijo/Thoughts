# Thoughts v2.6.0 — The thought you almost lost

**A private notebook for Android that lives entirely on your phone.**
No account. No cloud. No analytics. No AI reading over your shoulder.
Just you, and the thought you almost lost.

You know the moment. It arrives at 2 a.m., halfway through a lecture,
in the middle of prayer, on a bus watching the road go by — a line, an
idea, a decision suddenly clear. You tell yourself *I'll remember this.*
By morning, it's gone. Thoughts exists for that exact moment: open it,
write it down in seconds, close it. The thought is safe — on your
phone, under your control, waiting for the day it matters again.

## Highlights

### Catch
- Composer first, always — heading if you want one, plain text if you don't
- **Draft autosave**: a half-written thought survives closing the app
- Markdown toolbar and clean Markdown rendering with tappable links
- Share text into Thoughts from any app; "New thought" launcher shortcut

### Find again
- Search with live match highlighting, `#tags` that become filter chips
- **Pin** the one thought that must stay on top while the rest scrolls
- **Resurface** — a quiet "On this day / Revisit" card that returns an
  old thought to you. No streaks, no points, no gamification.

### Keep safe
- Everything stored **only on your device**, with atomic writes
- Optional **app lock**: PIN plus fingerprint/face unlock with PIN fallback
- **Encrypted backup** — AES-256-GCM sealed with your passphrase
- Plain JSON backup/import (merges by ID, includes Recently deleted);
  backups from Thoughts 1.5.1 still import

### Make it yours
- Warm, low-glare light theme and a deep green dark theme
- Serif / Sans / Mono, or **import your own TTF/OTF typeface**
- **Greeting customization** on its own page: your own words for your
  own hours, with alignment, size, typeface and weight controls

### Feel
- **Magnetic swipe**: pull a card and it stretches with your finger;
  cross the threshold and it detaches with a pop and a double haptic —
  drag back and it re-attaches. Release early and it springs home.
- **Native haptics** you actually feel — a tick, a thud, a success double
- Spring motion throughout, reduce-motion respected

## Download

| File | For | Signed |
|---|---|---|
| **Thoughts-arm64-v8a.apk** | **Most modern phones — start here** (64-bit ARM) | ✅ Release key |
| Thoughts-armeabi-v7a.apk | Older 32-bit ARM phones | ✅ Release key |
| Thoughts-x86_64.apk | Emulators and Chromebooks | ✅ Release key |
| Thoughts-universal.apk | Every ABI in one file, larger — the fallback if unsure | ✅ Release key |
| Thoughts-debug.apk | ⚠️ **Testing/development only — not for normal use** | Debug key |
| sha256sums.txt | SHA-256 checksums for all five APKs | — |

Requires **Android 7.0 (API 24) or newer**. The four release APKs are
signed with the Thoughts release key and certificate-verified in CI —
never debug-signed.

> ⚠️ **Thoughts-debug.apk** is a debug build for testing and
> development: debug-signed, larger, slower, and carrying Flutter's
> debug internet permission (the release builds have none). It
> installs **side-by-side** as *Thoughts Debug*
> (`com.thoughts.app.debug`) with its own separate data, so it never
> touches your real Thoughts app. Do not use it as your notebook —
> download a signed release APK above instead.

## Install

1. Download **Thoughts-arm64-v8a.apk** above (or the file for your device)
2. Open it. Android will ask whether your browser may install apps —
   allow it for this install
3. Tap **Install**. Done — no account, no setup beyond your name

Updating from an earlier signed Thoughts 2.x build? Install over it;
your thoughts and settings stay. (If Android refuses because the
signature differs, you have a differently-signed build — export a
backup first, then uninstall and install fresh.)

**Coming from Thoughts 1.5.1?** The package name changed
(`com.abybijo.thoughts` → `com.thoughts.app`), so 2.6.0 installs as a
new app. Move your notes in one step: in old Thoughts, Settings →
Backup → **Export backup**; then in new Thoughts, Settings → Backup →
**Import backup**. Favorites, dates, edits and Recently deleted all
come across.

## Privacy

Your inner life is not data. Thoughts has no account, no server, no
analytics, no advertising and no AI feature — and it doesn't even
request the internet permission, so there is nothing for it to phone
home to. If you back up, *you* choose the file and *you* hold the
passphrase. Nobody else can read it — including the developer.

## Honest limits

- No cloud sync, accounts, attachments or AI — deliberate, permanent
  choices. **Backup is manual**: export one now and then, especially
  before changing phones. An encrypted backup cannot be recovered
  without its passphrase.
- Biometric unlock needs Android 9+ and a secure lock screen; the PIN
  always works as fallback.
- Not on the Play Store yet — this GitHub Release is the official download.

## License

Thoughts is licensed under the
[MIT NON-AI License](https://github.com/AbyBijo/Thoughts/blob/main/LICENSE) —
Copyright (c) 2026 Aby Bijo. MIT freedom, with one addition: the code
may not be used to train or improve AI/ML models, nor included in any
AI-training dataset.

---

Designed and built by **Aby Bijo**. If Thoughts keeps even one idea
safe for you — one 2 a.m. line you would otherwise have lost — a ⭐ on
the repo helps another person find it. That's all. No newsletter, no funnel.

*Catch your thoughts. Revisit anytime.*
