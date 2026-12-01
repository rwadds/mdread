# mdread

A minimalist macOS Markdown reader. Open a `.md` file and read it in a clean,
serif typeface designed for long-form reading — no editor chrome, no rendered
HTML soup, just text laid out the way a book would lay it out.

## Features

- **Open** a Markdown file with **`⌘O`** or by **dragging it onto the window**.
  Anything that isn't text (an image, a PDF, a folder) is quietly ignored.
- **Beautiful typography** — New York serif body, hierarchical headings, a
  reading column that doesn't stretch past about 70 characters per line.
- **Automatic table of contents** — every `#` through `####` heading is
  collected into a **Contents** panel at the top of the document; click an
  entry to jump to that section. Toggle it with **View ▸ Show Table of
  Contents** (`⇧⌘T`); the choice is remembered.
- **Contents sidebar** — **View ▸ Show Table of Contents in Sidebar**
  (`⌃⌘S`, or the toolbar button) pins the same outline to a left sidebar so you
  can navigate while you read; the section you're currently reading is
  highlighted and follows you as you scroll. While it's open, the top panel is
  hidden.
- **Back to top** — every `#` – `####` heading carries a small **↑ Top** link
  (hidden while the sidebar is open, since the sidebar already navigates).
- **Navigation spacing** — **View ▸ Navigation Spacing** switches the contents
  lists between **Looser** (the default) and **Tighter**, which closes up the
  gaps between entries without changing the text size.
- **Working links** — `[see setup](#setup)` scrolls to the matching heading
  (GitHub-style anchors), and `[the guide](docs/guide.md#install)` opens that
  Markdown file here. Web links open in your browser.
- **Adjustable text size** — `⌘+` / `⌘−` to step the font up or down, `⌘0` to
  reset. Also available as `−` / `%` / `+` controls in the window toolbar.
- **Find in page** — `⌘F` opens a floating search field; `⌘G` / `⇧⌘G` (or
  `return` / `⇧return`) step through matches and `esc` closes. Case- and
  diacritic-insensitive, with a live "N of M" count. A match inside a long
  list, quote or table is centred on its own line.
- **Copy code blocks** — hover any fenced code block and click **Copy** to put
  its contents on the clipboard. Long lines wrap to the column instead of
  scrolling sideways.
- **Copy a passage** — right-click any block and choose **Copy Passage…** to
  open a window with that block and up to ten blocks either side, formatted
  and selectable. Drag across paragraphs, press `⌘C`, then `⌘W` to close it.
- **Live reload** — re-read the open file at any time with `⌘R`. Edit in your
  favourite editor, read here — the page reopens where you were, even if you
  added or removed text above it.
- **Single document, single window** — open a new file and it replaces what's
  on screen; no tab clutter.
- **Light and dark mode** — adapts to the system appearance automatically.
- **Status bar** — shows the app version and how long the file took to parse
  and to appear on screen.

### What it renders

- ATX and Setext headings (`#` through `######`, or `===` / `---` underlines);
  an empty heading (a lone `#`) is dropped
- Paragraphs with inline `**bold**`, `*italic*`, `` `code` ``, `~~strike~~`,
  `[links](https://...)` and autolinks; HTML entities (`&amp;`, `&#42;`,
  `&hearts;`, …) show as the character they name and never act as formatting
- Fenced code blocks (` ``` ` and `~~~`, any length of 3 or more), with an
  optional language label, a hover **Copy** button, and soft-wrapped long lines
- Indented code blocks (four spaces or a tab)
- Block quotes (`>` prefix) — they end at a heading, list or code fence
- Unordered, ordered, and nested lists, plus `[ ]` / `[x]` task lists; list
  items can hold code blocks and further paragraphs
- Tables, with per-column alignment
- Images — local files and remote URLs (including SVG), shown at their natural
  size and never stretched; linked images such as
  `[![build](badge.svg)](https://…)` are clickable
- Horizontal rules (`---`, `***`, `___`)
- Raw HTML, passed through as plain text with tags stripped — except `<img>`
  (and `<a href><img></a>`), which render as images

#### Local images and the sandbox

mdread runs in the macOS App Sandbox, so it can only read the file you opened.
When a document references images beside it (`![](images/diagram.png)`), a
banner offers **Allow Access…**, which opens a folder picker on the right
folder. The grant is remembered across launches, so you're asked once per
folder. Opening a linked `.md` file from a folder you haven't allowed works the
same way.

That covers CommonMark plus the common GitHub-Flavored extensions.

## Requirements

- macOS 26.5 (Tahoe) or later, Apple Silicon
- Xcode 26.5+ to build from source

## Build & run

```sh
# Build (Debug)
xcodebuild -project mdread.xcodeproj -scheme mdread -configuration Debug build

# Launch the built app
open "$(xcodebuild -project mdread.xcodeproj -scheme mdread -configuration Debug -showBuildSettings | awk -F' = ' '/ BUILT_PRODUCTS_DIR /{print $2}')/mdread.app"

# Clean
xcodebuild -project mdread.xcodeproj -scheme mdread clean
```

Or just open `mdread.xcodeproj` in Xcode and hit Run.

## Tests

```sh
xcodebuild -project mdread.xcodeproj -scheme mdread -destination 'platform=macOS' test
```

The `mdreadTests` target covers the Markdown parser (headings, fenced and
indented code, lists, quotes, tables, images, HTML), entity handling, heading
anchors and the contents outline, reload scroll restoration, text-file
detection, image path resolution and find indexing.

## Sample & test documents

Drag any of these (all at the repo root) onto the window to exercise the
renderer:

| File | Exercises |
|------|-----------|
| `sample.md`      | Typography showcase — a good first drag |
| `test-500kb.md`  | Large-document scrolling and parse performance |
| `test-html.md`   | Raw-HTML passthrough, including HTML `<img>` |
| `test-images.md` | Inline and block images (local + remote) |
| `test-lists.md`  | Ordered, unordered, nested, and task lists |
| `test-setext.md` | Setext (`===` / `---`) headings |
| `test-tables.md` | Tables with per-column alignment |
| `test-1MB.md`    | Very large document |

## Project layout

```
mdread/
├── mdread.xcodeproj/          Xcode project
├── Info.plist                 Bundle keys + Markdown document type
├── mdread.entitlements        Adds app-scoped bookmarks (remembered folders)
├── mdreadTests/               Unit tests (Swift Testing)
├── build.sh                   Clean / Debug / Release build helper
└── mdread/                    Swift sources (auto-picked up; no pbxproj edits)
    ├── mdreadApp.swift        App scene + menu commands
    ├── ContentView.swift      Document view + sidebar + drag-and-drop + toolbar
    ├── ReaderState.swift      Observable app state + file loading
    ├── MarkdownDocument.swift Loaded document model + TOC entries
    ├── MarkdownBlock.swift    Block-level AST
    ├── MarkdownParser.swift   Block-level parser
    ├── InlineMarkdown.swift   Inline parser (AttributedString) + styling
    ├── HTMLText.swift         Raw-HTML passthrough (tags stripped to text)
    ├── HeadingAnchor.swift    GitHub-style #anchor slugs for in-page links
    ├── MarkdownView.swift     SwiftUI renderer + typography + code copy + TOC
    ├── PassageCopy.swift      "Copy Passage…" block range + formatted text
    ├── PassageWindow.swift    Copy Passage window (one selectable text view)
    ├── RightClickMenu.swift   Right-click menu over selectable text
    ├── TOCSidebar.swift       Contents sidebar
    ├── FolderAccess.swift     Image path resolving + remembered folder grants
    ├── TextFileCheck.swift    Rejects non-text files on drop/open
    ├── FindState.swift        Find model — match indexing + highlighting
    ├── FindBar.swift          Floating ⌘F search field
    ├── StatusBarView.swift    Version + parse/view timing status bar
    └── EmptyStateView.swift   No-document state + drop overlay
```

No third-party dependencies — everything runs on Foundation + SwiftUI +
AppKit.

## License

MIT — see [`LICENSE.md`](LICENSE.md).
