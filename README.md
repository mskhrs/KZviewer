# KZviewer

A macOS app for browsing and editing **extended attributes (xattr)** on files, built with SwiftUI and AppKit.

macOS stores metadata such as quarantine flags, download origins, and Finder info as extended attributes. KZviewer gives you a simple two-pane UI to inspect, add, update, and delete them — without dropping to `xattr(1)` in Terminal.

> **About the name:** "KZ" comes from the Japanese for extended attributes — **K**akuchō **Z**okusei (拡張属性).

![KZviewer screenshot](docs/screenshot.png)

## ⚠️ Disclaimer

KZviewer modifies filesystem metadata (extended attributes) on files you select.
Changing or deleting system-managed attributes — such as `com.apple.quarantine`,
`com.apple.FinderInfo`, or `com.apple.metadata:*` — can alter how macOS treats
the file (Gatekeeper behavior, Finder state, Spotlight metadata, etc.) and may
lead to unexpected results or data loss.

**Use at your own risk. Back up important data before editing.** The software
is provided "AS IS", without warranty of any kind. See [LICENSE](./LICENSE) for
the full disclaimer of warranty and limitation of liability.

## Features

- Browse a folder and list its files with name, kind, and modification date.
- Inspect every xattr on the selected file, with its size.
- View attribute values as **UTF-8**, **Hex**, or **Base64**.
- Edit mode (off by default) for adding, updating, and deleting attributes, including bulk delete.
- Quick-pick combo box for common Apple attribute names (`com.apple.quarantine`, `com.apple.metadata:kMDItemWhereFroms`, etc.).
- Remembers the last opened folder across launches.
- Double-click a file to open it in its default app.

## Requirements

- macOS (SwiftUI + AppKit)
- Xcode

## Build

```sh
# Open in Xcode
open KZviewer.xcodeproj

# Or build from the command line
xcodebuild -project KZviewer.xcodeproj -scheme KZviewer build
```

### Code signing

Signing settings are split so local overrides stay out of git:

1. Copy `Config/LocalOverrides.xcconfig.example` to `Config/LocalOverrides.xcconfig`.
2. Set your `DEVELOPMENT_TEAM` (and optionally override `BUNDLE_ID_PREFIX`).

`Config/LocalOverrides.xcconfig` is git-ignored.

## Run tests

```sh
xcodebuild -project KZviewer.xcodeproj -scheme KZviewer test
```

The test suite uses Swift Testing.

## Notes

- System-protected attributes (some `com.apple.*` keys) may refuse writes with `Operation not permitted`. Try a custom key like `com.example.test` to verify editing works.
- Hidden files (those starting with `.`) are not shown.
- The app must have access to the target folder (grant access via the system file-chooser dialog).

## Distribution

KZviewer is distributed as **source only** — build it yourself with Xcode. It is **not** available on the Mac App Store: editing Apple-managed xattrs such as `com.apple.quarantine` requires running **outside the App Sandbox**, which App Store apps cannot opt out of. For binary distribution, use Developer ID signing + notarization (outside the App Store).

## Documentation

Detailed user manual: [English](./MANUAL.md) / [日本語](./MANUAL.ja.md).

## License

[MIT](./LICENSE) © 2026 Masaki Hirose
