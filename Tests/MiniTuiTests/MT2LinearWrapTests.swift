import Foundation
import Testing
@testable import MiniTui

private enum ReferenceSegmentType {
    case ansi
    case grapheme
}

/// Wrap text to a target width while preserving ANSI escape sequences.
private func referenceWrapTextWithAnsi(_ text: String, width: Int) -> [String] {
    guard !text.isEmpty else { return [""] }

    let normalizedLineEndings = text
        .replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\r", with: "\n")
    let inputLines = normalizedLineEndings.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    var result: [String] = []
    let tracker = AnsiCodeTracker()

    for inputLine in inputLines {
        let prefix = result.isEmpty ? "" : tracker.getActiveCodes()
        result.append(contentsOf: referenceWrapSingleLine(prefix + inputLine, width: width, tracker: tracker))
        updateTrackerFromText(inputLine, tracker: tracker)
    }

    return result.isEmpty ? [""] : result
}

private func referenceWrapSingleLine(_ line: String, width: Int, tracker: AnsiCodeTracker) -> [String] {
    guard !line.isEmpty else { return [""] }

    if visibleWidth(line) <= width {
        return [line]
    }

    var wrapped: [String] = []
    let tokens = splitIntoTokensWithAnsi(line)
    var currentLine = ""
    var currentVisibleLength = 0

    for token in tokens {
        let tokenVisibleLength = visibleWidth(token)
        let isWhitespace = stripAnsiCodes(token).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        if tokenVisibleLength > width && !isWhitespace {
            if !currentLine.isEmpty {
                currentLine = trimTrailingSpaces(currentLine)
                let lineEndReset = tracker.getLineEndReset()
                if !lineEndReset.isEmpty {
                    currentLine += lineEndReset
                }
                wrapped.append(currentLine)
                currentLine = ""
                currentVisibleLength = 0
            }

            let broken = referenceBreakLongWord(token, width: width, tracker: tracker)
            wrapped.append(contentsOf: broken.dropLast())
            if let last = broken.last {
                currentLine = last
                currentVisibleLength = visibleWidth(currentLine)
            }
            continue
        }

        let totalNeeded = currentVisibleLength + tokenVisibleLength
        if totalNeeded > width && currentVisibleLength > 0 {
            var lineToWrap = trimTrailingSpaces(currentLine)
            if isWhitespace {
                lineToWrap += ansiCodes(in: token)
                updateTrackerFromText(token, tracker: tracker)
            }
            let lineEndReset = tracker.getLineEndReset()
            if !lineEndReset.isEmpty {
                lineToWrap += lineEndReset
            }
            wrapped.append(lineToWrap)

            if isWhitespace {
                currentLine = tracker.getActiveCodes()
                currentVisibleLength = 0
                continue
            } else {
                currentLine = tracker.getActiveCodes() + token
                currentVisibleLength = tokenVisibleLength
            }
        } else if isWhitespace && totalNeeded > width && token.contains("\u{001B}") {
            currentLine += ansiCodes(in: token)
        } else {
            currentLine += token
            currentVisibleLength += tokenVisibleLength
        }

        updateTrackerFromText(token, tracker: tracker)
    }

    if !currentLine.isEmpty {
        wrapped.append(currentLine)
    }

    let trimmed = wrapped.map { trimTrailingSpaces($0) }
    return trimmed.isEmpty ? [""] : trimmed
}

private func referenceBreakLongWord(_ word: String, width: Int, tracker: AnsiCodeTracker) -> [String] {
    var lines: [String] = []
    var currentLine = tracker.getActiveCodes()
    var currentWidth = 0

    var segments: [(type: ReferenceSegmentType, value: String)] = []
    var i = 0
    let length = word.count

    while i < length {
        if let ansiResult = extractAnsiCode(word, at: i) {
            segments.append((.ansi, ansiResult.code))
            i += ansiResult.length
            continue
        }

        var end = i
        while end < length {
            if extractAnsiCode(word, at: end) != nil {
                break
            }
            end += 1
        }

        let textPortion = word.substring(from: i, length: end - i)
        for character in textPortion {
            segments.append((.grapheme, String(character)))
        }
        i = end
    }

    for segment in segments {
        switch segment.type {
        case .ansi:
            currentLine += segment.value
            tracker.process(segment.value)
        case .grapheme:
            let grapheme = segment.value
            if grapheme.isEmpty {
                continue
            }
            let graphemeWidth = visibleWidth(grapheme)
            if currentWidth + graphemeWidth > width {
                let lineEndReset = tracker.getLineEndReset()
                if !lineEndReset.isEmpty {
                    currentLine += lineEndReset
                }
                lines.append(currentLine)
                currentLine = tracker.getActiveCodes()
                currentWidth = 0
            }

            currentLine += grapheme
            currentWidth += graphemeWidth
        }
    }

    if !currentLine.isEmpty {
        lines.append(currentLine)
    }

    return lines.isEmpty ? [""] : lines
}

@Test("MT2 seeded differential wrap corpus")
func mt2DifferentialWrapCorpus() {
    let atoms = ["a", "y", " ", "\t", "\n", "界", "中", "🧑🏽‍💻", "🇨🇦", "e\u{301}",
                 "\u{200B}", "\u{001B}[", "\u{001B}]8;;", "\u{001B}[31mX\u{001B}[0m",
                 "\u{001B}]8;;https://example.test/x\u{001B}\\link\u{001B}]8;;\u{001B}\\"]
    let widths = [1, 2, 10, 80, 240]
    var seed: UInt64 = 0x4D5432
    func next() -> UInt64 {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return seed
    }
    var differences = 0
    var firstDifference = ""
    for sample in 0..<20_000 {
        var input = ""
        if sample.isMultiple(of: 997) {
            input = "\u{001B}[31m" + String(repeating: "y", count: 300)
                + "\u{001B}]8;;https://example.test/long\u{0007}"
                + String(repeating: "界", count: 20) + "\u{001B}[0m"
        } else {
            let count = 1 + Int(next() % 22)
            for _ in 0..<count {
                input += atoms[Int(next() % UInt64(atoms.count))]
            }
        }
        for width in widths {
            let old = wrapTextWithAnsiUsingBreak(input, width: width, breakWord: referenceBreakLongWord)
            let new = wrapTextWithAnsi(input, width: width)
            if old != new {
                differences += 1
                if firstDifference.isEmpty { firstDifference = "sample \(sample), width \(width), input \(input.debugDescription), old \(old.debugDescription), new \(new.debugDescription)" }
            }
        }
    }
    print("MT2 differential: 20,000 strings × 5 widths = 100,000 comparisons; \(differences) differences")
    #expect(differences == 0, "\(firstDifference)")
}

@Test("MT2 long-word scan grows linearly")
func mt2LinearWorkAndTimes() {
    func word(_ count: Int) -> String {
        var result = ""
        for _ in 0..<(count / 1000) {
            result += String(repeating: "y", count: 1000) + "\u{001B}[31m"
        }
        result += String(repeating: "y", count: count % 1000)
        return result
    }
    let small = longWordWrapScanCount(word(44_000), width: 240)
    let large = longWordWrapScanCount(word(88_000), width: 240)
    let ratio = Double(large) / Double(small)
    print("MT2 scan work: 44k = \(small), 88k = \(large), ratio = \(ratio)")
    #expect(ratio < 2.5)
    let malformed44 = String(repeating: String(repeating: "y", count: 1000) + "\u{001B}[", count: 44)
    let malformed88 = String(repeating: String(repeating: "y", count: 1000) + "\u{001B}[", count: 88)
    let malformedSmall = longWordWrapScanCount(malformed44, width: 240)
    let malformedLarge = longWordWrapScanCount(malformed88, width: 240)
    let malformedRatio = Double(malformedLarge) / Double(malformedSmall)
    print("MT2 malformed scan work: 44k = \(malformedSmall), 88k = \(malformedLarge), ratio = \(malformedRatio)")
    #expect(malformedRatio < 2.5)

    for count in [11_000, 22_000, 44_000, 88_000] {
        let input = word(count)
        let start = Date().timeIntervalSinceReferenceDate
        _ = wrapTextWithAnsi(input, width: 240)
        let elapsed = Date().timeIntervalSinceReferenceDate - start
        print("MT2 wrap time: \(count) characters = \(String(format: "%.4f", elapsed)) s")
    }
}

