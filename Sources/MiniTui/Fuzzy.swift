import Foundation

/// Result of a fuzzy match operation.
public struct FuzzyMatch: Sendable, Equatable {
    public let matches: Bool
    public let score: Double

    public init(matches: Bool, score: Double) {
        self.matches = matches
        self.score = score
    }
}

/// Return whether all characters in the query appear in order (case-insensitive).
/// Lower score means a better match.
public func fuzzyMatch(_ query: String, _ text: String) -> FuzzyMatch {
    // The upstream matcher uses locale-independent case conversion and UTF-16 offsets.
    let rootLocale = Locale(identifier: "")
    let queryLower = query.lowercased(with: rootLocale)
    let textUnits = Array(text.lowercased(with: rootLocale).utf16)

    let primary = matchFuzzyQuery(Array(queryLower.utf16), textUnits)
    if primary.matches { return primary }

    let swapped: String
    if let match = queryLower.wholeMatch(of: /([a-z]+)([0-9]+)/) {
        swapped = String(match.2) + match.1
    } else if let match = queryLower.wholeMatch(of: /([0-9]+)([a-z]+)/) {
        swapped = String(match.2) + match.1
    } else {
        return primary
    }
    let fallback = matchFuzzyQuery(Array(swapped.utf16), textUnits)
    return fallback.matches ? FuzzyMatch(matches: true, score: fallback.score + 5) : primary
}

// ECMAScript whitespace includes the byte order mark and excludes NEXT LINE.
private func isFuzzyWhitespace(_ scalar: Unicode.Scalar) -> Bool {
    scalar == "\u{FEFF}" || (scalar != "\u{0085}" && scalar.properties.isWhitespace)
}

private func isFuzzyBoundary(_ unit: UInt16) -> Bool {
    guard let scalar = Unicode.Scalar(unit) else { return false }
    return isFuzzyWhitespace(scalar) || "-_./:".unicodeScalars.contains(scalar)
}

private func matchFuzzyQuery(_ queryUnits: [UInt16], _ textUnits: [UInt16]) -> FuzzyMatch {
    if queryUnits.isEmpty {
        return FuzzyMatch(matches: true, score: 0)
    }

    if queryUnits.count > textUnits.count {
        return FuzzyMatch(matches: false, score: 0)
    }

    var queryIndex = 0
    var positions: [Int] = []

    for i in textUnits.indices {
        if queryIndex >= queryUnits.count {
            break
        }
        if textUnits[i] != queryUnits[queryIndex] {
            continue
        }

        positions.append(i)
        queryIndex += 1
    }

    if queryIndex < queryUnits.count {
        return FuzzyMatch(matches: false, score: 0)
    }

    func scorePositions(_ positions: some Sequence<Int>) -> Double {
        var score = 0.0
        var last = -1
        var consecutive = 0
        for i in positions {
            if last == i - 1 {
                consecutive += 1
                score -= Double(consecutive * 5)
            } else {
                consecutive = 0
                if last >= 0 { score += Double(i - last - 1) * 2 }
            }
            if i == 0 || isFuzzyBoundary(textUnits[i - 1]) {
                score -= 10
            }
            score += Double(i) * 0.1
            last = i
        }
        return score
    }
    var score = scorePositions(positions)
    for start in 0...(textUnits.count - queryUnits.count) where textUnits[start] == queryUnits[0] {
        let range = start..<(start + queryUnits.count)
        if textUnits[range].elementsEqual(queryUnits) {
            score = min(score, scorePositions(range))
        }
    }
    if queryUnits == textUnits { score -= 100 }
    return FuzzyMatch(matches: true, score: score)
}

/// Filter and sort items by fuzzy match quality (best matches first).
/// All tokens must match. Whitespace and slashes separate tokens.
public func fuzzyFilter<T>(_ items: [T], query: String, getText: (T) -> String) -> [T] {
    fuzzyFilter(items, query: query, getText: getText, getPenalty: nil)
}

/// Add the penalty once for each item that matches all tokens. Lower scores come first.
/// Items with equal scores keep their input order. A query with no tokens returns all items.
public func fuzzyFilter<T>(
    _ items: [T],
    query: String,
    getText: (T) -> String,
    getPenalty: ((T) -> Double)?
) -> [T] {
    let tokens = query.unicodeScalars.split { $0 == "/" || isFuzzyWhitespace($0) }.map(String.init)
    if tokens.isEmpty {
        return items
    }

    var results: [(item: T, score: Double)] = []
    results.reserveCapacity(items.count)

    for item in items {
        let text = getText(item)
        var totalScore = 0.0
        var allMatch = true

        for token in tokens {
            let match = fuzzyMatch(token, text)
            if match.matches {
                totalScore += match.score
            } else {
                allMatch = false
                break
            }
        }

        if allMatch {
            totalScore += getPenalty?(item) ?? 0
            results.append((item: item, score: totalScore))
        }
    }

    results.sort { $0.score < $1.score }
    return results.map { $0.item }
}
