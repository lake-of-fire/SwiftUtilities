import Combine
import Foundation
import UniformTypeIdentifiers
import XCTest
@testable import SwiftUtilities

#if os(iOS)
import UIKit
#endif

final class Wave7SwiftUtilitiesRegressionTests: XCTestCase {
    // U1: debounceLeadingTrailing honors downstream demand (Combine .values)
    func testDebounceLeadingTrailingRespectsDemandWithAsyncSequence() async {
        let queue = DispatchQueue(label: "wave7.debounce.just")
        var single: [Int] = []
        for await value in Just(42).debounceLeadingTrailing(for: .milliseconds(40), scheduler: queue).values {
            single.append(value)
        }
        XCTAssertEqual(single, [42])

        let keepAlive = PassthroughSubject<Int, Never>()
        var burst: [Int] = []
        let consumer = Task {
            for await value in [1, 2, 3].publisher.append(keepAlive)
                .debounceLeadingTrailing(for: .milliseconds(40), scheduler: queue)
                .values {
                burst.append(value)
                if value == 1 {
                    try? await Task.sleep(nanoseconds: 120_000_000)
                } else if value == 3 {
                    keepAlive.send(completion: .finished)
                }
            }
        }
        try? await Task.sleep(nanoseconds: 350_000_000)
        keepAlive.send(completion: .finished)
        await consumer.value
        XCTAssertEqual(burst, [1, 3])
    }

    // U2: ManabiSystemUIFontCSS never traps on Int.max/1e30 or emits nanpx/infpx
    func testManabiSystemUIFontCSSHandlesOverflowAndNonFiniteValues() {
        let huge = ManabiSystemUIFontCSS.cssVariableValues(from: [
            .body: CGFloat(Int.max),
            .headline: 1e30,
            .title: -1e30
        ])
        for (_, css) in huge {
            XCTAssertTrue(css.hasSuffix("px"), css)
            XCTAssertFalse(css.contains("nan"), css)
            XCTAssertFalse(css.contains("inf"), css)
        }

        let fallback = ManabiSystemUIFontCSS.cssVariableValues(from: ManabiSystemUIFontCSS.fallbackSizeMap())
        let nonFinite = ManabiSystemUIFontCSS.cssVariableValues(from: [
            .body: .nan,
            .title: .infinity,
            .caption: -.infinity
        ])
        XCTAssertEqual(nonFinite["--manabi-system-font-size-body"], fallback["--manabi-system-font-size-body"])
        XCTAssertEqual(nonFinite["--manabi-system-font-size-title"], fallback["--manabi-system-font-size-title"])
        XCTAssertEqual(nonFinite["--manabi-system-font-size-caption"], fallback["--manabi-system-font-size-caption"])
    }

    // U3: URL.contains checks UTType from extension directly instead of MIME fallback
    func testURLContainsUTTypeHandlesExtensionsWithoutPreferredMIMEType() {
        XCTAssertTrue(URL(fileURLWithPath: "/tmp/app.log").contains(.plainText))
        XCTAssertTrue(URL(fileURLWithPath: "/tmp/file.swift").contains(.sourceCode))
        XCTAssertTrue(URL(fileURLWithPath: "/tmp/Info.plist").contains(.propertyList))
        XCTAssertTrue(URL(fileURLWithPath: "/tmp/book.epub").contains(.epub))
        XCTAssertFalse(URL(fileURLWithPath: "/tmp/noext").contains(.data))
    }

    #if os(iOS)
    @available(iOS 16, *)
    @MainActor
    func testUndimmedSheetDelayedUpdateDoesNotRetainController() async {
        weak var weakController: UndimmedSheetPresentation.Controller?
        do {
            let controller = UndimmedSheetPresentation.Controller(largestUndimmedDetent: .medium)
            weakController = controller
            controller.scheduleDelayedUpdate()
            controller.update(largestUndimmedDetent: .large)
            controller.scheduleDelayedUpdate()
        }
        XCTAssertNil(weakController)
    }
    #endif
}
