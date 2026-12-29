import Foundation

public extension Array {
    /// Splits the array into contiguous arrays of at most `size` elements.
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0 ..< Swift.min($0 + size, count)])
        }
    }
}

public extension Collection {
    /// Splits the collection into contiguous slices of at most `count` elements.
    /// Prefer Swift Algorithms' lazy view when both modules are imported.
    @_disfavoredOverload
    func chunks(ofCount count: Int) -> [SubSequence] {
        precondition(count > 0, "Cannot chunk with count <= 0")
        var result: [SubSequence] = []
        var index = startIndex
        while index < endIndex {
            let next = self.index(index, offsetBy: count, limitedBy: endIndex) ?? endIndex
            result.append(self[index..<next])
            index = next
        }
        return result
    }
}

public extension Sequence {
    /// Returns the elements in encounter order, keeping only the first element
    /// for each distinct value produced by `projection`.
    /// Keep calls unambiguous for clients that also import Swift Algorithms.
    @_disfavoredOverload
    func uniqued<Subject: Hashable>(on projection: (Element) throws -> Subject) rethrows -> [Element] {
        var seen = Set<Subject>()
        var result: [Element] = []
        for element in self {
            if seen.insert(try projection(element)).inserted {
                result.append(element)
            }
        }
        return result
    }
}
