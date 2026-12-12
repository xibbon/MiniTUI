import Foundation

// Canonically equivalent strings can have different bytes on the terminal.
func terminalTextEquals(_ left: String, _ right: String) -> Bool {
    let leftBytes = left.utf8
    let rightBytes = right.utf8
    let equal = leftBytes.withContiguousStorageIfAvailable { left in
        rightBytes.withContiguousStorageIfAvailable { right in
            guard left.count == right.count else { return false }
            guard let leftStart = left.baseAddress, let rightStart = right.baseAddress else { return left.isEmpty }
            return leftStart == rightStart || memcmp(leftStart, rightStart, left.count) == 0
        }
    }
    return (equal ?? nil) ?? leftBytes.elementsEqual(rightBytes)
}

extension String {
    func index(at offset: Int) -> Index {
        let clamped = max(0, min(offset, count))
        return index(startIndex, offsetBy: clamped)
    }

    func character(at offset: Int) -> Character? {
        guard offset >= 0 && offset < count else { return nil }
        return self[index(at: offset)]
    }

    func substring(from start: Int, length: Int) -> String {
        guard length > 0 else { return "" }
        let startIndex = index(at: start)
        let endIndex = index(startIndex, offsetBy: max(0, min(length, count - start)))
        return String(self[startIndex..<endIndex])
    }

    func prefixCharacters(_ count: Int) -> String {
        guard count > 0 else { return "" }
        let endIndex = index(at: count)
        return String(self[startIndex..<endIndex])
    }

    func suffixCharacters(_ count: Int) -> String {
        guard count > 0 else { return "" }
        let startIndex = index(endIndex, offsetBy: -max(0, min(count, self.count)))
        return String(self[startIndex..<endIndex])
    }
}
