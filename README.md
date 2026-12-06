# Snappier

<p align="center">
  <img src="site/og-image.png" alt="Snappier: Select. Mark it up. Copy. Move on. Screenshots, recordings, and quick annotation in your menu bar." width="720">
</p>

A small, free macOS menu bar app for screenshots and short screen recordings, with quick annotation. Select part of the screen, mark it up, copy it, move on.

No subscription, no account, no cloud. Every capture lives as an ordinary file in a folder on your Mac. Snappier only talks to the internet for two things: a small update feed from GitHub, once a day, and anonymous usage counts (see [Privacy](#privacy)). You can turn both off in Settings.

## Features

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/assets/editor-dark.png">
    <img src=".github/assets/editor-light.png" alt="The Snappier Editor marking up a screenshot of an invoice: numbered markers, a highlighted due date, a circled total, a blurred email address, and a red rectangle and arrow pointing at the Pay now button with the note Click here first." width="640">
  </picture>
</p>

- **Capture** an area, a window, or a full screen with global shortcuts. Screenshots are saved at full Retina resolution, without the cursor, and window captures leave out the macOS window shadow.
- **Annotate** in a lightweight Editor: rectangles, arrows, pen, text, highlighter, numbered markers, blur, and crop, in six colors and three widths. Select, move, resize, or delete any annotation, and hold Shift for straight lines and squares.
- **Copy and save in one keystroke:** `⌘C` or `Return` copies the result to the clipboard and saves it to the Library.
- **Re-edit later:** annotations stay editable. Double-click a capture in History to pick up where you left off.
- **Record** an area or a whole display as an MP4, with the microphone if you want it. The file is copied when you stop, ready to paste into Slack and similar apps.
- **Grab text** from anywhere on screen straight to the clipboard, or copy the text out of any Screenshot (on-device OCR).
- **History** in the menu bar: every capture by date, searchable by the text inside it. Click to copy, double-click to edit, or drag one into another app.
- **Auto-delete** old captures to the Trash after 1, 7, or 30 days (or your own number), except the ones you keep.
- **Change any shortcut,** global or in-app, in Settings.
- **Launch at login** and stay out of the Dock.

## Install

Snappier needs the current macOS release (macOS 27). It targets only the latest version.

1. Download [Snappier.dmg](https://github.com/jmiralva/snappier/releases/latest/download/Snappier.dmg) from the [latest release](https://github.com/jmiralva/snappier/releases/latest).
2. Open it and drag **Snappier** onto the **Applications** folder.
3. Open Snappier from Applications. The first time, macOS says it can't verify that Snappier is free of malware: click **Done**.
4. Open **System Settings › Privacy & Security**, scroll down to the Security section, and click **Open Anyway** next to the message about Snappier. Confirm with **Open Anyway** again and your password.

You only do steps 3 and 4 once per Mac. Snappier appears in the menu bar, not the Dock.

**Why the warning?** Snappier is free and isn't notarized by Apple, which requires a paid Apple Developer account. macOS shows that warning for every app it hasn't checked. If you'd rather not trust a prebuilt app, [build it from source](#build-from-source): the result is the same.

If you prefer Terminal, this does the same as step 4:

```sh
xattr -d com.apple.quarantine /Applications/Snappier.app
```

**Updating:** Snappier 1.0.2 and later update themselves. Once a day Snappier checks for a new version and asks before installing it; you can also choose **Check for Updates…** from its menu (right-click the menu bar icon) or in **Settings › About**, where you can also turn the daily check off. Every update is signed, and Snappier refuses one that isn't. Your captures, settings, and Screen Recording permission are kept.

If you're on 1.0.1 or earlier, update by hand once: quit Snappier from its menu, download the new DMG, and drag Snappier to Applications again, choosing **Replace**.

## Using Snappier

Click the menu bar icon to open History. Right-click it for About, Check for Updates, Settings, Launch at login, and Quit. Settings has General, Shortcuts, and About tabs.

### Taking a Screenshot

1. Press `⌥⇧3` and drag over the part of the screen you want. A size readout and a pixel magnifier follow the cursor. Press `Space` to take the whole display instead, or `Esc` to cancel.
2. The Screenshot is saved right away, so nothing is lost, and the Editor opens.
3. Mark it up, then press `⌘C` or `Return` to copy and save. `Esc` closes the Editor and keeps the unedited Screenshot in History.

For a window, press `⌥⇧4`, hover over the window, and click it.

### Recording the screen

1. Press `⌥⇧5` (or `V` while selecting an area) and drag over what you want to record, or press `Space` for the whole display. Press `M` to turn the microphone on or off.
2. After a 3-second countdown, recording starts. The menu bar icon turns into a red stop indicator and a thin border marks the recorded area.
3. Stop with `⌘.`, `⌥⇧5` again, or a click on the menu bar icon. Recordings stop on their own after 5 minutes.

Recordings are 30 fps MP4s with the cursor visible. System audio isn't recorded.

### Default shortcuts

Every shortcut below can be changed, cleared, or reset in Settings › Shortcuts. `Esc` always cancels or closes and can't be reassigned.

**Global** (work in any app)

| Action | Default |
|---|---|
| Capture area | `⌥⇧3` |
| Capture window | `⌥⇧4` |
| Record area | `⌥⇧5` |
| Text capture | `⌥⇧2` |
| Capture area (last-used mode) | `⌘⇧6` |
| Capture full screen | not set |
| Open History | not set |
| Stop recording (only while recording) | `⌘.` |

macOS's own `⌘⇧3`, `⌘⇧4`, and `⌘⇧5` are left alone.

**While selecting an area**

| Key | Action |
|---|---|
| `S` | Screenshot mode |
| `V` | Recording mode |
| `M` | Microphone on or off |
| `Space` | Capture the whole display |

**Editor**

| Key | Action |
|---|---|
| `V` | Select, move, and resize |
| `R` | Rectangle |
| `A` | Arrow |
| `P` | Pen |
| `T` | Text |
| `H` | Highlighter |
| `N` | Numbered marker |
| `O` | Blur |
| `C` | Crop |
| `1` to `6` | Red, orange, yellow, green, blue, black |
| `[` and `]` | Thinner or thicker line (and smaller or larger text) |
| `⌘C` or `Return` | Copy, save, and close |
| `⌘T` | Copy the Screenshot's text |
| `⌘Z` | Undo |
| `⌘⇧Z` or `⌘Y` | Redo |
| `Delete` | Delete the selected annotation |

Single-key shortcuts are ignored while you type in a text annotation. Undo, Redo, Copy, and Close are also buttons on the Editor's toolbar.

**History**

| Key | Action |
|---|---|
| `E` | Edit the capture under the cursor |
| `C` | Copy it |
| `D` | Move it to the Trash |
| `K` | Keep it (never auto-delete) |
| `Space` | Select or deselect it |
| `⌘A` | Select all |
| `⌘D` | Move the selected captures to the Trash |
| `⌘V` | Paste an image from the clipboard as a new Screenshot |
| `⌘F` | Search |

Right-click a capture in History for Copy, Copy Text, Edit, Show in Finder, Keep, and Move to Trash. Hovering a capture also shows small copy, edit, and trash buttons.

### Where captures are saved

Captures go to `~/Pictures/Snappier` (you can pick another folder in Settings), named like `Snappier 2026-11-29 at 10.15.42.png` or `.mp4`. Screenshots are PNGs that any app can open.

Each Screenshot also has a hidden companion file next to it (`.Snappier … .png.snappier`) holding the original image and its annotations. That's what makes re-editing possible. A PNG you rename or move out of the folder in Finder is still a normal image, but Snappier can no longer re-edit it.

### Settings

Settings has three tabs:

- **General:** the Library folder, launch at login, the shutter sound, automatic update checks, auto-delete, and the microphone used for Recordings.
- **Shortcuts:** every shortcut, grouped as above. Global shortcuts need `⌘`, `⌥`, or `⌃` so they can't swallow ordinary typing. Snappier warns you when a key is already used by another action, by macOS, or by another app.
- **About:** the version, update checks, and the switch for anonymous usage data.

Auto-delete is off by default. When it's on, it runs at launch and every hour, moves captures to the Trash (never deletes them outright), and only touches files Snappier created. It asks before moving captures that are already older than the period you pick.

## Build from source

You need Xcode and [Homebrew](https://brew.sh) OpenSSL 3 (`brew install openssl@3`), used once to create a local signing certificate.

Builds are signed with a self-signed certificate that lives only in your Keychain. That's free and needs no Apple account, and because every build is signed with the same certificate, macOS keeps your Screen Recording permission across rebuilds instead of asking again each time. Your builds use your own certificate, so switching between a downloaded release and your own build asks for Screen Recording again.

1. Clone the repository and open a Terminal in it:

   ```sh
   git clone https://github.com/jmiralva/snappier.git
   cd snappier
   ```

2. Create the signing certificate (once per Mac):

   ```sh
   scripts/setup-signing.sh
   ```

   The next build asks for access to the certificate in your Keychain: click **Always Allow**.

3. Build, install to `/Applications`, and launch:

   ```sh
   scripts/install.sh
   ```

   If the build stops because macOS doesn't trust the certificate yet, run the `security add-trusted-cert` command it prints (it asks for your password), then run `scripts/install.sh` again.

To update, pull the latest changes and run `scripts/install.sh` again. Your captures and settings are kept. Your own builds are offered new releases too, and installing one swaps in the downloaded build, which asks for Screen Recording again: turn off **Check for updates automatically** in Settings if you'd rather stay on your own builds.

The scripts:

- `scripts/setup-signing.sh`: creates the "Snappier Local Signing" certificate in your login Keychain. Safe to run again; it does nothing if the certificate exists. The certificate and its key never leave your Mac.
- `scripts/build.sh`: builds a release version and signs `build/Snappier.app`.
- `scripts/install.sh`: runs the build, replaces `/Applications/Snappier.app`, and launches it.
- `scripts/package-dmg.sh`: runs the build and packages `build/Snappier.dmg` for a release, with a background that points from Snappier to Applications. It installs [dmgbuild](https://github.com/dmgbuild/dmgbuild) into a private Python environment under `build/` the first time. Set `SNAPPIER_SIGN_IDENTITY` to sign with a Developer ID, and `SNAPPIER_NOTARY_PROFILE` to a `notarytool` Keychain profile to notarize it. It ends by writing `build/appcast.xml`, the update feed.
- `scripts/make-appcast.sh`: writes the update feed for the DMG, signed with the release key (see [Releasing](#releasing)).

Always run the installed app in `/Applications`. Running the binary from `.build` or with `swift run` makes macOS attribute Screen Recording to Terminal instead of Snappier.

## Releasing

Snappier updates itself with [Sparkle](https://sparkle-project.org). Installed copies read the feed at `https://github.com/jmiralva/snappier/releases/latest/download/appcast.xml`, so the newest GitHub release must carry an `appcast.xml` next to `Snappier.dmg`.

1. Bump `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`. Sparkle compares `CFBundleVersion`, so it must go up every release.
2. Run `scripts/package-dmg.sh` (optionally with `SNAPPIER_RELEASE_NOTES=notes.html`). It builds the DMG, then signs it for Sparkle and writes `build/appcast.xml`.
3. Publish both files: `gh release create vX.Y.Z build/Snappier.dmg build/appcast.xml`.

Signing for Sparkle uses an EdDSA private key in the release Mac's login Keychain (account `dev.snappier.app`); the matching public key is `SUPublicEDKey` in `Info.plist`. Snappier refuses updates that aren't signed with it, so the private key must be backed up: without it, installed copies can never update themselves again.

## Permissions

- **Screen Recording** (required): the first capture asks for it. Turn on Snappier in System Settings › Privacy & Security › Screen & System Audio Recording, then try again.
- **Microphone** (optional): asked for the first time you record with the mic on. Snappier only listens while a Recording with the mic on is running.

Text recognition runs on your Mac with Apple's Vision framework. Your captures and their text are never uploaded anywhere.

## Privacy

To see roughly how many people use Snappier and which features they reach for, Snappier sends anonymous usage counts to [Aptabase](https://aptabase.com), an open-source, privacy-first analytics service. It's on by default, and you can turn it off in **Settings › About › Share anonymous usage data**. When it's off, nothing is sent.

What's sent, and nothing more:

- **Launches:** that Snappier started, and once per Mac, that it was installed.
- **Active days:** the first capture or History visit of a day.
- **Captures:** the type (screenshot, recording, or text) and how it was taken (area, window, or full screen).
- **History:** that it was opened, and whether search was used during that visit.
- **With every event:** the Snappier and macOS versions, the system language, the Mac model, and whether it's a debug build. Aptabase adds a random session id that resets after an hour of inactivity, and works out the country from the connection without storing the IP address.

Never sent: your screenshots or recordings, their text, file names or folders, what you type in search, your name, email, or any id that follows you or your Mac. Snappier stores no identifier, and Aptabase doesn't store IP addresses. The code is in [`Analytics.swift`](Sources/Snappier/Analytics.swift) and [`UsageEvent.swift`](Sources/SnappierCore/UsageEvent.swift).

## Development

Run the tests with `swift test`. They cover `SnappierCore`, the part of the app that doesn't need a screen: file naming, geometry, annotations, shortcuts, History, and auto-delete.

To follow the app's logs:

```sh
log stream --predicate 'subsystem == "dev.snappier.app"'
```

## Inspired by Zappy

Snappier exists because Zappy, the screen capture tool from Zapier (originally by Blackbelt Labs), is being sunset. Zappy did exactly what was needed for years: select part of the screen, mark it up, copy it, move on. Snappier is a from-scratch, personal take on that workflow, and its shortcuts and flow deliberately echo Zappy's so years of muscle memory keep working.

Thank you to the Zappy team for a tool that was a pleasure to use. Snappier shares no code, artwork, or branding with Zappy.

## License

[MIT](LICENSE)
