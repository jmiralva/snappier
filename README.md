# Snappier

A small, free macOS menu bar app for screenshots and short screen recordings, with quick annotation. No subscription, no cloud, no accounts: captures live in a local folder.

> **Status:** early development. Area and window screenshots (`⌥⇧3` and `⌥⇧4`) open in the Editor, where you can draw rectangles, arrows, freehand lines, text, highlights, numbered Markers, and Blurs, and crop, then press `⌘C` or `Return` to copy and save. Click the menu bar icon for History: every Capture by date, where a click copies, a double-click re-edits, and you can drag one into another app. Search History by the text inside your Screenshots, copy a Screenshot's text with `⌘T`, or grab text from anywhere on screen with `⌥⇧2`. Record an area or a display as an MP4 with `⌥⇧5` (or `V` in the Overlay); stop with `⌘.`, `⌥⇧5`, or the menu bar icon, and the file is copied, ready to paste into Slack.

## What it does (v1)

- **Capture** an area, a full screen, or a window, with global shortcuts
- **Annotate** in a lightweight editor: rectangles, arrows, pen, text, highlighter, numbered markers, blur, and crop, in six colors
- **Copy** the result with one keystroke (`⌘C`), and it's saved to `~/Pictures/Snappier` at the same time
- **Record** short MP4 clips of an area or a screen, with optional microphone
- **Grab text** from anywhere on screen straight to the clipboard (OCR)
- **Find past captures** from the menu bar, including searching by the text inside them
- **Launch at login** and stay out of the Dock

## Requirements

- The latest macOS (Snappier targets only the current release)
- Xcode, to build from source

Step-by-step build and install instructions will land here before v1.

## Inspired by Zappy

Snappier exists because Zappy, the screen capture tool from Zapier (originally by Blackbelt Labs), is being sunset. Zappy did exactly what was needed for years: select part of the screen, mark it up, copy it, move on. Snappier is a from-scratch, personal take on that workflow, and its shortcuts and flow deliberately echo Zappy's so years of muscle memory keep working.

Thank you to the Zappy team for a tool that was a pleasure to use. Snappier shares no code, artwork, or branding with Zappy.

## License

[MIT](LICENSE)
