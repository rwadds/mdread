import Testing
@testable import mdread

/// Block-level parsing. Most cases here pin down bugs that were found and
/// fixed, so they can't quietly come back.
struct HeadingParsingTests {
    @Test func atxHeadings() {
        #expect(MarkdownParser.parse("# One\n## Two\n###### Six") == [
            .heading(level: 1, text: "One"),
            .heading(level: 2, text: "Two"),
            .heading(level: 6, text: "Six"),
        ])
    }

    @Test func trailingHashIsKeptWhenNotAClosingSequence() {
        // "## Why C#" used to lose its "#" and become "Why C".
        #expect(MarkdownParser.parse("## Why C#") == [.heading(level: 2, text: "Why C#")])
        #expect(MarkdownParser.parse("### F# notes") == [.heading(level: 3, text: "F# notes")])
    }

    @Test func closingHashSequenceIsStripped() {
        #expect(MarkdownParser.parse("## Closed ##") == [.heading(level: 2, text: "Closed")])
        #expect(MarkdownParser.parse("#### C# ####") == [.heading(level: 4, text: "C#")])
    }

    @Test func sevenHashesIsNotAHeading() {
        #expect(MarkdownParser.parse("####### seven") == [.paragraph(text: "####### seven")])
    }

    @Test func hashWithoutSpaceIsNotAHeading() {
        #expect(MarkdownParser.parse("#nospace") == [.paragraph(text: "#nospace")])
    }

    @Test func emptyHeadingsAreDropped() {
        // A lone "#" used to show up as a literal "#".
        #expect(MarkdownParser.parse("#").isEmpty)
        #expect(MarkdownParser.parse("###").isEmpty)
        #expect(MarkdownParser.parse("# #").isEmpty)
        #expect(MarkdownParser.parse("## ##").isEmpty)
        #expect(MarkdownParser.parse("# ").isEmpty)
    }

    @Test func emptyHeadingBetweenParagraphsLeavesNoTrace() {
        #expect(MarkdownParser.parse("before\n\n#\n\nafter") == [
            .paragraph(text: "before"),
            .paragraph(text: "after"),
        ])
    }

    @Test func emptyHeadingEndsAParagraph() {
        #expect(MarkdownParser.parse("text\n#\nmore") == [
            .paragraph(text: "text"),
            .paragraph(text: "more"),
        ])
    }

    @Test func hashRunsThatAreNotHeadingsStayText() {
        #expect(MarkdownParser.parse("#######") == [.paragraph(text: "#######")])
        #expect(MarkdownParser.parse("#hashtag") == [.paragraph(text: "#hashtag")])
    }

    @Test func emptyHeadingsDoNotAppearInTheOutline() {
        #expect(TOCEntry.entries(for: MarkdownParser.parse("# Real\n\n#\n\n## Also real")).map(\.title) == ["Real", "Also real"])
    }

    @Test func setextHeadings() {
        #expect(MarkdownParser.parse("Title\n=====\n\nSub\n---") == [
            .heading(level: 1, text: "Title"),
            .heading(level: 2, text: "Sub"),
        ])
    }
}

struct CodeFenceTests {
    @Test func plainFenceWithLanguage() {
        #expect(MarkdownParser.parse("```swift\nlet x = 1\n```") == [
            .codeBlock(language: "swift", code: "let x = 1"),
        ])
    }

    @Test func fenceWithoutLanguage() {
        #expect(MarkdownParser.parse("```\nplain\n```") == [.codeBlock(language: nil, code: "plain")])
    }

    @Test func fourBacktickFenceContainsThreeBacktickFence() {
        let src = "````md\n```js\nx\n```\n````\nafter"
        #expect(MarkdownParser.parse(src) == [
            .codeBlock(language: "md", code: "```js\nx\n```"),
            .paragraph(text: "after"),
        ])
    }

    @Test func closingFenceMustNotCarryAnInfoString() {
        // A "```js" line inside a block is content, not a closing fence.
        #expect(MarkdownParser.parse("```\na\n```js\nb\n```") == [
            .codeBlock(language: nil, code: "a\n```js\nb"),
        ])
    }

    @Test func tildeFenceCanContainBackticks() {
        #expect(MarkdownParser.parse("~~~\n```\ninner\n```\n~~~") == [
            .codeBlock(language: nil, code: "```\ninner\n```"),
        ])
    }

    @Test func tripleBackticksOnOneLineAreInlineCode() {
        #expect(MarkdownParser.parse("```foo``` is inline") == [.paragraph(text: "```foo``` is inline")])
    }

    @Test func indentedFenceStripsItsIndentFromContent() {
        #expect(MarkdownParser.parse("  ```\n  a\n    b\n  ```") == [
            .codeBlock(language: nil, code: "a\n  b"),
        ])
    }

    @Test func unclosedFenceRunsToEndOfDocument() {
        #expect(MarkdownParser.parse("```\nnever closed") == [.codeBlock(language: nil, code: "never closed")])
    }
}

struct IndentedCodeTests {
    @Test func fourSpacesMakeACodeBlock() {
        #expect(MarkdownParser.parse("    let x = 1\n    let y = 2") == [
            .codeBlock(language: nil, code: "let x = 1\nlet y = 2"),
        ])
    }

    @Test func tabIndentMakesACodeBlock() {
        #expect(MarkdownParser.parse("\tcode") == [.codeBlock(language: nil, code: "code")])
    }

    @Test func blankLinesInsideAreKeptButTrailingOnesAreNot() {
        #expect(MarkdownParser.parse("    a\n\n    b\n\ntext") == [
            .codeBlock(language: nil, code: "a\n\nb"),
            .paragraph(text: "text"),
        ])
    }

    @Test func extraIndentIsPreserved() {
        #expect(MarkdownParser.parse("    if x {\n        y()\n    }") == [
            .codeBlock(language: nil, code: "if x {\n    y()\n}"),
        ])
    }

    @Test func markdownSyntaxInsideIsLiteral() {
        #expect(MarkdownParser.parse("    # not a heading\n    - not a list") == [
            .codeBlock(language: nil, code: "# not a heading\n- not a list"),
        ])
    }

    @Test func indentedLineDirectlyAfterParagraphContinuesIt() {
        #expect(MarkdownParser.parse("text\n    more") == [.paragraph(text: "text more")])
    }

    @Test func threeSpacesIsNotCode() {
        #expect(MarkdownParser.parse("   ```\nx\n   ```") == [.codeBlock(language: nil, code: "x")])
        #expect(MarkdownParser.parse("   plain") == [.paragraph(text: "plain")])
    }

    @Test func indentedContentUnderAListItemStaysInTheItem() {
        #expect(MarkdownParser.parse("- item\n\n    more") == [
            .list(MarkdownList(ordered: false, start: 1, items: [
                ListItem(text: "item", task: nil, children: [.paragraph(text: "more")]),
            ])),
        ])
    }
}

struct ListParsingTests {
    @Test func unorderedAndOrdered() {
        let blocks = MarkdownParser.parse("- a\n- b\n\n3. c\n4. d")
        #expect(blocks == [
            .list(MarkdownList(ordered: false, start: 1, items: [
                ListItem(text: "a", task: nil, children: []),
                ListItem(text: "b", task: nil, children: []),
            ])),
            .list(MarkdownList(ordered: true, start: 3, items: [
                ListItem(text: "c", task: nil, children: []),
                ListItem(text: "d", task: nil, children: []),
            ])),
        ])
    }

    @Test func taskItems() {
        let blocks = MarkdownParser.parse("- [x] done\n- [ ] todo")
        #expect(blocks == [.list(MarkdownList(ordered: false, start: 1, items: [
            ListItem(text: "done", task: .done, children: []),
            ListItem(text: "todo", task: .open, children: []),
        ]))])
    }

    @Test func nestedList() {
        let blocks = MarkdownParser.parse("- a\n  - b\n- c")
        let inner = MarkdownBlock.list(MarkdownList(ordered: false, start: 1, items: [
            ListItem(text: "b", task: nil, children: []),
        ]))
        #expect(blocks == [.list(MarkdownList(ordered: false, start: 1, items: [
            ListItem(text: "a", task: nil, children: [inner]),
            ListItem(text: "c", task: nil, children: []),
        ]))])
    }

    @Test func wrappedLineJoinsTheItem() {
        #expect(MarkdownParser.parse("- a long\n  wrapped line\n- b") == [
            .list(MarkdownList(ordered: false, start: 1, items: [
                ListItem(text: "a long wrapped line", task: nil, children: []),
                ListItem(text: "b", task: nil, children: []),
            ])),
        ])
    }

    @Test func codeFenceInsideItemIsAChildBlock() {
        // Used to be glued into the item text as "Install: ```sh brew install x ```".
        let src = "1. Install:\n   ```sh\n   brew install x\n   ```\n2. Run it"
        #expect(MarkdownParser.parse(src) == [
            .list(MarkdownList(ordered: true, start: 1, items: [
                ListItem(text: "Install:", task: nil, children: [
                    .codeBlock(language: "sh", code: "brew install x"),
                ]),
                ListItem(text: "Run it", task: nil, children: []),
            ])),
        ])
    }

    @Test func blankLinesAroundFenceKeepTheListTogether() {
        let src = "1. Install:\n\n   ```sh\n   brew install x\n   ```\n\n2. Run it"
        let blocks = MarkdownParser.parse(src)
        #expect(blocks.count == 1)
        guard case .list(let list) = blocks[0] else { Issue.record("expected a list"); return }
        #expect(list.items.count == 2)
        #expect(list.items[0].children == [.codeBlock(language: "sh", code: "brew install x")])
    }

    @Test func indentedParagraphAfterBlankLineBelongsToTheItem() {
        #expect(MarkdownParser.parse("- one\n\n  more about one\n- two") == [
            .list(MarkdownList(ordered: false, start: 1, items: [
                ListItem(text: "one", task: nil, children: [.paragraph(text: "more about one")]),
                ListItem(text: "two", task: nil, children: []),
            ])),
        ])
    }

    @Test func unindentedParagraphEndsTheList() {
        #expect(MarkdownParser.parse("- a\n\nNot in list") == [
            .list(MarkdownList(ordered: false, start: 1, items: [ListItem(text: "a", task: nil, children: [])])),
            .paragraph(text: "Not in list"),
        ])
    }
}

struct BlockquoteTests {
    @Test func multiParagraphQuote() {
        #expect(MarkdownParser.parse("> one\n>\n> two") == [
            .blockquote(blocks: [.paragraph(text: "one"), .paragraph(text: "two")]),
        ])
    }

    @Test func lazyContinuationOfWrappedText() {
        #expect(MarkdownParser.parse("> a long quote\nthat wraps lazily\n\nafter") == [
            .blockquote(blocks: [.paragraph(text: "a long quote that wraps lazily")]),
            .paragraph(text: "after"),
        ])
    }

    @Test func headingEndsTheQuote() {
        // Used to swallow the heading, dropping it from the table of contents.
        #expect(MarkdownParser.parse("> a quote\n# Next Section\nbody") == [
            .blockquote(blocks: [.paragraph(text: "a quote")]),
            .heading(level: 1, text: "Next Section"),
            .paragraph(text: "body"),
        ])
    }

    @Test func listAndFenceEndTheQuote() {
        #expect(MarkdownParser.parse("> a quote\n- item") == [
            .blockquote(blocks: [.paragraph(text: "a quote")]),
            .list(MarkdownList(ordered: false, start: 1, items: [ListItem(text: "item", task: nil, children: [])])),
        ])
        #expect(MarkdownParser.parse("> a quote\n```\ncode\n```") == [
            .blockquote(blocks: [.paragraph(text: "a quote")]),
            .codeBlock(language: nil, code: "code"),
        ])
    }
}

struct TableParsingTests {
    @Test func alignmentsAndRows() {
        let src = "| A | B | C |\n| :-- | :-: | --: |\n| 1 | 2 | 3 |"
        #expect(MarkdownParser.parse(src) == [
            .table(headers: ["A", "B", "C"],
                   alignments: [.leading, .center, .trailing],
                   rows: [["1", "2", "3"]]),
        ])
    }

    @Test func shortRowsArePaddedAndLongRowsTrimmed() {
        let src = "| A | B |\n| - | - |\n| 1 |\n| 1 | 2 | 3 |"
        #expect(MarkdownParser.parse(src) == [
            .table(headers: ["A", "B"], alignments: [.leading, .leading], rows: [["1", ""], ["1", "2"]]),
        ])
    }

    @Test func escapedPipeStaysInTheCell() {
        let src = "| A |\n| - |\n| x \\| y |"
        #expect(MarkdownParser.parse(src) == [
            .table(headers: ["A"], alignments: [.leading], rows: [["x | y"]]),
        ])
    }
}

struct ImageParsingTests {
    @Test func markdownImageWithTitle() {
        #expect(MarkdownParser.parse("![Alt](pic.png \"Cap\")") == [
            .image(url: "pic.png", alt: "Alt", title: "Cap", link: nil),
        ])
    }

    @Test func imageInProseSplitsTheParagraph() {
        #expect(MarkdownParser.parse("See ![x](y.png) here") == [
            .paragraph(text: "See"),
            .image(url: "y.png", alt: "x", title: nil, link: nil),
            .paragraph(text: "here"),
        ])
    }

    @Test func linkedImageBecomesOneBlockWithALink() {
        // Used to leave a stray "[" above and "](link)" below the image.
        #expect(MarkdownParser.parse("[![Build](https://img.example/b.svg)](https://ci.example.com)") == [
            .image(url: "https://img.example/b.svg", alt: "Build", title: nil, link: "https://ci.example.com"),
        ])
    }

    @Test func severalBadgesOnOneLine() {
        #expect(MarkdownParser.parse("[![A](a.svg)](https://a) [![B](b.svg \"Bee\")](https://b)") == [
            .image(url: "a.svg", alt: "A", title: nil, link: "https://a"),
            .image(url: "b.svg", alt: "B", title: "Bee", link: "https://b"),
        ])
    }

    @Test func ordinaryLinkIsNotAnImage() {
        #expect(MarkdownParser.parse("a [link](https://x) b") == [.paragraph(text: "a [link](https://x) b")])
    }

    @Test func htmlImgInACenteredBlock() {
        let src = "<p align=\"center\">\n  <img src=\"logo.png\" width=\"200\" alt=\"Logo\">\n</p>\n<h1 align=\"center\">Project</h1>"
        #expect(MarkdownParser.parse(src) == [
            .image(url: "logo.png", alt: "Logo", title: nil, link: nil),
            .paragraph(text: "Project"),
        ])
    }

    @Test func htmlImgAttributeForms() {
        #expect(MarkdownParser.parse("<img src='a.png' title='A title' alt='x'>") == [
            .image(url: "a.png", alt: "x", title: "A title", link: nil),
        ])
        #expect(MarkdownParser.parse("<img src=a.png>") == [.image(url: "a.png", alt: "", title: nil, link: nil)])
    }

    @Test func dataSrcIsNotSrc() {
        #expect(MarkdownParser.parse("<img data-src=\"lazy.png\" src=\"real.png\">") == [
            .image(url: "real.png", alt: "", title: nil, link: nil),
        ])
    }

    @Test func htmlImgWithoutSrcIsDropped() {
        #expect(MarkdownParser.parse("<img alt=\"nothing\">").isEmpty)
    }

    @Test func linkedHtmlImageDecodesEntitiesInTheLink() {
        let src = "<a href=\"https://ci.example.com/?a=1&amp;b=2\"><img src=\"b.svg\" alt=\"CI\"></a>"
        #expect(MarkdownParser.parse(src) == [
            .image(url: "b.svg", alt: "CI", title: nil, link: "https://ci.example.com/?a=1&b=2"),
        ])
    }

    @Test func htmlImgMidParagraph() {
        #expect(MarkdownParser.parse("Look at <img src=\"i.png\" alt=\"icon\"> here") == [
            .paragraph(text: "Look at"),
            .image(url: "i.png", alt: "icon", title: nil, link: nil),
            .paragraph(text: "here"),
        ])
    }

    @Test func imagesShownAsCodeStayText() {
        #expect(MarkdownParser.parse("Use `<img src=\"x.png\">` to embed") == [
            .paragraph(text: "Use `<img src=\"x.png\">` to embed"),
        ])
        #expect(MarkdownParser.parse("Use `![a](b.png)` syntax and ![real](r.png)") == [
            .paragraph(text: "Use `![a](b.png)` syntax and"),
            .image(url: "r.png", alt: "real", title: nil, link: nil),
        ])
    }
}

struct HTMLBlockTests {
    @Test func tagsAreStrippedAndBreaksBecomeNewlines() {
        #expect(MarkdownParser.parse("<div align=\"center\">\n  Plain words.<br>Second line.\n</div>") == [
            .paragraph(text: "Plain words.\nSecond line."),
        ])
    }

    @Test func commentOnlyBlockProducesNothing() {
        #expect(MarkdownParser.parse("<!-- just a comment -->").isEmpty)
    }

    @Test func autolinkIsNotAnHTMLBlock() {
        #expect(MarkdownParser.parse("<https://example.com>") == [.paragraph(text: "<https://example.com>")])
    }
}

struct MiscBlockTests {
    @Test func horizontalRules() {
        #expect(MarkdownParser.parse("---\n\n***\n\n___") == [.divider, .divider, .divider])
    }

    @Test func windowsLineEndings() {
        #expect(MarkdownParser.parse("# T\r\n\r\ntext\r\nmore") == [
            .heading(level: 1, text: "T"),
            .paragraph(text: "text more"),
        ])
    }

    @Test func emptyDocument() {
        #expect(MarkdownParser.parse("").isEmpty)
        #expect(MarkdownParser.parse("\n\n  \n").isEmpty)
    }
}
