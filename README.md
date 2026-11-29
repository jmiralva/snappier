# Snappier

A small, free macOS menu bar app for screenshots and short screen recordings, with quick annotation. No subscription, no cloud, no accounts: captures live in a local folder.

> **Status:** early development. Area and window screenshots (`⌥⇧3` and `⌥⇧4`) open in the Editor, where you can draw rectangles, arrows, freehand lines, text, highlights, numbered Markers, and Blurs, and crop, then press `⌘C` or `Return` to copy and save. Click the menu bar icon for History: every Capture by date, where a click copies, a double-click re-edits, and you can drag one into another app. Search History by the text inside your Screenshots, copy a Screenshot's text with `⌘T`, or grab text from anywhere on screen with `⌥⇧2`. Record an area or a display as an MP4 with `⌥⇧5` (or `V` in the Overlay); stop with `⌘.`, `⌥⇧5`, or the menu bar icon, and the file is copied, ready to paste into Slack. Settings and About are in the menu bar icon's right-click menu. Every shortcut can be changed in Settings › Shortcuts, and old captures can move to the Trash on their own (Settings › Auto-delete; press `K` in History to keep one).

## What it does (v1)

- **Capture** an area, a full screen, or a window, with global shortcuts
- **Annotate** in a lightweight editor: rectangles, arrows, pen, text, highlighter, numbered markers, blur, and crop, in six colors
- **Copy** the result with one keystroke (`⌘C`), and it's saved to `~/Pictures/Snappier` at the same time
- **Record** short MP4 clips of an area or a screen, with optional microphone
- **Grab text** from anywhere on screen straight to the clipboard (OCR)
- **Find past captures** from the menu bar, including searching by the text inside them
- **Change any shortcut**, global or in-app, in Settings
- **Auto-delete** old captures to the Trash after 1, 7, or 30 days (or your own number), except ones you keep
- **Launch at login** and stay out of the Dock

## Requirements

- The latest macOS (Snappier targets only the current release)
- Xcode, to build from source
- [Homebrew](https://brew.sh) OpenSSL 3, used once to create a local signing certificate: `brew install openssl@3`

## Build and install

Snappier isn't notarized, so you build it yourself and sign it with a certificate that lives only in your Keychain. Signing with the same certificate every time keeps macOS's Screen Recording permission working across rebuilds.

1. Clone the repository and open a Terminal in it.
2. Create the signing certificate (once per Mac):

   ```sh
   scripts/setup-signing.sh
   ```

3. Build, install to `/Applications`, and launch:

   ```sh
   scripts/install.sh
   ```

   If the build stops with a message that macOS doesn't trust the certificate yet, run the `security add-trusted-cert` command it prints (it asks for your password), then run `scripts/install.sh` again.

4. Take a screenshot with `⌥⇧4`. The first time, macOS asks for Screen Recording permission: turn on Snappier in System Settings › Privacy & Security › Screen & System Audio Recording, then try again.

To update, pull and run `scripts/install.sh` again. Run the tests with `swift test`.

Right-click the menu bar icon (or use **Settings…** at the bottom of History) for Settings: the Library folder, launch at login, the shutter sound, auto-delete, the microphone used for Recordings, and every shortcut.

## Inspired by Zappy

Snappier exists because Zappy, the screen capture tool from Zapier (originally by Blackbelt Labs), is being sunset. Zappy did exactly what was needed for years: select part of the screen, mark it up, copy it, move on. Snappier is a from-scratch, personal take on that workflow, and its shortcuts and flow deliberately echo Zappy's so years of muscle memory keep working.

Thank you to the Zappy team for a tool that was a pleasure to use. Snappier shares no code, artwork, or branding with Zappy.

## License

[MIT](LICENSE)
