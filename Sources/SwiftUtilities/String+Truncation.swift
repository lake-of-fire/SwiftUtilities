import Foundation

public extension String {
    func truncate(_ length: Int, trailing: String? = "…") -> String {
        let maxLength = max(0, length)
        return (self.count > maxLength) ? String(self.prefix(maxLength)) + (trailing ?? "") : self
    }
}
