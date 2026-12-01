# memotoself

An open-source WakeMinder-style companion for **macOS, iOS and watchOS**.

Capture a reminder, link, file, image or PDF on your **iPhone / Apple Watch** while
you're away from your desk — it syncs privately through **your own iCloud** and is
forced **front-and-centre the moment your Mac wakes up**, before browser tabs, email
and Slack pull you off track.

## Why this exists

WakeMinder (wakeminder.com) is great, but its Mac build requires re-authenticating
the App Store / iCloud account every time it runs. memotoself is a self-built,
open-source alternative that:

- **never asks you to sign in** — sync is plain CloudKit against the Apple ID your
  Mac is already signed into. No App Store receipt validation, no login UI.
- is **private by design** — zero third-party servers. Data lives only in your
  personal iCloud (CloudKit private database).
- is **free and self-buildable** — build it once with Xcode, run it forever.

## How it works

1. **Capture** — dictate on the Watch, type/share on the iPhone (share sheet for
   URLs, files, images, PDFs).
2. **Sync** — items are written to a CloudKit record zone in your private database
   and propagate to your Mac in seconds.
3. **Wake moment** — the Mac menu-bar app listens for system wake
   (`NSWorkspace.didWakeNotification`) and instantly presents pending items in a
   floating panel *before* anything else grabs your attention.
4. **Act** — open the link / file, complete the item, it disappears.

## Targets

| Target | Platform | Role |
|---|---|---|
| `MemoToSelf` | macOS 14+ | Menu-bar agent + wake panel. **This is the fix for the re-auth problem.** |
| `MemoToSelf iOS` | iOS 17+ | Capture app + share extension |
| `MemoToSelf watchOS` | watchOS 10+ | Dictation capture on the wrist |
| `Shared` | all | `CaptureItem` model + CloudKit store |

## Building

**Prerequisites:** Xcode 16+ and *one* shared Apple development team
(free personal team works for local installs).

1. `cp Config/Team.xcconfig.example Config/Team.xcconfig` and put your Team ID in it.
2. `./Scripts/gen-project.sh` — generates `MemoToSelf.xcodeproj` via [XcodeGen](https://github.com/yonaskolb/XcodeGen).
3. Open the project, select a target, set your team under *Signing & Capabilities*,
   and enable **iCloud → CloudKit** on all three app targets (the CloudKit container
   `iCloud.<your-bundle-id-prefix>.memotoself` must exist in your account — creating the
   capability once per target does this automatically; the prefix comes from
   `BUNDLE_ID_PREFIX` in `Config/Team.xcconfig`).
4. Run `MemoToSelf` on your Mac. It lives in the menu bar (🧠).

> Optional: `Scripts/make-dmg.sh` packages the macOS app into a DMG for distribution.

## Project layout

```
Config/            team + build settings (xcconfig)
Shared/            CaptureItem model, CloudKit store
macOS/             wake listener, menu bar extra, wake panel
iOS/               capture UI + share extension
watchOS/           dictation capture
Scripts/           xcodegen + dmg helpers
MemoToSelf.yml     XcodeGen project definition
```

## Roadmap

- [x] Capture text/links/files, CloudKit sync, Mac wake panel
- [x] Share sheet (iOS), Watch dictation
- [x] History view (Mac menu bar + iPhone), with search and delete
- [ ] Scheduling (wake-only, timed, "tomorrow")
- [ ] Open links automatically on wake (opt-in)
- [ ] Sparkle-free auto-update via GitHub releases

## License

MIT