import Foundation

@usableFromInline
let stableHashMask: UInt64 = 0x00ffffffffffffff

@usableFromInline
let stableHashSeed: UInt64 = 5381

@inlinable
public func stableHash(_ str: String) -> UInt64 {
    var result = stableHashSeed
    for b in str.utf8 {
        result = (result & stableHashMask) * 127 + UInt64(b)
    }
    return result
}

/// Hashes consecutive strings as though their UTF-8 bytes had first been joined.
@inlinable
public func stableHash<Strings: Sequence>(_ strings: Strings) -> UInt64 where Strings.Element == String {
    var result = stableHashSeed
    for string in strings {
        for byte in string.utf8 {
            result = (result & stableHashMask) * 127 + UInt64(byte)
        }
    }
    return result
}

@inlinable
public func stableHash(data: Data) -> UInt64 {
    var result = stableHashSeed
    data.withUnsafeBytes { raw in
        for b in raw {
            result = (result & stableHashMask) * 127 + UInt64(b)
        }
    }
    return result
}

@inlinable
public func stableHashHex(_ hash: UInt64) -> String {
    let hex = String(hash, radix: 16, uppercase: true)
    return hex.utf8.count >= 2 ? hex : "0" + hex
}

/// Zero-allocation, `@inlinable` UTF-8 HTML/XML markup scanning primitives shared across
/// `LakeOfFireReader`, `ManabiReaderCore`, and `ManabiReaderLanguageProcessing`.
public enum UTF8MarkupScanner {
    public enum ConstructSkipResult: Equatable, Sendable {
        case notPresent
        case skipped(nextIndex: Int)
        case unterminated
    }

    @inlinable
    @inline(__always)
    public static func isHTMLWhitespace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0C || byte == 0x0D
    }

    @inlinable
    @inline(__always)
    public static func lowerASCII(_ byte: UInt8) -> UInt8 {
        (byte >= 0x41 && byte <= 0x5A) ? (byte &+ 32) : byte
    }

    @inlinable
    @inline(__always)
    public static func bytesMatchLowercased(
        _ base: UnsafePointer<UInt8>,
        at start: Int,
        count len: Int,
        expected: StaticString
    ) -> Bool {
        guard len == expected.utf8CodeUnitCount, start >= 0, len <= Int.max &- start else { return false }
        return expected.withUTF8Buffer { exp in
            for i in 0..<len {
                if lowerASCII(base[start &+ i]) != exp[i] { return false }
            }
            return true
        }
    }

    @inlinable
    @inline(__always)
    public static func bytesMatchASCIICaseInsensitive(
        _ lowercasedNeedle: [UInt8],
        in base: UnsafePointer<UInt8>,
        count: Int,
        at index: Int
    ) -> Bool {
        let needleCount = lowercasedNeedle.count
        guard index >= 0, index <= count, needleCount <= count &- index else { return false }
        for offset in 0..<needleCount {
            if lowerASCII(base[index &+ offset]) != lowercasedNeedle[offset] {
                return false
            }
        }
        return true
    }

    @inlinable
    @inline(__always)
    public static func scanTagEnd(
        in base: UnsafePointer<UInt8>,
        count: Int,
        from cursor: Int,
        failOnUnquotedLessThan: Bool = true
    ) -> Int? {
        guard cursor >= 0, cursor <= count else { return nil }
        var p = cursor
        var quote: UInt8 = 0
        // 0 = before/in attr name, 1 = after '=' (before attr value), 2 = in unquoted attr value
        var attrState: UInt8 = 0
        while p < count {
            let c = base[p]
            if quote != 0 {
                if c == quote {
                    quote = 0
                    attrState = 0
                }
            } else if c == 0x3E { // '>'
                return p
            } else if failOnUnquotedLessThan && c == 0x3C { // '<'
                return nil
            } else if attrState == 1 {
                if c == 0x22 || c == 0x27 { // '"' or '\''
                    quote = c
                    attrState = 0
                } else if !isHTMLWhitespace(c) {
                    attrState = 2
                }
            } else if attrState == 2 {
                if isHTMLWhitespace(c) {
                    attrState = 0
                }
            } else if c == 0x3D { // '='
                attrState = 1
            }
            p &+= 1
        }
        return nil
    }

    @inlinable
    @inline(__always)
    public static func skipXMLComment(
        in base: UnsafePointer<UInt8>,
        count: Int,
        from index: Int
    ) -> ConstructSkipResult {
        guard index >= 0, index <= count, 4 <= count &- index,
              base[index] == 0x3C, // '<'
              base[index &+ 1] == 0x21, // '!'
              base[index &+ 2] == 0x2D, // '-'
              base[index &+ 3] == 0x2D else { // '-'
            return .notPresent
        }
        var end = index &+ 4
        while 3 <= count &- end {
            if base[end] == 0x2D && base[end &+ 1] == 0x2D && base[end &+ 2] == 0x3E {
                return .skipped(nextIndex: end &+ 3)
            }
            end &+= 1
        }
        return .unterminated
    }

    @inlinable
    @inline(__always)
    public static func skipCDATA(
        in base: UnsafePointer<UInt8>,
        count: Int,
        from index: Int
    ) -> ConstructSkipResult {
        guard index >= 0, index <= count, 9 <= count &- index,
              base[index] == 0x3C, // '<'
              base[index &+ 1] == 0x21, // '!'
              base[index &+ 2] == 0x5B, // '['
              base[index &+ 3] == 0x43, // 'C'
              base[index &+ 4] == 0x44, // 'D'
              base[index &+ 5] == 0x41, // 'A'
              base[index &+ 6] == 0x54, // 'T'
              base[index &+ 7] == 0x41, // 'A'
              base[index &+ 8] == 0x5B else { // '['
            return .notPresent
        }
        var end = index &+ 9
        while 3 <= count &- end {
            if base[end] == 0x5D && base[end &+ 1] == 0x5D && base[end &+ 2] == 0x3E {
                return .skipped(nextIndex: end &+ 3)
            }
            end &+= 1
        }
        return .unterminated
    }

    @inlinable
    @inline(__always)
    public static func skipProcessingInstruction(
        in base: UnsafePointer<UInt8>,
        count: Int,
        from index: Int
    ) -> ConstructSkipResult {
        guard index >= 0, index <= count, 2 <= count &- index,
              base[index] == 0x3C, // '<'
              base[index &+ 1] == 0x3F else { // '?'
            return .notPresent
        }
        var end = index &+ 2
        while 2 <= count &- end {
            if base[end] == 0x3F && base[end &+ 1] == 0x3E {
                return .skipped(nextIndex: end &+ 2)
            }
            end &+= 1
        }
        return .unterminated
    }

    /// Decodes a standard named (`lt`, `gt`, `amp`, `quot`, `apos`, optionally `nbsp`)
    /// or numeric (`&#ddd;`, `&#xhhh;`) entity starting at `ampIndex` (`&`), emitting
    /// decoded UTF-8 bytes via `appendByte` and returning the index after `;`, or `nil`
    /// if the entity is unknown, malformed, or disallowed.
    @inlinable
    @inline(__always)
    public static func decodeEntityUTF8(
        in base: UnsafePointer<UInt8>,
        count: Int,
        from ampIndex: Int,
        includeNBSP: Bool = false,
        rejectC1Controls: Bool = false,
        stopOnLessThan: Bool = true,
        appendByte: (UInt8) -> Void
    ) -> Int? {
        guard ampIndex >= 0, ampIndex <= count, 2 <= count &- ampIndex, base[ampIndex] == 0x26 else { return nil }
        var semi = ampIndex &+ 1
        let isNumeric = base[semi] == 0x23 // '#'
        let maxSpan = isNumeric ? 36 : 12
        let maxSemi = ampIndex &+ min(count &- ampIndex, maxSpan)
        while semi < maxSemi && base[semi] != 0x3B && base[semi] != 0x26 && (!stopOnLessThan || base[semi] != 0x3C) {
            semi &+= 1
        }
        guard semi < maxSemi, base[semi] == 0x3B else { return nil }
        let eStart = ampIndex &+ 1
        let eLen = semi &- eStart
        if eLen == 2 {
            if base[eStart] == 0x6C && base[eStart &+ 1] == 0x74 {
                appendByte(0x3C) // &lt;
                return semi &+ 1
            }
            if base[eStart] == 0x67 && base[eStart &+ 1] == 0x74 {
                appendByte(0x3E) // &gt;
                return semi &+ 1
            }
        } else if eLen == 3 {
            if base[eStart] == 0x61 && base[eStart &+ 1] == 0x6D && base[eStart &+ 2] == 0x70 {
                appendByte(0x26) // &amp;
                return semi &+ 1
            }
        } else if eLen == 4 {
            if base[eStart] == 0x71 && base[eStart &+ 1] == 0x75 && base[eStart &+ 2] == 0x6F && base[eStart &+ 3] == 0x74 {
                appendByte(0x22) // &quot;
                return semi &+ 1
            }
            if base[eStart] == 0x61 && base[eStart &+ 1] == 0x70 && base[eStart &+ 2] == 0x6F && base[eStart &+ 3] == 0x73 {
                appendByte(0x27) // &apos;
                return semi &+ 1
            }
            if includeNBSP && base[eStart] == 0x6E && base[eStart &+ 1] == 0x62 && base[eStart &+ 2] == 0x73 && base[eStart &+ 3] == 0x70 {
                appendByte(0xC2)
                appendByte(0xA0) // &nbsp;
                return semi &+ 1
            }
        }
        if eLen >= 2 && base[eStart] == 0x23 { // '#'
            var codePoint: UInt32 = 0
            if base[eStart &+ 1] == 0x78 || base[eStart &+ 1] == 0x58 {
                guard eLen >= 3 else { return nil }
                for p in (eStart &+ 2)..<semi {
                    let c = base[p]
                    let digit: UInt32
                    if c >= 0x30 && c <= 0x39 { digit = UInt32(c &- 0x30) }
                    else if c >= 0x41 && c <= 0x46 { digit = UInt32(c &- 0x41 &+ 10) }
                    else if c >= 0x61 && c <= 0x66 { digit = UInt32(c &- 0x61 &+ 10) }
                    else { return nil }
                    codePoint = (codePoint &<< 4) | digit
                    if codePoint > 0x10FFFF { return nil }
                }
            } else {
                for p in (eStart &+ 1)..<semi {
                    let c = base[p]
                    guard c >= 0x30 && c <= 0x39 else { return nil }
                    codePoint = codePoint &* 10 &+ UInt32(c &- 0x30)
                    if codePoint > 0x10FFFF { return nil }
                }
            }
            guard codePoint > 0,
                  (!rejectC1Controls || !(codePoint >= 0x80 && codePoint <= 0x9F)),
                  let scalar = UnicodeScalar(codePoint) else { return nil }
            for utf8Byte in scalar.utf8 {
                appendByte(utf8Byte)
            }
            return semi &+ 1
        }
        return nil
    }
}
