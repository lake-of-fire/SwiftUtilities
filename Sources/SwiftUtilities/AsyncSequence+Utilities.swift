import Foundation

/// An `AsyncSequence` that yields elements from a synchronous `Sequence`,
/// stopping early if the enclosing `Task` is cancelled.
public struct AsyncSyncSequence<Base: Sequence>: AsyncSequence {
    public typealias Element = Base.Element

    public struct Iterator: AsyncIteratorProtocol {
        private var iterator: Base.Iterator?

        fileprivate init(_ iterator: Base.Iterator) {
            self.iterator = iterator
        }

        public mutating func next() async -> Base.Element? {
            guard !Task.isCancelled, let value = iterator?.next() else {
                iterator = nil
                return nil
            }
            return value
        }
    }

    private let base: Base

    public init(_ base: Base) {
        self.base = base
    }

    public func makeAsyncIterator() -> Iterator {
        Iterator(base.makeIterator())
    }
}

extension AsyncSyncSequence: Sendable where Base: Sendable {}
extension AsyncSyncSequence.Iterator: Sendable where Base.Iterator: Sendable {}

/// Marker protocol for `AsyncSequence` pipelines whose iterators never throw,
/// allowing non-throwing collection via `Array.init(_:)`.
public protocol NonThrowingAsyncSequence: AsyncSequence {}

extension AsyncSyncSequence: NonThrowingAsyncSequence {}
extension AsyncMapSequence: NonThrowingAsyncSequence where Base: NonThrowingAsyncSequence {}
extension AsyncCompactMapSequence: NonThrowingAsyncSequence where Base: NonThrowingAsyncSequence {}
extension AsyncFilterSequence: NonThrowingAsyncSequence where Base: NonThrowingAsyncSequence {}

public extension Sequence {
    /// Adapts this synchronous sequence into an `AsyncSyncSequence`.
    var async: AsyncSyncSequence<Self> {
        AsyncSyncSequence(self)
    }
}

public extension Array {
    /// Collects all elements emitted by a throwing `AsyncSequence`.
    init<Source: AsyncSequence>(_ source: Source) async throws where Source.Element == Element {
        self.init()
        for try await element in source {
            append(element)
        }
    }

    /// Collects all elements emitted by a `NonThrowingAsyncSequence` without requiring `try`.
    init<Source: NonThrowingAsyncSequence>(_ source: Source) async where Source.Element == Element {
        self.init()
        var iterator = source.makeAsyncIterator()
        do {
            while let element = try await iterator.next() {
                append(element)
            }
        } catch {
            assertionFailure("NonThrowingAsyncSequence unexpectedly threw: \(error)")
        }
    }
}
