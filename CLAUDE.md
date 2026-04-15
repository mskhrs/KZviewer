# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

**KZviewer** is a macOS SwiftUI + AppKit app for browsing and editing Extended Attributes (xattr) on files in a chosen folder. User-facing documentation (feature walkthrough, status messages, error catalog) lives in `MANUAL.md` (English) with a Japanese translation in `MANUAL.ja.md` — consult it before changing UI strings or user-visible behavior, and keep both files in sync.

## Build / Run / Test

Use `xcodebuild` with the scheme `KZviewer` (default destination: macOS). The product module name is `KZViewer` (capital V) — note the `@testable import KZViewer` in tests, which diverges from the directory/scheme casing.

```sh
# Build
xcodebuild -project KZviewer.xcodeproj -scheme KZviewer build

# Run the full test suite (unit + UI)
xcodebuild -project KZviewer.xcodeproj -scheme KZviewer test

# Run a single Swift Testing test by name
xcodebuild -project KZviewer.xcodeproj -scheme KZviewer test \
  -only-testing:KZviewerTests/KZviewerTests/xattrServiceRoundTrip
```

Tests use Swift Testing (`import Testing`, `@Test`, `#expect`), not XCTest. The suite is `@Suite(.serialized) @MainActor` because `XattrViewModel` is main-actor bound and tests mutate shared temp state.

UI tests can force light/dark mode via the `UI_TEST_COLOR_SCHEME` env var (`light`|`dark`), read in `KZviewerApp.swift`.

## Xcode config split

Signing/bundle-id settings are split so CI and local dev don't fight:

- `Config/KZviewerApp.xcconfig` (committed): sets `BUNDLE_ID_PREFIX`, `PRODUCT_BUNDLE_IDENTIFIER`, empty `DEVELOPMENT_TEAM`, and `#include?`s `LocalOverrides.xcconfig`.
- `Config/LocalOverrides.xcconfig` (git-ignored): per-developer `DEVELOPMENT_TEAM` etc. Copy from `LocalOverrides.xcconfig.example`.
- Parallel xcconfigs exist for `KZviewerTests` and `KZviewerUITests`.

Don't commit `DEVELOPMENT_TEAM` into the shared xcconfigs — put it in `LocalOverrides.xcconfig`.

## Architecture

The app is intentionally a single-file SwiftUI app: nearly everything lives in `KZviewer/ContentView.swift` (~1000 lines). The three layers inside that file:

1. **`XattrService`** — stateless wrapper around the POSIX `getxattr` / `setxattr` / `listxattr` / `removexattr` syscalls (via `Darwin`). Returns typed `XattrError.posix(function:code:)` values built from `errno` + `strerror`. This is the only place that touches C-level xattr APIs.

2. **`XattrViewModel`** (`ObservableObject`, `@MainActor`) — single source of truth for directory path, file list, selected file, attribute list, selected attribute, editor buffers (name / value / `ValueEncoding`), edit-mode flag, error/status messages. View actions (`loadFiles`, `loadAttribute`, `setAttribute`, `deleteAttribute`, `enableEditing`, …) mutate published state. Read-only mode is enforced here, not in the service: mutating methods early-return with an "Read-only mode" error when editing is off (see `setAttributeFailsInReadOnlyMode` test).

3. **SwiftUI views + AppKit bridges** — `ContentView` composes the two-pane UI. Two `NSViewRepresentable` shims exist because SwiftUI lacks the primitives:
   - `AttributeComboBox` — native `NSComboBox` for the "Add Attribute" dialog (preset xattr names with free-text entry).
   - `TableDoubleClickBridge` — catches double-clicks on the file table to open files with the default app.

The last opened folder is persisted across launches (via `UserDefaults`, read on init).

## Conventions worth knowing

- Error surfacing goes through `XattrViewModel.errorMessage` → alert in the view. Don't throw out of view actions; catch and assign.
- When adding a mutating action, gate it on `isEditing` and write the status string to `statusMessage` on success to match existing UX (see `MANUAL.md` status table).
- File listing hides dotfiles and directories; sort default is modified-date descending. Preserve this in `loadFiles`.
- Module name `KZViewer` vs project/scheme `KZviewer` is intentional — don't "fix" the casing without updating `@testable import` and the Xcode target's `PRODUCT_MODULE_NAME`.

## Sandboxing (intentionally disabled)

`KZviewer/KZviewer.entitlements` is an empty `<dict/>` **by design**. Do not enable App Sandbox: writing to Apple-managed xattrs (`com.apple.quarantine`, `com.apple.FinderInfo`, `com.apple.metadata:*`) is refused for sandboxed apps, which breaks the core feature. This also means the app is **not distributable via the Mac App Store** — target Developer ID signing + notarization for binary releases instead. If a future change proposes adding sandbox/hardened-runtime entitlements, verify that writes to `com.apple.*` attributes still succeed before accepting it.
