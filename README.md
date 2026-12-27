<div align="center">

<img src="docs/icon.png" width="112" alt="Thoughts app icon — light lines and a mint dot on deep green" />

# Thoughts

### Catch your thoughts. Revisit anytime.

**A private notebook for Android that lives entirely on your phone.**
No account. No cloud. No analytics. No AI reading over your shoulder.
Just you, and the thought you almost lost.

[**Visit the Thoughts webpage →**](https://abybijo.github.io/Thoughts/)

`Android 7.0+` · `Version 2.6.0` · `On-device only` · `MIT NON-AI License`

</div>

---

## The thought you almost lost

You know the moment. It arrives at 2 a.m., halfway through a lecture,
in the middle of prayer, on a bus watching the road go by — a line, an
idea, a decision suddenly clear. You tell yourself *I'll remember this.*
By morning, it's gone.

Thoughts exists for that exact moment. Open it, write it down in
seconds, close it. The thought is safe — on your phone, under your
control, waiting for the day it matters again.

> Some apps want your attention. Thoughts only wants to give your
> thoughts back to you.

## Moments Thoughts was made for

| The moment | How Thoughts catches it |
|---|---|
| **2 a.m., half asleep**, an idea too good to lose | Draft autosave — start writing, fall asleep, the half-written thought is still there in the morning |
| **In class**, one sentence makes the whole topic click | Write it with a `#exam` tag; the filter chip finds it again the night before the test |
| **After prayer or a homily**, a line that stayed with you | Star it as a favorite; a year later, *On this day* quietly brings it back |
| **Someone says something** you never want to forget | Share it straight into Thoughts from any app, or long-press the icon → *New thought* |
| **Weighing a decision** that keeps circling in your head | Pin the thought to the top, where it stays in sight while everything else scrolls |
| **A poem, a story, a project** begins as one line | Markdown toolbar and long-form writing that collapses gracefully past 12 lines |
| **On the road**, an observation about a place or a person | One tap in, one tap out — the composer is the first thing you see |
| **Gratitude**, on an ordinary day | Search finds every `#grateful` you ever wrote, highlighted, in a second |
| **A private reflection** nobody else should ever read | Optional app lock with PIN and fingerprint, plus an encrypted backup only your passphrase can open |
| **You deleted something by mistake** | Undo is right there, and Recently deleted keeps it recoverable until *you* empty it |

## What it does, in the order life happens

### Catch
- Composer first, always — heading if you want one, plain text if you don't
- **Draft autosave**: a half-written thought survives closing the app, always
- Markdown toolbar (bold, italic, strike, code, heading, list, quote, link, #tag)
  and clean Markdown rendering with tappable links
- **Share into Thoughts** from any app; "New thought" launcher shortcut
- Word count while you write; long thoughts collapse with Show more / less

### Find again
- Search with live match highlighting
- `#tags` you invent as you write become filter chips automatically
- Filters for favorites, pinned, has heading, has link
- **Pin** the one thought that must stay on top while the rest scrolls
- **Resurface** — a quiet "On this day / Revisit" card that returns an old
  thought to you. No streaks, no points, no gamification. Just memory.

### Keep safe
- Everything stored **only on your device**, with atomic writes so a
  crash or dead battery can't tear a thought in half
- Optional **app lock**: PIN (kept only as a salted PBKDF2 hash),
  fingerprint/face unlock with PIN fallback, blurred recents preview
- **Encrypted backup** — AES-256-GCM sealed with your passphrase
  (PBKDF2-HMAC-SHA256, 120,000 iterations)
- Plain JSON backup/import that merges by ID and includes Recently
  deleted; backups from Thoughts 1.5.1 still import
- Readable text export of your active thoughts, any time

### Make it yours
- Warm, low-glare light theme and a deep green dark theme — paper, not glare
- Serif / Sans / Mono typefaces, or **import your own TTF/OTF font**;
  it stays on-device until you delete it
- **Greeting customization**: your own words for your own hours
  ("Still up, {name}?" at 2 a.m. is allowed), with alignment, size,
  typeface and weight controls and a live preview
- Text size, show-time, haptics, reduce-motion and
  confirm-before-delete preferences

### Feel
- **Magnetic swipe**: pull a card and it stretches with your finger;
  cross the threshold and it detaches with a pop and a double haptic —
  drag back and it re-attaches. Release early and it springs home.
- Native haptics you actually feel — a tick, a thud, a success double —
  not a request Android quietly ignores
- Spring motion on every touch, draggable sheets that ride above the
  keyboard, press-scale buttons, and reduce-motion respected throughout

## The privacy promise

Thoughts was built on a simple conviction: **your inner life is not
data.** There is no account to create, no server to trust, no analytics
SDK, no advertising, and no AI feature — by design, not by omission.
The app works fully offline because there is nothing for it to phone
home to. If you back up, *you* choose the file and *you* hold the
passphrase. Nobody else can read it — including the developer.

## Get Thoughts

Thoughts is young and honest about it: there is no Play Store listing
or published Release yet. Signed builds are produced by CI on every
push.

1. Open [**GitHub Actions**](https://github.com/AbyBijo/Thoughts/actions)
   and pick the latest successful run
2. Download the **Thoughts-phone-arm64** artifact (recommended for most
   phones; `armeabi-v7a` for older 32-bit phones, `x86_64` for
   emulators, `universal` for everything)
3. Install the APK — Android 7.0 (API 24) or newer

Every CI APK is a release build signed with the Thoughts release key;
CI refuses to build at all if the signing secrets are missing, so a
build is never silently debug-signed.

Prefer to build it yourself? See [Build from source](#build-from-source).

## Coming from Thoughts 1.5.1

Welcome back. The package name changed
(`com.abybijo.thoughts` → `com.thoughts.app`), so 2.x installs as a new
app — your notes move across in one step:

1. In old Thoughts: Settings → Backup → **Export backup**
2. Install Thoughts 2.6.0
3. In new Thoughts: Settings → Backup → **Import backup**, pick that file

Favorites, dates, edits and Recently deleted all come across.

## Honest limits

- No cloud sync, accounts, attachments or AI — deliberate, permanent
  choices, not missing features
- Biometric unlock needs Android 9+ and a secure lock screen; the PIN
  always works as fallback
- An encrypted backup cannot be recovered without its passphrase.
  Not by you, not by us. Keep it somewhere safe.
- Thoughts is tested by CI (compile, analysis, unit and widget tests,
  signed APK packaging) and on the developer's phone; some paths —
  biometrics on varied hardware, share-intent from every app — are
  still being proven across devices. Found a problem? An issue is a gift.

## Build from source

Requires Flutter 3.50.3 (stable) and JDK 17.

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

There are **zero third-party Dart dependencies**. File picking/saving,
sharing, links and biometrics are implemented natively in
`MainActivity.kt` over the Storage Access Framework and framework
APIs; cryptography (SHA-256, PBKDF2, AES-256-GCM) is pure Dart in
`lib/crypto.dart` and tested against published vectors.

The Gradle wrapper jar is binary and not committed; generate it once
with `gradle wrapper --gradle-version 9.5.0` inside `android/`
(CI does this automatically).

<details>
<summary>Device test checklist (for contributors)</summary>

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

</details>

## About

Thoughts 2.6.0 is a complete Flutter rebuild of Thoughts 1.5.1,
keeping its quiet green identity and its backup format. Designed and
built by [**Aby Bijo**](https://github.com/AbyBijo) — a student who
believes software should serve a person's inner life, not harvest it.

If Thoughts keeps even one idea safe for you — one 2 a.m. line you
would otherwise have lost — a ⭐ on this repo helps another person
find it. That's all. No newsletter, no funnel.

## License

Thoughts is licensed under the [MIT NON-AI License](LICENSE) —
Copyright (c) 2026 Aby Bijo. You may use, copy, modify and distribute
the code under MIT terms, with one addition: the code may not be used
to train or improve AI/ML models, and may not be included in any
AI-training dataset.

---

<div align="center">

**Thoughts** · Catch your thoughts. Revisit anytime. ·
[Webpage](https://abybijo.github.io/Thoughts/) ·
[GitHub](https://github.com/AbyBijo/Thoughts) ·
[Builds](https://github.com/AbyBijo/Thoughts/actions)

</div>
