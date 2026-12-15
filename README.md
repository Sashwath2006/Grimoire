# Grimoire

A native macOS PDF reader, themed like a Steam library. SwiftUI + SwiftData,
built with zero third-party dependencies — just Apple's own frameworks
(PDFKit, SwiftData, AppKit, CoreImage).

## Building a release `.dmg`

```bash
./Scripts/make-dmg.sh [version]
```

- `version` is optional, defaults to `1.0.0` (e.g. `./Scripts/make-dmg.sh 1.2.0`).
- Produces `dist/Grimoire-<version>.dmg`, printing its size and SHA-256 when done.
- Builds a release binary (`swift build -c release`), assembles `Grimoire.app`
  (Info.plist, a generated app icon, ad-hoc code signing), stages it next to
  an `Applications` symlink and a first-run README, then packages the DMG.
- **Requires only the Xcode Command Line Tools** — no CocoaPods, no
  Homebrew, no external icon/DMG tooling.
- The app isn't notarized, so first launch needs right-click → Open (the
  staged DMG includes a note explaining this to whoever you hand it to).

### Run from source without packaging anything

```bash
swift run
```

or `swift build` to just compile (`swift build -c release` for an optimized binary without the `.app`/DMG wrapping).

## Requirements

- macOS 14.0+
- Xcode / Swift 6 toolchain
- *(Optional)* [Ghostscript](https://www.ghostscript.com/) (`brew install ghostscript`) — only needed for the "Normalize PDF" repair feature below; everything else works without it.

## Features

### Reading
- PDFKit-based reader, continuous vertical scroll, with light/sepia/night themes (Core Image filters, not just tinted overlays)
- Table of contents, parsed from the PDF's embedded outline
- Page-level bookmarks with optional notes
- **Last line read**: the app tracks your exact scroll position (page + in-page offset), not just the page number, and resumes there on reopen
  - Automatic, debounced tracking as you scroll/read
  - **⌘L** — explicitly mark a line (uses your current text selection, or the topmost visible line if nothing's selected). This drops a persistent yellow highlight on that exact line, visible every time you return to the page — not just a one-off flash. A manual mark always takes priority over passive auto-tracking until you mark a new one.
- Per-book active reading timer with automatic idle-pause (60s of no scroll/click/key activity, or the app losing focus)

### Library
- A Steam-style capsule grid and a detail "hero" page per book, with cover art auto-rendered from each PDF's first page
- Drag-and-drop or folder import, including recursive folder scans
- Duplicate detection by file content hash (SHA-256) — catches renamed copies, not just identical filenames
- Playlists — group books by mood, series or project
- Reading status lifecycle: Up Next → Currently Reading → Finished (with an explicit "finished" state independent of scroll position, so un-finishing a book never corrupts your real progress)

### Tracking & motivation
- Per-book and library-wide stats: time read, pages, sessions, reading streak, average session length
- 8 built-in achievements (first finish, 7-day streak, night owl, 50 hours read, etc.), recomputed live from your actual library data — nothing is hand-incremented, so deleting/re-importing books never desyncs a badge
- A recent-activity feed (imports, finishes, bookmarks, achievements, normalizations)
- An annual reading goal with a progress bar

### PDF health
- On-import diagnostics that detect a specific, real rendering bug: non-embedded fonts requesting glyph names the system's Base-14 fonts can't supply (shows up as blank characters)
- One-click "Normalize PDF" repair via Ghostscript (re-embeds/subsets fonts), with automatic rollback if the repair changes the page count or produces an unreadable file
- Encrypted/damaged PDF detection

### Packaging
- `Scripts/make-dmg.sh` — the release pipeline described above
- `Scripts/make-icon.swift` — generates the app icon procedurally with CoreGraphics (no image assets checked in)
