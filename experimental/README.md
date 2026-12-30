# Thoughts Chat — experimental

**Non-release experiment.** Thoughts with a chat-style,
WhatsApp-feel UI: green header, wallpaper, outgoing bubbles with
tails and double ticks, date chips, pill composer with mic→send
morph. Same engine, same on-device data formats as
[Thoughts](../README.md) — different app.

- Package: `com.thoughts.chat` — installs **side-by-side** with
  Thoughts, with its own separate data.
- Version: `0.1.0-experimental`. Signed with its own random
  experimental key (never the Thoughts release key, never
  committed). Builds are workflow artifacts only — **no GitHub
  Release, ever**.
- Backups are fully compatible both ways: export JSON here,
  import in Thoughts, and vice versa. Experimental extras
  (reactions, polls, archive, timers, themes…) live in a sidecar
  file `experimental.json` on-device and never enter the backup.

## Experimental features

- Emoji reactions (long-press), reply-with-quote, multi-select
  bulk actions, starred/archived/scheduled views
- Chat profile with stats and editable about line
- Wallpaper patterns + wallpaper/bubble colour themes
- **Import a WhatsApp chat export (.txt)** with original
  timestamps; export this chat in the same format
- Spoiler text `||hidden||`, code blocks with copy, tappable
  checklists, big-emoji thoughts, polls to yourself
- Disappearing thoughts, view-once thoughts, scheduled thoughts
  (checked on launch/resume — no notification permission)
- Search-in-chat match navigation, scroll-to-bottom badge,
  typing/saved status, read-tick styles
- Developer playground (long-press the avatar): storage, counts,
  diagnostics, reset experimental data

Everything is on-device, zero third-party Dart dependencies.
Settings → Experimental toggles reactions, typing status and
read ticks.

## Build

GitHub Actions → **Thoughts Chat (experimental)** → Run workflow.
Signed with the existing `android-release` environment secrets
(same key as Thoughts, different package — installs side-by-side). Produces
`ThoughtsChat-arm64-v8a.apk` and `ThoughtsChat-universal.apk`
artifacts, retained 14 days.
