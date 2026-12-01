# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

`mdread` is a SwiftUI **macOS** app (SDK `macosx`, deployment target 26.5, bundle id `app.product.mdread`) written in Swift, targeting Apple Silicon Macs. It is a single-document Markdown reader: the user opens one `.md` file at a time (⌘O, drag-and-drop, Finder, or a link inside a document) and the app renders it in a readable serif typeface. Single window, single document — opening a file replaces the current one. See `README.md` for the user-facing feature list.

The Xcode project lives at `mdread.xcodeproj/`. The git repo root is this same directory (`mdread/`), so run `git`, `xcodebuild`, etc. from the directory containing both `mdread/` (sources) and `mdread.xcodeproj/`. Work is committed straight to `main` (no PRs). There is no third-party dependency — only Foundation, SwiftUI, AppKit.

## Build / Run / Test

```sh
# Build (Debug)
xcodebuild -project mdread.xcodeproj -scheme mdread -configuration Debug build

# Run the app from the built product (optionally pass a .md file to open)
open -a "$(xcodebuild -project mdread.xcodeproj -scheme mdread -configuration Debug -showBuildSettings | awk -F' = ' '/ BUILT_PRODUCTS_DIR /{print $2}')/mdread.app" sample.md

# Clean
xcodebuild -project mdread.xcodeproj -scheme mdread clean
```

`./build.sh --clean | --debug | --release` wraps the same commands. There is no linter; Xcode's compiler warnings are the only static checks. The repo-root `sample.md` and `test-*.md` files are manual test documents (see the README table).

### Tests

Unit tests live in the `mdreadTests` target (Swift Testing, app-hosted, `@testable import mdread`) — the parser, anchors/TOC, text-file check, image path resolution, HTML/inline stripping and find indexing. Run them with:

```sh
xcodebuild -project mdread.xcodeproj -scheme mdread -destination 'platform=macOS' test
# One suite/test: append -only-testing:mdreadTests/ListParsingTests/nestedList
```

Most parser tests pin down a bug that was found and fixed — when you fix a parsing bug, add a test for it. The shared scheme (`xcshareddata/xcschemes/mdread.xcscheme`) carries the test action. `mdreadTests/` is a synchronized folder like `mdread/`, so new test files are picked up automatically. UI behaviour (scrolling, sidebar, folder prompt) has no automated coverage — check it in the running app.

### Versioning

Each shipped change bumps the **patch** version: `MARKETING_VERSION` (e.g. 3.0.16) and `CURRENT_PROJECT_VERSION` (build number, +1) in `project.pbxproj` — each appears twice (Debug and Release), keep them identical. The version is shown in the status bar and empty state.

## Architecture

- **`ReaderState`** (`@Observable`, main actor) — the app model: current `MarkdownDocument`, load/reload, error text, zoom, and persisted view preferences (`showsTableOfContents`, `showsTOCSidebar`, `navigationSpacing`, in `UserDefaults`). Files are read and parsed **off the main actor** (`readAndParse`), with a generation counter discarding stale loads. `TextFileCheck` rejects non-text files before parsing (they are silently ignored).
- **Parsing** — `MarkdownParser` (block level, line-based, recursive for blockquotes/lists) → `[MarkdownBlock]` (`MarkdownBlock.swift`). Inline Markdown is *not* parsed here: block text stays a raw string and is rendered by `InlineMarkdown` (Apple's `AttributedString(markdown:)`), after `HTMLText` strips tags/decodes entities outside code spans. `<img>` and `![…](…)`/linked-image forms become `.image` blocks in `splitImageBlocks`. All of this is `nonisolated` so it can run off the main actor.
- **Rendering** — `MarkdownView` renders `blocks` in a `LazyVStack`; **each top-level block is `.id(offset)`**, and that index is the scroll target for the TOC, the sidebar, anchor links, and find. `TOCEntry.blockIndex` (in `MarkdownDocument.swift`) must stay equal to the block's index. `ContentView` hosts a `NavigationSplitView` (contents sidebar = `TOCSidebar`) around the reader.
- **Find** — `FindState` indexes every text-bearing leaf by a **path** through the block tree; `FindIndexer` (building the index) and the `path` threaded through `MarkdownView`'s views (highlighting) **must use the same scheme**, or highlights misalign. Change both together.
- **Links** — `MarkdownView.handleLink` routes taps: http(s)/mailto → system; `#anchor` → scroll via `HeadingAnchor` (GitHub-style slugs); relative `.md` → `ReaderState.openLinkedDocument`.
- **Images** — `ImageSource` resolves a destination against the document URL; `ImageCache` loads (file or URLSession) off the main actor and caches `NSImage`s; `LoadedImageView` caps display at natural size. `FolderAccess` remembers user-granted folders (see below).

## Project configuration — things that are easy to miss

- **Synchronized file group (`PBXFileSystemSynchronizedRootGroup`).** New `.swift` files dropped anywhere inside the `mdread/` source folder are picked up automatically by Xcode — **do not** hand-edit `project.pbxproj` to add files. Conversely, deleting a file from disk removes it from the target. (Files at the repo root, such as `Info.plist` and `mdread.entitlements`, are *outside* the synchronized folder on purpose.)
- **Main-actor-by-default.** Build settings set `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` and `SWIFT_APPROACHABLE_CONCURRENCY = YES`. Treat everything as `@MainActor` unless explicitly annotated otherwise; mark work that must run off the main actor `nonisolated` (the parser, `HTMLText`, `TextFileCheck`, `ImageSource`, `ImageCache.load` are).
- **App Sandbox + Hardened Runtime are on.** `ENABLE_APP_SANDBOX = YES`, `ENABLE_HARDENED_RUNTIME = YES`, `ENABLE_OUTGOING_NETWORK_CONNECTIONS = YES` (remote images), `ENABLE_USER_SELECTED_FILES = readonly`. **The sandbox only lets the app read the file the user picked — not its siblings.** That is why local images and linked `.md` files need `FolderAccess`: it asks the user to grant a folder via `NSOpenPanel` and stores a security-scoped bookmark in `UserDefaults` (re-activated at launch). Don't assume a relative path next to the document is readable.
- **`mdread.entitlements`** (project root, `CODE_SIGN_ENTITLEMENTS`) adds only `com.apple.security.files.bookmarks.app-scope`, needed for those bookmarks. Xcode merges it with the `ENABLE_*` entitlements — verify with `codesign -d --entitlements - --xml <app> | plutil -p -`.
- **`Info.plist` is on disk** (project root; `GENERATE_INFOPLIST_FILE = NO`, `INFOPLIST_FILE = Info.plist`). It holds the bundle keys (version keys reference `$(MARKETING_VERSION)` / `$(CURRENT_PROJECT_VERSION)`) and the Markdown document type + `net.daringfireball.markdown` UTI declaration. Edit it directly.
- **Signing.** Automatic signing with team `GBJ45WLDDD`. Builds on a different machine will need either that team or a signing override (`CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO` for local-only builds).
- **First launch registers mdread as the default `.md` handler** (`registerAsDefaultMarkdownHandlerIfNeeded`, once, tracked in `UserDefaults`).
