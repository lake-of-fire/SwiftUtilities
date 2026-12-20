import Foundation
import XCTest
@testable import SwiftUtilities

@MainActor
final class NativeMarkdownTextViewTests: XCTestCase {
    func testParseBlocksHeadingsListsLinksBlockquotesDividersAndParagraphs() {
        let markdown = """
        # Top Heading
        ### Section Three

        First line of paragraph one
        second line with [a link](https://example.com).

        Second paragraph after blank line.

        * Unordered star
        - Unordered dash with **[bold link](https://example.org/guide)**
        + Unordered plus
        1. First ordered
        12. Twelfth ordered

        > Quoted line one
        > Quoted line two

        ---
        ***
        ___
        - - -
        """

        let blocks = NativeMarkdownTextView.parseBlocks(markdown)
        XCTAssertEqual(blocks, [
            .heading(id: 0, level: 1, text: "Top Heading"),
            .heading(id: 1, level: 3, text: "Section Three"),
            .paragraph(id: 2, text: "First line of paragraph one second line with [a link](https://example.com)."),
            .paragraph(id: 3, text: "Second paragraph after blank line."),
            .bullet(id: 4, prefix: "•", text: "Unordered star"),
            .bullet(id: 5, prefix: "•", text: "Unordered dash with **[bold link](https://example.org/guide)**"),
            .bullet(id: 6, prefix: "•", text: "Unordered plus"),
            .bullet(id: 7, prefix: "1.", text: "First ordered"),
            .bullet(id: 8, prefix: "12.", text: "Twelfth ordered"),
            .blockquote(id: 9, text: "Quoted line one Quoted line two"),
            .divider(id: 10),
            .divider(id: 11),
            .divider(id: 12),
            .divider(id: 13),
        ])
    }

    func testParseBlocksParagraphSeparationAndNonMatchingSyntaxEdgeCases() {
        let markdown = """
        #NoSpaceHeading
        ####### SevenHashes
        1.NoSpaceOrdered

        > Quote A

        > Quote B
        """

        let blocks = NativeMarkdownTextView.parseBlocks(markdown)
        XCTAssertEqual(blocks, [
            .paragraph(id: 0, text: "#NoSpaceHeading ####### SevenHashes 1.NoSpaceOrdered"),
            .blockquote(id: 1, text: "Quote A"),
            .blockquote(id: 2, text: "Quote B"),
        ])
    }

    func testPitchAccentResourceLinksKeepTheirDestinationAndReadableLabel() throws {
        let url = try XCTUnwrap(URL(string: "https://www.youtube.com/watch?v=O6AoilGEers"))
        let content = NativeMarkdownTextView.inlineContent(
            "**[Japanese Pitch-Accent in 10 Minutes](\(url.absoluteString))** by Dogen (YouTube)"
        )
        XCTAssertEqual(String(content.characters), "Japanese Pitch-Accent in 10 Minutes by Dogen (YouTube)")
        let link = try XCTUnwrap(content.runs.first)
        XCTAssertEqual(link.link, url)
        XCTAssertEqual(String(content[link.range].characters), "Japanese Pitch-Accent in 10 Minutes")
        XCTAssertNil(content.runs.last?.link)
    }
}
