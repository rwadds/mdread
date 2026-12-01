import Foundation
import Testing
@testable import mdread

struct HeadingAnchorTests {
    @Test func slugsFollowGitHubRules() {
        #expect(HeadingAnchor.slug("Getting Started") == "getting-started")
        #expect(HeadingAnchor.slug("Why C#?") == "why-c")
        #expect(HeadingAnchor.slug("Setup & Install") == "setup--install")
        #expect(HeadingAnchor.slug("Café Menu — v2.0") == "café-menu--v20")
        #expect(HeadingAnchor.slug("snake_case and kebab-case") == "snake_case-and-kebab-case")
    }

    @Test func repeatedHeadingsAreNumbered() {
        let blocks = MarkdownParser.parse("## Setup\n\ntext\n\n## Setup\n\n## Setup")
        let index = HeadingAnchor.index(for: blocks)
        #expect(index["setup"] == 0)
        #expect(index["setup-1"] == 2)
        #expect(index["setup-2"] == 3)
    }

    @Test func inlineFormattingIsIgnored() {
        let index = HeadingAnchor.index(for: MarkdownParser.parse("## `code` and *emphasis*"))
        #expect(index["code-and-emphasis"] == 0)
    }
}

struct ScrollRestoreTests {
    private func blocks(_ src: String) -> [MarkdownBlock] { MarkdownParser.parse(src) }

    @Test func editsAboveShiftTheRestoredPosition() {
        let old = blocks("# A\n\n## B\n\nb1\n\nb2\n\n## C\n\nc1")      // 0:A 1:B 2:b1 3:b2 4:C 5:c1
        let new = blocks("# A\n\nnew1\n\nnew2\n\n## B\n\nb1\n\nb2\n\n## C\n\nc1") // B moved from 1 → 3
        // Reader was looking at b2 (old block 3): 2 blocks below heading B.
        #expect(HeadingAnchor.restoredBlock(oldBlocks: old, firstVisible: 3, newBlocks: new) == 5)
    }

    @Test func restoresToTheSameBlockWhenNothingMoved() {
        let doc = blocks("# A\n\n## B\n\nb1\n\nb2")
        #expect(HeadingAnchor.restoredBlock(oldBlocks: doc, firstVisible: 3, newBlocks: doc) == 3)
    }

    @Test func positionIsClampedWhenTheSectionShrank() {
        let old = blocks("# A\n\n## B\n\nb1\n\nb2\n\nb3\n\nb4")
        let new = blocks("# A\n\n## B\n\nb1")
        #expect(HeadingAnchor.restoredBlock(oldBlocks: old, firstVisible: 5, newBlocks: new) == 2)
    }

    @Test func fallsBackToTheSameIndexWhenTheHeadingIsGone() {
        let old = blocks("# A\n\n## Old name\n\nx\n\ny\n\nz")
        let new = blocks("# A\n\n## Renamed\n\nx\n\ny\n\nz")
        // "old-name" no longer exists in the new document.
        #expect(HeadingAnchor.restoredBlock(oldBlocks: old, firstVisible: 3, newBlocks: new) == 3)
    }

    @Test func documentsWithoutHeadingsUseTheBlockIndex() {
        let old = blocks("a\n\nb\n\nc\n\nd")
        let new = blocks("a\n\nb\n\nc")
        #expect(HeadingAnchor.restoredBlock(oldBlocks: old, firstVisible: 3, newBlocks: new) == 2)
    }

    @Test func emptyNewDocumentRestoresToZero() {
        #expect(HeadingAnchor.restoredBlock(oldBlocks: blocks("# A\n\nx"), firstVisible: 1, newBlocks: []) == 0)
    }
}

struct TOCEntryTests {
    @Test func includesHeadingsDownToLevelFourOnly() {
        let blocks = MarkdownParser.parse("# A\n## B\n### C\n#### D\n##### E\n###### F")
        #expect(TOCEntry.entries(for: blocks).map(\.title) == ["A", "B", "C", "D"])
        #expect(TOCEntry.maxLevel == 4)
    }

    @Test func blockIndexIsTheTopLevelBlockIndex() {
        let blocks = MarkdownParser.parse("# A\n\ntext\n\n## B")
        #expect(TOCEntry.entries(for: blocks).map(\.blockIndex) == [0, 2])
    }

    @Test func titlesHaveInlineMarkdownStripped() {
        let entries = TOCEntry.entries(for: MarkdownParser.parse("## The **bold** `code` title"))
        #expect(entries.map(\.title) == ["The bold code title"])
    }

    @Test func headingsInsideQuotesAreNotListed() {
        #expect(TOCEntry.entries(for: MarkdownParser.parse("> # Quoted heading")).isEmpty)
    }
}

struct TextFileCheckTests {
    private func makeFile(_ name: String, _ bytes: [UInt8]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mdreadTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try Data(bytes).write(to: url)
        return url
    }

    @Test func textAndMarkdownFilesAreAccepted() throws {
        #expect(TextFileCheck.isText(at: try makeFile("a.md", Array("# hi".utf8))))
        #expect(TextFileCheck.isText(at: try makeFile("notes.markdown", Array("# x".utf8))))
        #expect(TextFileCheck.isText(at: try makeFile("b.txt", Array("plain".utf8))))
        #expect(TextFileCheck.isText(at: try makeFile("data.json", Array("{}".utf8))))
    }

    @Test func extensionlessAndUnknownExtensionTextIsAccepted() throws {
        #expect(TextFileCheck.isText(at: try makeFile("README", Array("no extension".utf8))))
        #expect(TextFileCheck.isText(at: try makeFile("weird.xyz123", Array("some text".utf8))))
    }

    @Test func emptyFileIsAccepted() throws {
        #expect(TextFileCheck.isText(at: try makeFile("empty.md", [])))
    }

    @Test func knownNonTextTypesAreRejected() throws {
        #expect(!TextFileCheck.isText(at: try makeFile("pic.png", [0x89, 0x50, 0x4E, 0x47, 0, 0, 0])))
        // Even if the bytes happen to look like text, the type says no.
        #expect(!TextFileCheck.isText(at: try makeFile("doc.pdf", Array("%PDF-1.4 header".utf8))))
        #expect(!TextFileCheck.isText(at: try makeFile("photo.jpg", Array("not really".utf8))))
    }

    @Test func nulByteMeansBinary() throws {
        #expect(!TextFileCheck.isText(at: try makeFile("blob.xyz123", [0x01, 0x00, 0x02])))
    }

    @Test func directoriesAreRejected() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("folder-\(UUID().uuidString).md")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        #expect(!TextFileCheck.isText(at: dir))
    }
}

struct ImageSourceTests {
    private let doc = URL(fileURLWithPath: "/Users/me/docs/readme.md")

    @Test func remoteURLsPassThrough() {
        #expect(ImageSource.resolve("https://x.com/a.png", baseURL: doc)?.absoluteString == "https://x.com/a.png")
    }

    @Test func relativePathsResolveAgainstTheDocumentFolder() {
        #expect(ImageSource.resolve("images/a.png", baseURL: doc)?.path == "/Users/me/docs/images/a.png")
        #expect(ImageSource.resolve("./a.png", baseURL: doc)?.path == "/Users/me/docs/a.png")
    }

    @Test func percentEscapesAreDecodedForFiles() {
        #expect(ImageSource.resolve("images/my%20pic.png", baseURL: doc)?.path == "/Users/me/docs/images/my pic.png")
    }

    @Test func absolutePathsAreKept() {
        #expect(ImageSource.resolve("/tmp/a.png", baseURL: doc)?.path == "/tmp/a.png")
    }

    @Test func relativePathWithoutADocumentIsUnresolvable() {
        #expect(ImageSource.resolve("a.png", baseURL: nil) == nil)
        #expect(ImageSource.resolve("   ", baseURL: doc) == nil)
    }

    @Test func localImagesAreFoundInsideQuotesAndLists() {
        let blocks: [MarkdownBlock] = [
            .image(url: "a.png", alt: "", title: nil, link: nil),
            .image(url: "https://x.com/remote.png", alt: "", title: nil, link: nil),
            .blockquote(blocks: [.image(url: "b.png", alt: "", title: nil, link: nil)]),
            .list(MarkdownList(ordered: false, start: 1, items: [
                ListItem(text: "item", task: nil, children: [.image(url: "c.png", alt: "", title: nil, link: nil)]),
            ])),
        ]
        let found = ImageSource.localImageURLs(in: blocks, baseURL: doc).map { $0.lastPathComponent }
        #expect(found == ["a.png", "b.png", "c.png"])
    }
}

struct FolderAccessTests {
    @Test func commonFolderIsTheDeepestSharedAncestor() {
        let doc = URL(fileURLWithPath: "/Users/me/docs/guide/readme.md")
        let images = [
            URL(fileURLWithPath: "/Users/me/docs/guide/images/a.png"),
            URL(fileURLWithPath: "/Users/me/docs/shared/b.png"),
        ]
        #expect(FolderAccess.commonFolder(for: doc, files: images).path == "/Users/me/docs")
    }

    @Test func imagesBesideTheDocumentGiveTheDocumentFolder() {
        let doc = URL(fileURLWithPath: "/Users/me/docs/readme.md")
        let images = [URL(fileURLWithPath: "/Users/me/docs/a.png")]
        #expect(FolderAccess.commonFolder(for: doc, files: images).path == "/Users/me/docs")
    }
}

struct HTMLTextTests {
    @Test func stripsTagsAndDecodesEntities() {
        #expect(HTMLText.plainText(from: "a <b>bold</b> &amp; &lt;b&gt; &#65;&#x42;") == "a bold & <b> AB")
    }

    @Test func lineBreakBecomesNewline() {
        #expect(HTMLText.plainText(from: "one<br>two<br/>three") == "one\ntwo\nthree")
    }

    @Test func commentsAreRemoved() {
        #expect(HTMLText.plainText(from: "a<!-- hidden -->b") == "ab")
    }

    @Test func codeSpansAreLeftAlone() {
        let out = HTMLText.outsideCodeSpans("<b>x</b> `<b>y</b>`") { HTMLText.plainText(from: $0) }
        #expect(out == "x `<b>y</b>`")
    }
}

struct InlineMarkdownTests {
    @Test func plainTextStripsFormatting() {
        #expect(InlineMarkdown.plainText("some **bold**, *italic* and `code`") == "some bold, italic and code")
    }

    @Test func linkTextIsKeptWithoutTheURL() {
        #expect(InlineMarkdown.plainText("see [the docs](https://x.com) now") == "see the docs now")
    }

    @Test func htmlTagsAreStrippedOutsideCodeOnly() {
        #expect(InlineMarkdown.plainText("a <b>b</b> `<i>`") == "a b <i>")
    }
}

struct EntityTests {
    private func isStyled(_ source: String) -> Bool {
        InlineMarkdown.attributed(source).runs.contains {
            guard let intent = $0.inlinePresentationIntent else { return false }
            return !intent.isEmpty && !intent.contains(.code)
        }
    }

    @Test func numericEntitiesForMarkdownCharactersStayLiteral() {
        // "&#42;not bold&#42;" used to become *not bold* → bold "not bold".
        #expect(InlineMarkdown.plainText("&#42;not bold&#42;") == "*not bold*")
        #expect(!isStyled("&#42;not bold&#42;"))
        #expect(InlineMarkdown.plainText("&#95;a&#95;") == "_a_")
        #expect(!isStyled("&#95;a&#95;"))
    }

    @Test func entitiesAreDecodedExactlyOnce() {
        #expect(InlineMarkdown.plainText("&amp;lt; once") == "&lt; once")
        #expect(InlineMarkdown.plainText("&lt;b&gt; literal") == "<b> literal")
    }

    @Test func fullNamedEntitySetIsSupported() {
        #expect(InlineMarkdown.plainText("&copy; &hearts; &rarr; &frac12;") == "© ♥ → ½")
    }

    @Test func entitiesInsideCodeSpansAreLeftAlone() {
        #expect(InlineMarkdown.plainText("`&#42;`") == "&#42;")
    }

    @Test func unknownEntitiesAndBareAmpersandsSurvive() {
        #expect(InlineMarkdown.plainText("AT&T &unknownthing;") == "AT&T &unknownthing;")
    }

    @Test func htmlBlockEntitiesAreDecodedOnlyAtRenderTime() {
        // Used to be decoded by the parser AND the renderer: "&lt;b&gt;" became
        // "<b>", which the renderer then stripped as a tag.
        let blocks = MarkdownParser.parse("<p>Use &lt;b&gt; for bold</p>")
        #expect(blocks == [.paragraph(text: "Use &lt;b&gt; for bold")])
        #expect(InlineMarkdown.plainText("Use &lt;b&gt; for bold") == "Use <b> for bold")
    }

    @Test func htmlBlockMarkdownCharacterEntitiesStayLiteral() {
        guard case .paragraph(let text)? = MarkdownParser.parse("<p>&#42;x&#42;</p>").first else {
            Issue.record("expected a paragraph"); return
        }
        #expect(InlineMarkdown.plainText(text) == "*x*")
        #expect(!isStyled(text))
    }

    @Test func headingTitlesAndAnchorsSeeDecodedText() {
        let blocks = MarkdownParser.parse("## AT&amp;T")
        #expect(TOCEntry.entries(for: blocks).map(\.title) == ["AT&T"])
        #expect(HeadingAnchor.index(for: blocks)["att"] == 0)
    }

    @Test func plainTextCanSkipEntityDecoding() {
        #expect(HTMLText.plainText(from: "a &amp; <b>x</b>", decodeEntities: false) == "a &amp; x")
        #expect(HTMLText.plainText(from: "a &amp; <b>x</b>") == "a & x")
    }
}

struct FindTests {
    @Test func matchingIsCaseAndDiacriticInsensitive() {
        #expect(TextMatcher.count(of: "resume", in: "Résumé, RESUME, resume") == 3)
    }

    @Test func matchesDoNotOverlap() {
        #expect(TextMatcher.count(of: "aa", in: "aaaa") == 2)
    }

    @Test func emptyQueryMatchesNothing() {
        #expect(TextMatcher.count(of: "", in: "anything") == 0)
    }

    @Test func indexerPathsFollowTheViewTreeScheme() {
        // These paths MUST match what MarkdownView threads through its views,
        // or highlights land on the wrong text.
        let src = """
        # Title

        - item one
          - nested

        > quoted

        | H1 | H2 |
        | -- | -- |
        | a | b |
        """
        let leaves = FindIndexer.collect(blocks: MarkdownParser.parse(src))
        let byText = Dictionary(uniqueKeysWithValues: leaves.map { ($0.text, $0.path) })
        #expect(byText["Title"] == [0])
        #expect(byText["item one"] == [1, 0])
        #expect(byText["nested"] == [1, 0, 0, 0])      // list → item → child list → item
        #expect(byText["quoted"] == [2, 0])
        #expect(byText["H1"] == [3, -1, 0])
        #expect(byText["b"] == [3, 0, 1])
    }
}
