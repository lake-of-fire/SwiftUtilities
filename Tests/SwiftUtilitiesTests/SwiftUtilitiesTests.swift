import XCTest
import Combine
import SwiftUI
@testable import SwiftUtilities

final class StableHashTests: XCTestCase {
    func testConsecutiveStringHashMatchesJoinedInput() {
        let components = ["食べ", "られ", "ない"]

        XCTAssertEqual(stableHash(components), stableHash(components.joined()))
    }

    func testStableHashHexUsesUppercaseAndTwoCharacterMinimumWidth() {
        XCTAssertEqual(stableHashHex(0), "00")
        XCTAssertEqual(stableHashHex(15), "0F")
        XCTAssertEqual(stableHashHex(16), "10")
    }
}

final class DebounceLeadingTrailingTests: XCTestCase {
    var cancellables: Set<AnyCancellable> = []
    
    override func tearDown() {
        cancellables.removeAll()
        super.tearDown()
    }
    
    func testLeadingImmediateAndConditionalTrailing() {
        let queue = DispatchQueue(label: "debounceLeadingTrailing.tests.1")
        let subject = PassthroughSubject<Int, Never>()
        let interval: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(200)
        
        var outputs: [(value: Int, time: TimeInterval)] = []
        let start = Date()
        
        subject
            .debounceLeadingTrailing(for: interval, scheduler: queue)
            .sink(receiveCompletion: { _ in },
                  receiveValue: { value in
                outputs.append((value, Date().timeIntervalSince(start)))
            })
            .store(in: &cancellables)
        
        let exp = expectation(description: "receive outputs")
        
        // Send 3 values within the quiet window
        queue.asyncAfter(deadline: .now() + .milliseconds(0))   { subject.send(1) }
        queue.asyncAfter(deadline: .now() + .milliseconds(50))  { subject.send(2) }
        queue.asyncAfter(deadline: .now() + .milliseconds(100)) { subject.send(3) }
        
        // Allow time for trailing debounce to fire after the last input
        queue.asyncAfter(deadline: .now() + .milliseconds(450)) { exp.fulfill() }
        
        wait(for: [exp], timeout: 1.2)
        
        XCTAssertGreaterThanOrEqual(outputs.count, 2, "Should emit leading and then a trailing for a multi-event burst")
        XCTAssertEqual(outputs.first?.value, 1, "Leading should be the first value")
        // Leading should be effectively immediate (< 80ms)
        if let t0 = outputs.first?.time {
            XCTAssertLessThan(t0, 0.08, "Leading should be emitted immediately, not debounced")
        }
        // Trailing should be last value in burst and occur ~ interval after the last event
        let trailing = outputs.last!
        XCTAssertEqual(trailing.value, 3, "Trailing should be the last value of the burst")
        XCTAssertGreaterThan(trailing.time, 0.28, "Trailing should occur after the debounce window")
    }
    
    func testNoTrailingWhenSingleEvent() {
        let queue = DispatchQueue(label: "debounceLeadingTrailing.tests.2")
        let subject = PassthroughSubject<Int, Never>()
        let interval: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(150)
        
        var outputs: [Int] = []
        
        subject
            .debounceLeadingTrailing(for: interval, scheduler: queue)
            .sink(receiveCompletion: { _ in },
                  receiveValue: { outputs.append($0) })
            .store(in: &cancellables)
        
        let exp = expectation(description: "single")
        queue.async { subject.send(42) }
        queue.asyncAfter(deadline: .now() + .milliseconds(400)) { exp.fulfill() }
        
        wait(for: [exp], timeout: 1.0)
        
        XCTAssertEqual(outputs, [42], "Only the leading value should be emitted when there is no subsequent activity")
    }
    
    func testSeparateBursts() {
        let queue = DispatchQueue(label: "debounceLeadingTrailing.tests.3")
        let subject = PassthroughSubject<Int, Never>()
        let interval: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(120)
        
        var outputs: [Int] = []
        
        subject
            .debounceLeadingTrailing(for: interval, scheduler: queue)
            .sink(receiveCompletion: { _ in },
                  receiveValue: { outputs.append($0) })
            .store(in: &cancellables)
        
        let exp = expectation(description: "bursts")
        
        // Burst A: two events within the window -> leading 10, trailing 11
        queue.async { subject.send(10) }
        queue.asyncAfter(deadline: .now() + .milliseconds(40)) { subject.send(11) }
        
        // Gap > interval to ensure a new burst
        queue.asyncAfter(deadline: .now() + .milliseconds(300)) { subject.send(20) }
        
        // Another value within the second window -> trailing 21
        queue.asyncAfter(deadline: .now() + .milliseconds(340)) { subject.send(21) }
        
        // Enough time for all debounces to fire
        queue.asyncAfter(deadline: .now() + .milliseconds(700)) { exp.fulfill() }
        
        wait(for: [exp], timeout: 2.0)
        
        XCTAssertEqual(outputs, [10, 11, 20, 21],
                       "Should emit leading and conditional trailing per burst")
    }
}

final class UTF8MarkupScannerTests: XCTestCase {
    func testBytesMatchLowercasedGuardsNegativeAndOverflowOffsets() {
        let bytes = Array("DIV".utf8)
        bytes.withUnsafeBufferPointer { buf in
            let base = buf.baseAddress!
            XCTAssertTrue(UTF8MarkupScanner.bytesMatchLowercased(base, at: 0, count: 3, expected: "div"))
            XCTAssertFalse(UTF8MarkupScanner.bytesMatchLowercased(base, at: 0, count: 2, expected: "div"))
            XCTAssertFalse(UTF8MarkupScanner.bytesMatchLowercased(base, at: -1, count: 3, expected: "div"))
            XCTAssertFalse(UTF8MarkupScanner.bytesMatchLowercased(base, at: Int.min, count: 3, expected: "div"))
            XCTAssertFalse(UTF8MarkupScanner.bytesMatchLowercased(base, at: Int.max, count: 3, expected: "div"))
            XCTAssertFalse(UTF8MarkupScanner.bytesMatchLowercased(base, at: Int.max - 2, count: 3, expected: "div"))
            XCTAssertTrue(UTF8MarkupScanner.bytesMatchLowercased(base, at: Int.max, count: 0, expected: ""))
        }
    }

    func testBytesMatchASCIICaseInsensitiveBoundsAndOverflow() {
        let needle = Array("script".utf8)
        let bytes = Array("<SCRIPT>".utf8)
        bytes.withUnsafeBufferPointer { buf in
            let base = buf.baseAddress!
            XCTAssertTrue(UTF8MarkupScanner.bytesMatchASCIICaseInsensitive(needle, in: base, count: buf.count, at: 1))
            XCTAssertFalse(UTF8MarkupScanner.bytesMatchASCIICaseInsensitive(needle, in: base, count: buf.count, at: -1))
            XCTAssertFalse(UTF8MarkupScanner.bytesMatchASCIICaseInsensitive(needle, in: base, count: buf.count, at: buf.count))
            XCTAssertFalse(UTF8MarkupScanner.bytesMatchASCIICaseInsensitive(needle, in: base, count: buf.count, at: Int.max))
            XCTAssertFalse(UTF8MarkupScanner.bytesMatchASCIICaseInsensitive(needle, in: base, count: -1, at: 0))
            XCTAssertFalse(UTF8MarkupScanner.bytesMatchASCIICaseInsensitive(needle, in: base, count: 0, at: 0))
            XCTAssertTrue(UTF8MarkupScanner.bytesMatchASCIICaseInsensitive([], in: base, count: 0, at: 0))
            XCTAssertFalse(UTF8MarkupScanner.bytesMatchASCIICaseInsensitive([], in: base, count: -1, at: 0))
        }
    }

    func testScanTagEndAndConstructSkippersHandleInvalidIndicesAndEmptyBuffers() {
        var sentinel: UInt8 = 0x3C
        withUnsafePointer(to: &sentinel) { emptyPtr in
            XCTAssertNil(UTF8MarkupScanner.scanTagEnd(in: emptyPtr, count: 0, from: 0))
            XCTAssertNil(UTF8MarkupScanner.scanTagEnd(in: emptyPtr, count: 0, from: -1))
            XCTAssertNil(UTF8MarkupScanner.scanTagEnd(in: emptyPtr, count: -5, from: 0))
            XCTAssertNil(UTF8MarkupScanner.scanTagEnd(in: emptyPtr, count: 0, from: Int.max))

            XCTAssertEqual(UTF8MarkupScanner.skipXMLComment(in: emptyPtr, count: 0, from: 0), .notPresent)
            XCTAssertEqual(UTF8MarkupScanner.skipXMLComment(in: emptyPtr, count: 0, from: -1), .notPresent)
            XCTAssertEqual(UTF8MarkupScanner.skipXMLComment(in: emptyPtr, count: -1, from: 0), .notPresent)
            XCTAssertEqual(UTF8MarkupScanner.skipXMLComment(in: emptyPtr, count: Int.max, from: Int.max), .notPresent)
            XCTAssertEqual(UTF8MarkupScanner.skipXMLComment(in: emptyPtr, count: Int.max, from: Int.max - 3), .notPresent)

            XCTAssertEqual(UTF8MarkupScanner.skipCDATA(in: emptyPtr, count: 0, from: 0), .notPresent)
            XCTAssertEqual(UTF8MarkupScanner.skipCDATA(in: emptyPtr, count: 0, from: -1), .notPresent)
            XCTAssertEqual(UTF8MarkupScanner.skipCDATA(in: emptyPtr, count: -1, from: 0), .notPresent)
            XCTAssertEqual(UTF8MarkupScanner.skipCDATA(in: emptyPtr, count: Int.max, from: Int.max - 8), .notPresent)

            XCTAssertEqual(UTF8MarkupScanner.skipProcessingInstruction(in: emptyPtr, count: 0, from: 0), .notPresent)
            XCTAssertEqual(UTF8MarkupScanner.skipProcessingInstruction(in: emptyPtr, count: 0, from: -1), .notPresent)
            XCTAssertEqual(UTF8MarkupScanner.skipProcessingInstruction(in: emptyPtr, count: -1, from: 0), .notPresent)
            XCTAssertEqual(UTF8MarkupScanner.skipProcessingInstruction(in: emptyPtr, count: Int.max, from: Int.max - 1), .notPresent)
        }

        let comment = Array("<!--ok-->".utf8)
        comment.withUnsafeBufferPointer { buf in
            let base = buf.baseAddress!
            XCTAssertEqual(UTF8MarkupScanner.skipXMLComment(in: base, count: buf.count, from: 0), .skipped(nextIndex: 9))
            XCTAssertEqual(UTF8MarkupScanner.skipXMLComment(in: base, count: 6, from: 0), .unterminated)
            XCTAssertEqual(UTF8MarkupScanner.skipXMLComment(in: base, count: buf.count, from: buf.count), .notPresent)
        }

        let cdata = Array("<![CDATA[x]]>".utf8)
        cdata.withUnsafeBufferPointer { buf in
            let base = buf.baseAddress!
            XCTAssertEqual(UTF8MarkupScanner.skipCDATA(in: base, count: buf.count, from: 0), .skipped(nextIndex: 13))
            XCTAssertEqual(UTF8MarkupScanner.skipCDATA(in: base, count: 11, from: 0), .unterminated)
        }

        let pi = Array("<?xml?>".utf8)
        pi.withUnsafeBufferPointer { buf in
            let base = buf.baseAddress!
            XCTAssertEqual(UTF8MarkupScanner.skipProcessingInstruction(in: base, count: buf.count, from: 0), .skipped(nextIndex: 7))
            XCTAssertEqual(UTF8MarkupScanner.skipProcessingInstruction(in: base, count: 5, from: 0), .unterminated)
        }
    }

    func testDecodeEntityUTF8BoundsOverflowAndLeadingAmpersand() {
        func decode(_ string: String, from index: Int = 0, countOverride: Int? = nil) -> (Int?, [UInt8]) {
            let bytes = Array(string.utf8)
            var out: [UInt8] = []
            let next: Int? = bytes.withUnsafeBufferPointer { buf in
                let count = countOverride ?? buf.count
                if let base = buf.baseAddress {
                    return UTF8MarkupScanner.decodeEntityUTF8(in: base, count: count, from: index) { out.append($0) }
                }
                var sentinel: UInt8 = 0
                return withUnsafePointer(to: &sentinel) {
                    UTF8MarkupScanner.decodeEntityUTF8(in: $0, count: count, from: index) { out.append($0) }
                }
            }
            return (next, out)
        }

        let valid = decode("&lt;")
        XCTAssertEqual(valid.0, 4)
        XCTAssertEqual(valid.1, [0x3C])

        let nonAmp = decode("xlt;")
        XCTAssertNil(nonAmp.0)
        XCTAssertTrue(nonAmp.1.isEmpty)

        XCTAssertNil(decode("", from: 0).0)
        XCTAssertNil(decode("&", from: 0).0)
        XCTAssertNil(decode("&lt;", from: -1).0)
        XCTAssertNil(decode("&lt;", from: 4).0)
        XCTAssertNil(decode("&lt;", from: Int.max).0)
        XCTAssertNil(decode("&lt;", from: 0, countOverride: -1).0)
        XCTAssertNil(decode("&lt;", from: Int.max - 1, countOverride: Int.max).0)
    }

    func testChunksOfCountAndUniquedOn() {
        XCTAssertEqual([1, 2, 3, 4, 5].chunks(ofCount: 2).map(Array.init), [[1, 2], [3, 4], [5]])
        XCTAssertEqual(([] as [Int]).chunks(ofCount: 3).map(Array.init), [])

        let slice = [10, 20, 30, 40, 50][1..<5]
        XCTAssertEqual(slice.chunks(ofCount: 2).map(Array.init), [[20, 30], [40, 50]])

        let pairs = [(1, "a"), (2, "b"), (1, "c"), (3, "d"), (2, "e")]
        let uniqued = pairs.uniqued(on: \.0)
        XCTAssertEqual(uniqued.map(\.0), [1, 2, 3])
        XCTAssertEqual(uniqued.map(\.1), ["a", "b", "d"])
    }

    func testAsyncSyncSequenceAndArrayCollection() async throws {
        let mapped = await Array([1, 2, 3, 4].async.map { $0 * 10 }.compactMap { $0 >= 20 ? $0 : nil })
        XCTAssertEqual(mapped, [20, 30, 40])

        let filtered = await Array([1, 2, 3, 4].async.filter { $0.isMultiple(of: 2) })
        XCTAssertEqual(filtered, [2, 4])

        enum SampleError: Error { case boom }
        let throwingStream = AsyncThrowingStream<Int, Error> { continuation in
            continuation.yield(1)
            continuation.finish(throwing: SampleError.boom)
        }
        do {
            _ = try await Array(throwingStream.map { $0 * 2 })
            XCTFail("Expected throwing AsyncMapSequence to propagate error")
        } catch is SampleError {
            // Expected
        }
    }
}

final class Wave3BSwiftUtilitiesTests: XCTestCase {
    private var cancellables: Set<AnyCancellable> = []

    override func tearDown() {
        cancellables.removeAll()
        super.tearDown()
    }

    func testUnescapeHTMLDecodesAmpersandLastAndRoundTrips() {
        XCTAssertEqual("&amp;quot;".unescapeHTML(), "&quot;")
        XCTAssertEqual("&amp;lt;tag&amp;gt;".unescapeHTML(), "&lt;tag&gt;")
        let raw = "<b>\"a\" & 'b' &amp;quot;</b>"
        XCTAssertEqual(raw.escapeHtml().unescapeHTML(), raw)
    }

    func testDebounceLeadingTrailingHandlesSynchronousPrefixBurst() {
        let queue = DispatchQueue(label: "debounceLeadingTrailing.tests.sync")
        let keepAlive = PassthroughSubject<Int, Never>()
        var outputs: [Int] = []
        let exp = expectation(description: "sync prefix trailing")

        [1, 2, 3].publisher
            .append(keepAlive)
            .debounceLeadingTrailing(for: .milliseconds(100), scheduler: queue)
            .sink { value in
                outputs.append(value)
                if outputs.count == 2 {
                    exp.fulfill()
                }
            }
            .store(in: &cancellables)

        wait(for: [exp], timeout: 1.0)
        XCTAssertEqual(outputs, [1, 3])
        keepAlive.send(completion: .finished)
    }

    func testDebounceLeadingTrailingSingleElementEmitsOnlyLeading() {
        let queue = DispatchQueue(label: "debounceLeadingTrailing.tests.singleSync")
        var outputs: [Int] = []
        let exp = expectation(description: "single sync")

        [42].publisher
            .debounceLeadingTrailing(for: .milliseconds(80), scheduler: queue)
            .sink { outputs.append($0) }
            .store(in: &cancellables)

        queue.asyncAfter(deadline: .now() + .milliseconds(250)) { exp.fulfill() }
        wait(for: [exp], timeout: 1.0)
        XCTAssertEqual(outputs, [42])
    }
}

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
}

final class ColorRawRepresentableCacheTests: XCTestCase {
    override func tearDown() {
        ColorCache.shared.removeAll()
        super.tearDown()
    }

    func testConcurrentRawValueDecodingIsThreadSafeAndBounded() {
        ColorCache.shared.removeAll()
        let rawValues = (0..<300).map { index in
            Color(
                red: Double(index % 100) / 100.0,
                green: Double((index / 100) % 10) / 10.0,
                blue: Double(index) / 300.0
            ).rawValue
        }

        let lock = NSLock()
        var decodedCount = 0
        DispatchQueue.concurrentPerform(iterations: rawValues.count * 2) { iteration in
            let rawValue = rawValues[iteration % rawValues.count]
            if Color(rawValue: rawValue) != nil {
                lock.lock()
                decodedCount += 1
                lock.unlock()
            }
        }

        XCTAssertEqual(decodedCount, rawValues.count * 2)
        XCTAssertGreaterThan(ColorCache.shared.count, 0)
        XCTAssertLessThanOrEqual(ColorCache.shared.count, ColorCache.maxEntries)
    }

    func testInvalidBase64FallsBackToBlackWithoutCachingFailure() {
        ColorCache.shared.removeAll()
        let color = Color(rawValue: "!!!not-valid-base64!!!")
        XCTAssertEqual(color, .black)
        XCTAssertEqual(ColorCache.shared.count, 0)
    }
}
