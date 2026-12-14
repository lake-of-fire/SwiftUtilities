// TODO: Can't be public..?
// Forked from https://medium.com/geekculture/using-appstorage-with-swiftui-colors-and-some-nskeyedarchiver-magic-a38038383c5e
import SwiftUI

#if os(iOS) || os(tvOS) || os(visionOS)
import UIKit
typealias AppKitOrUIKitColor = UIColor
#endif

#if os(macOS)
import AppKit
typealias AppKitOrUIKitColor = NSColor
#endif

final class ColorCache: @unchecked Sendable {
    static let shared = ColorCache()
    static let maxEntries = 256

    private let lock = NSLock()
    private var cache: [String: Color] = [:]

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return cache.count
    }

    func color(forKey key: String) -> Color? {
        lock.lock()
        defer { lock.unlock() }
        return cache[key]
    }

    func setColor(_ color: Color, forKey key: String) {
        lock.lock()
        defer { lock.unlock() }
        if cache.count >= Self.maxEntries, cache[key] == nil {
            cache.removeAll(keepingCapacity: true)
        }
        cache[key] = color
    }

    func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        cache.removeAll()
    }
}

extension Color: RawRepresentable {
    public init?(rawValue: String) {
        if let cachedColor = ColorCache.shared.color(forKey: rawValue) {
            self = cachedColor
            return
        }
        
        guard let data = Data(base64Encoded: rawValue) else {
            self = .black
            return
        }
        
        do {
            guard let color = try NSKeyedUnarchiver.unarchivedObject(ofClass: AppKitOrUIKitColor.self, from: data) else {
                self = .black
                return
            }
            let swiftUIColor = Color(color)
            ColorCache.shared.setColor(swiftUIColor, forKey: rawValue)
            self = swiftUIColor
        } catch {
            self = .black
        }
    }

    public var rawValue: String {
        do {
            let data = try NSKeyedArchiver.archivedData(withRootObject: AppKitOrUIKitColor(self), requiringSecureCoding: false) as Data
            return data.base64EncodedString()
            
        } catch {
            return ""
        }
    }
}
