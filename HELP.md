# Memo to Self — Help

Capture a reminder, link, or file on your **iPhone or Apple Watch** while you're
away from your desk. It syncs through **your own iCloud** and appears on your
**Mac the moment you wake it** — before tabs, email, and Slack pull you off track.

There is no account to create and no sign-in: the system Apple ID is the identity.

---

## The apps

| Where | What it does |
|---|---|
| **Mac** (menu bar) | Quick capture, Pending / History lists, and the **wake panel** |
| **iPhone** | Capture text/links/files; share-sheet capture; Pending / History tabs |
| **Apple Watch** | Dictate a reminder on your wrist |
| **Share extension** | Share a URL, file, image, or PDF into memotoself from any app |

All devices share one private CloudKit database, so a reminder captured anywhere
shows up everywhere within seconds.

---

## Mac

### The wake panel
When your Mac wakes (lid open / unlock), any pending reminders appear in a
floating panel front-and-centre.

- Click the **○** next to an item to mark it **done** — that item disappears and
  the panel stays open until nothing is left.
- Click a **link** or **attachment** to open it.
- **Dismiss** closes the panel (the items stay pending).

### The menu-bar dropdown
Click the brain icon (🧠) in the menu bar:

- **Capture** — type a reminder and hit Save (or Return).
- **History | Pending** tabs:
  - **History** — completed items, newest first, with a search field. The
    **red trash** button deletes an item permanently.
  - **Pending** — items still waiting to be shown on your Mac.
- **Settings…** — launch at login, whether to show the wake panel, and the
  default delivery for new reminders.
- **Quit** — closes the app (it stays in the menu bar otherwise).

---

## iPhone

- **Capture** — type text and/or an optional link, choose **When Mac wakes** or
  **Right away**, then **Save to iCloud**.
- **History | Pending** tabs — History first. Completed items show a green
  checkmark and a red trash button (or swipe) to delete permanently. Pending
  items can be swiped to mark **Done**.
- **Share sheet** — share a link, file, image, or PDF to "Memo to Self" from any
  app to capture it with its real filename/type.

---

## Apple Watch

Raise your wrist, tap **Send to Mac**, and dictate. It syncs like everything
else. The complication shows how many reminders are waiting.

---

## Delivery options

- **When Mac wakes** (default) — shown in the wake panel when your Mac wakes.
- **Right away** — shown even if the Mac is already awake.

---

## Privacy

Everything lives in **your own iCloud** (CloudKit private database). There are no
third-party servers, no analytics, and no account. Your data never leaves your
Apple ID.

---

## Troubleshooting

**Nothing syncs / "iCloud" warning on iPhone**
- Make sure the device is signed into iCloud (System Settings → Apple Account on
  Mac; Settings → your name on iPhone).
- iCloud must be available and not restricted by Screen Time.

**The wake panel doesn't appear**
- Check **Settings → Show reminder panel when my Mac wakes** is on.
- The panel only shows when there are pending reminders.

**Build/install problems**
- See the build steps in `README.md`. You need Xcode 16+, an Apple development
  team, and the iCloud → CloudKit capability enabled on each app target.
- Copy `Config/Team.xcconfig.example` to `Config/Team.xcconfig` and add your Team
  ID and bundle-ID prefix. That file is git-ignored and never committed.

---

## License

MIT — see `LICENSE`.
