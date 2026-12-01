import Foundation
import Testing
@testable import mdread

struct PassageRangeTests {
    @Test func defaultRadiusIsTenBlocks() {
        #expect(PassageCopy.radius == 10)
    }

    @Test func includesRadiusBlocksEitherSide() {
        #expect(PassageCopy.range(around: 20, count: 40, radius: 10) == 10..<31)
        #expect(PassageCopy.range(around: 5, count: 40, radius: 2) == 3..<8)
    }

    @Test func clampsAtTheStart() {
        #expect(PassageCopy.range(around: 0, count: 40, radius: 2) == 0..<3)
        #expect(PassageCopy.range(around: 1, count: 40, radius: 2) == 0..<4)
    }

    @Test func clampsAtTheEnd() {
        #expect(PassageCopy.range(around: 39, count: 40, radius: 2) == 37..<40)
        #expect(PassageCopy.range(around: 38, count: 40, radius: 2) == 36..<40)
    }

    @Test func shortDocumentIsWhollyIncluded() {
        #expect(PassageCopy.range(around: 1, count: 2) == 0..<2)
    }

    @Test func emptyDocumentGivesEmptyRange() {
        #expect(PassageCopy.range(around: 0, count: 0) == 0..<0)
    }
}

@MainActor
struct PassageTextTests {
    @Test func paragraphsAndListsKeepTheirText() {
        let blocks = MarkdownParser.parse("First paragraph.\n\n- one\n- two\n\nLast paragraph.")
        let text = PassageCopy.attributedString(for: blocks, textScale: 1).string
        #expect(text.contains("First paragraph."))
        #expect(text.contains("•\tone"))
        #expect(text.contains("•\ttwo"))
        #expect(text.contains("Last paragraph."))
    }

    @Test func tableCellsAreTabSeparated() {
        let blocks = MarkdownParser.parse("| A | B |\n|---|---|\n| 1 | 2 |")
        let text = PassageCopy.attributedString(for: blocks, textScale: 1).string
        #expect(text.contains("A\tB"))
        #expect(text.contains("1\t2"))
    }

    @Test func inlineMarkupIsNotLeftInTheText() {
        let blocks = MarkdownParser.parse("Some **bold** and `code` text.")
        let text = PassageCopy.attributedString(for: blocks, textScale: 1).string
        #expect(text.contains("Some bold and code text."))
    }
}
