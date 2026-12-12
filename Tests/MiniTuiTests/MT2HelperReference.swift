import Foundation
import Testing
@testable import MiniTui

/// Truncate text to a visible width, preserving ANSI codes and adding an ellipsis.
/// Optionally pad the result with spaces to reach exactly maxWidth.
private func referenceTruncateToWidth(_ text: String, maxWidth: Int, ellipsis: String = "...", pad: Bool = false) -> String {
    if maxWidth <= 0 {
        return ""
    }

    if text.isEmpty {
        return pad ? String(repeating: " ", count: maxWidth) : ""
    }

    let ellipsisWidth = visibleWidth(ellipsis)
    if ellipsisWidth >= maxWidth {
        let textWidth = visibleWidth(text)
        if textWidth <= maxWidth {
            return pad ? text + String(repeating: " ", count: maxWidth - textWidth) : text
        }

        let clippedEllipsis = referenceTruncateFragmentToWidth(ellipsis, maxWidth: maxWidth)
        if clippedEllipsis.width == 0 {
            return pad ? String(repeating: " ", count: maxWidth) : ""
        }
        return referenceFinalizeTruncatedResult(prefix: "", prefixWidth: 0, ellipsis: clippedEllipsis.text, ellipsisWidth: clippedEllipsis.width, maxWidth: maxWidth, pad: pad)
    }

    if isPrintableAscii(text) {
        if text.count <= maxWidth {
            return pad ? text + String(repeating: " ", count: maxWidth - text.count) : text
        }
        let targetWidth = maxWidth - ellipsisWidth
        return referenceFinalizeTruncatedResult(
            prefix: text.prefixCharacters(targetWidth),
            prefixWidth: targetWidth,
            ellipsis: ellipsis,
            ellipsisWidth: ellipsisWidth,
            maxWidth: maxWidth,
            pad: pad
        )
    }

    let targetWidth = maxWidth - ellipsisWidth
    var result = ""
    var pendingAnsi = ""
    var visibleSoFar = 0
    var keptWidth = 0
    var keepContiguousPrefix = true
    var overflowed = false
    var index = 0
    let length = text.count
    let hasAnsi = text.contains("\u{001B}")
    let hasTabs = text.contains("\t")

    if !hasAnsi && !hasTabs {
        for character in text {
            let width = graphemeWidth(character)
            if keepContiguousPrefix, keptWidth + width <= targetWidth {
                result.append(character)
                keptWidth += width
            } else {
                keepContiguousPrefix = false
            }
            visibleSoFar += width
            if visibleSoFar > maxWidth {
                overflowed = true
                break
            }
            index += 1
        }
    } else {
        while index < length {
            if let ansiResult = extractAnsiCode(text, at: index) {
                pendingAnsi += ansiResult.code
                index += ansiResult.length
                continue
            }

            let character = text[text.index(at: index)]
            let width = character == "\t" ? 3 : graphemeWidth(character)

            if keepContiguousPrefix, keptWidth + width <= targetWidth {
                if !pendingAnsi.isEmpty {
                    result += pendingAnsi
                    pendingAnsi = ""
                }
                result.append(character)
                keptWidth += width
            } else {
                keepContiguousPrefix = false
                pendingAnsi = ""
            }

            visibleSoFar += width
            if visibleSoFar > maxWidth {
                overflowed = true
                break
            }
            index += 1
        }
    }

    if !overflowed, index >= length {
        return pad ? text + String(repeating: " ", count: max(0, maxWidth - visibleSoFar)) : text
    }

    return referenceFinalizeTruncatedResult(
        prefix: result,
        prefixWidth: keptWidth,
        ellipsis: ellipsis,
        ellipsisWidth: ellipsisWidth,
        maxWidth: maxWidth,
        pad: pad
    )
}

private func isPrintableAscii(_ text: String) -> Bool {
    for scalar in text.unicodeScalars {
        if scalar.value < 0x20 || scalar.value > 0x7E {
            return false
        }
    }
    return true
}

private func referenceTruncateFragmentToWidth(_ text: String, maxWidth: Int) -> (text: String, width: Int) {
    if maxWidth <= 0 || text.isEmpty {
        return ("", 0)
    }

    if isPrintableAscii(text) {
        let clipped = text.prefixCharacters(maxWidth)
        return (clipped, clipped.count)
    }

    var result = ""
    var width = 0
    var pendingAnsi = ""
    var index = 0
    let length = text.count

    while index < length {
        if let ansiResult = extractAnsiCode(text, at: index) {
            pendingAnsi += ansiResult.code
            index += ansiResult.length
            continue
        }

        let character = text[text.index(at: index)]
        let characterWidth = character == "\t" ? 3 : graphemeWidth(character)
        if width + characterWidth > maxWidth {
            break
        }
        if !pendingAnsi.isEmpty {
            result += pendingAnsi
            pendingAnsi = ""
        }
        result.append(character)
        width += characterWidth
        index += 1
    }

    return (result, width)
}

private func referenceFinalizeTruncatedResult(prefix: String, prefixWidth: Int, ellipsis: String, ellipsisWidth: Int, maxWidth: Int, pad: Bool) -> String {
    let reset = "\u{001B}[0m"
    let hyperlinkClose = referenceGetActiveOsc8Close(prefix)
    let visibleWidth = prefixWidth + ellipsisWidth
    let result: String
    if ellipsis.isEmpty {
        result = prefix + hyperlinkClose + reset
    } else {
        result = prefix + hyperlinkClose + reset + ellipsis + reset
    }

    if pad {
        return result + String(repeating: " ", count: max(0, maxWidth - visibleWidth))
    }
    return result
}

private enum ReferenceOsc8Terminator {
    case bell
    case stringTerminator
}

private func referenceGetActiveOsc8Close(_ prefix: String) -> String {
    guard prefix.contains("\u{001B}]8;") else { return "" }

    var activeTerminator: ReferenceOsc8Terminator?
    var index = 0
    while index < prefix.count {
        guard let ansi = extractAnsiCode(prefix, at: index) else {
            index += 1
            continue
        }

        if ansi.code.hasPrefix("\u{001B}]8;") {
            let terminatorLength = ansi.code.hasSuffix("\u{0007}") ? 1 : 2
            let bodyLength = ansi.code.count - 4 - terminatorLength
            let body = ansi.code.substring(from: 4, length: max(0, bodyLength))
            if let separator = body.firstIndex(of: ";") {
                let url = body[body.index(after: separator)...]
                activeTerminator = url.isEmpty ? nil : (terminatorLength == 1 ? .bell : .stringTerminator)
            }
        }
        index += ansi.length
    }

    switch activeTerminator {
    case .bell: return osc8HyperlinkCloseBell
    case .stringTerminator: return osc8HyperlinkCloseStringTerminator
    default: return ""
    }
}

/// Return the terminal-cell range occupied by the grapheme at a visible column.
private func referenceGetGraphemeCellRange(line: String, column: Int) -> GraphemeCellRange? {
    guard column >= 0 else { return nil }

    var currentColumn = 0
    var index = 0
    while index < line.count {
        if let ansi = extractAnsiCode(line, at: index) {
            index += ansi.length
            continue
        }

        var textEnd = index
        while textEnd < line.count, extractAnsiCode(line, at: textEnd) == nil {
            textEnd += 1
        }

        let text = line.substring(from: index, length: textEnd - index)
        if text.utf8.allSatisfy({ (0x20...0x7E).contains($0) }) {
            let count = text.utf8.count
            if column >= currentColumn && column < currentColumn + count {
                return GraphemeCellRange(start: column, end: column + 1)
            }
            currentColumn += count
            index = textEnd
            continue
        }
        if text.unicodeScalars.allSatisfy({ isStandaloneSliceScalar($0.value) }) {
            for scalar in text.unicodeScalars {
                let width = visibleWidth(String(scalar))
                if width > 0, column >= currentColumn, column < currentColumn + width {
                    return GraphemeCellRange(start: currentColumn, end: currentColumn + width)
                }
                currentColumn += width
            }
            index = textEnd
            continue
        }
        for character in text {
            let width = graphemeWidth(character)
            if width > 0, column >= currentColumn, column < currentColumn + width {
                return GraphemeCellRange(start: currentColumn, end: currentColumn + width)
            }
            currentColumn += width
        }
        index = textEnd
    }
    return nil
}

/// Extract "before" and "after" segments from a line in a single pass.
@MainActor
private func referenceExtractSegments(
    _ line: String,
    beforeEnd: Int,
    afterStart: Int,
    afterLen: Int,
    strictAfter: Bool = false
) -> (before: String, beforeWidth: Int, after: String, afterWidth: Int) {
    var before = ""
    var beforeWidth = 0
    var after = ""
    var afterWidth = 0
    var currentCol = 0
    var i = 0
    var pendingAnsiBefore = ""
    var afterStarted = false
    let afterEnd = afterStart + afterLen
    let lineLength = line.count

    let pooledStyleTracker = AnsiCodeTracker()
    pooledStyleTracker.clear()

    while i < lineLength {
        if let ansi = extractAnsiCode(line, at: i) {
            pooledStyleTracker.process(ansi.code)
            if currentCol < beforeEnd {
                pendingAnsiBefore += ansi.code
            } else if currentCol >= afterStart && currentCol < afterEnd
                && (afterStarted || ansi.code.hasPrefix("\u{1b}_")) {
                // Keep APC markers at the start of the retained suffix.
                after += ansi.code
            }
            i += ansi.length
            continue
        }

        var textEnd = i
        while textEnd < lineLength && extractAnsiCode(line, at: textEnd) == nil {
            textEnd += 1
        }

        let textPortion = line.substring(from: i, length: textEnd - i)
        for grapheme in textPortion {
            let w = visibleWidth(String(grapheme))

            if currentCol < beforeEnd {
                if !pendingAnsiBefore.isEmpty {
                    before += pendingAnsiBefore
                    pendingAnsiBefore = ""
                }
                before.append(grapheme)
                beforeWidth += w
            } else if currentCol >= afterStart && currentCol < afterEnd {
                let fits = !strictAfter || currentCol + w <= afterEnd
                if fits {
                    if !afterStarted {
                        after += pooledStyleTracker.getActiveCodes()
                        afterStarted = true
                    }
                    after.append(grapheme)
                    afterWidth += w
                }
            }

            currentCol += w
            let done = afterLen <= 0 ? currentCol >= beforeEnd : currentCol >= afterEnd
            if done { break }
        }

        i = textEnd
        let done = afterLen <= 0 ? currentCol >= beforeEnd : currentCol >= afterEnd
        if done { break }
    }

    return (before, beforeWidth, after, afterWidth)
}

@MainActor
@Test("MT2 render helper differential")
func mt2RenderHelperDifferential() {
    let samples = [
        "plain text with spaces", "\u{001B}[31mstyled text\u{001B}[0m",
        "\u{001B}]8;;https://example.test\u{001B}\\link text\u{001B}]8;;\u{001B}\\",
        "界中e\u{301}🧑🏽‍💻🇨🇦\tend", String(repeating: "y", count: 400),
        "\u{200B}zero width", "\u{001B}[4munderlined\u{001B}[24m"
    ]
    var differences = 0
    for sample in samples {
        for width in [1, 2, 10, 80, 240] {
            let oldTruncate = referenceTruncateToWidth(sample, maxWidth: width)
            let newTruncate = truncateToWidth(sample, maxWidth: width)
            if oldTruncate != newTruncate { differences += 1 }
            for column in [0, 1, 2, 10, 80] {
                if referenceGetGraphemeCellRange(line: sample, column: column)
                    != getGraphemeCellRange(line: sample, column: column) { differences += 1 }
            }
            let old = referenceExtractSegments(sample, beforeEnd: width, afterStart: width + 2, afterLen: 10)
            let new = extractSegments(sample, beforeEnd: width, afterStart: width + 2, afterLen: 10)
            if old.before != new.before || old.beforeWidth != new.beforeWidth
                || old.after != new.after || old.afterWidth != new.afterWidth { differences += 1 }
        }
    }
    print("MT2 render helper differential: \(samples.count * 5 * 7) comparisons; \(differences) differences")
    #expect(differences == 0)
}

@Test("standalone text clusters match the previous output and widths")
func standaloneClusterOutputParity() async {
    // The tag's eligible code points with the exclusions split out.
    let ranges: [ClosedRange<UInt32>] = [
        0x20...0x7E, 0xA0...0xAC, 0xAE...0x2FF,
        0x370...0x482, 0x48A...0x52F,
        0x2010...0x2027, 0x202F...0x205F, 0x2070...0x20CF, 0x2100...0x2BFF,
        0x3040...0x3096, 0x30A0...0x30FF, 0x4E00...0x9FFF, 0xFF01...0xFF60
    ]
    let contexts = [
        ("", ""), ("\u{0301}", ""), ("", "\u{0301}"),
        ("\u{200D}", ""), ("", "\u{200D}"),
        ("\u{FE0F}", ""), ("", "\u{FE0F}"),
        ("\u{1B}[31m", "\u{1B}[39m"), ("\t", "\t")
    ]
    for range in ranges {
        for value in range {
            let scalar = String(Unicode.Scalar(value)!)
            let samples = contexts.map { prefix, suffix in
                let text = prefix + scalar + suffix
                return (text: text + "abcde", limit: visibleWidth(text) + 1)
            }
            for (sample, limit) in samples {
                let wrap = wrapTextWithAnsi(sample, width: 2)
                let expectedWrap = referenceWrapTextWithAnsi(sample, width: 2)
                let truncation = truncateToWidth(sample, maxWidth: limit, ellipsis: "")
                let expectedTruncation = referenceTruncateToWidth(sample, maxWidth: limit, ellipsis: "")
                guard wrap.count == expectedWrap.count,
                      zip(wrap, expectedWrap).allSatisfy({ $0.utf8.elementsEqual($1.utf8) }),
                      truncation.utf8.elementsEqual(expectedTruncation.utf8) else {
                    Issue.record("Wrap or truncation differs at U+\(String(value, radix: 16)) in \(String(reflecting: sample))")
                    return
                }
            }
            // Only the overlay API needs the main actor. Check one scalar per visit.
            let overlayMismatch: String? = await MainActor.run {
                let lone = extractSegments(scalar, beforeEnd: 3, afterStart: 3, afterLen: 0)
                if !lone.before.utf8.elementsEqual(scalar.utf8) || lone.beforeWidth != visibleWidth(scalar) {
                    return scalar
                }
                return samples.first { sample, limit in
                    let segments = extractSegments(sample, beforeEnd: limit, afterStart: limit, afterLen: 2, strictAfter: true)
                    let expected = referenceExtractSegments(sample, beforeEnd: limit, afterStart: limit, afterLen: 2, strictAfter: true)
                    return !segments.before.utf8.elementsEqual(expected.before.utf8)
                        || !segments.after.utf8.elementsEqual(expected.after.utf8)
                        || segments.beforeWidth != expected.beforeWidth || segments.afterWidth != expected.afterWidth
                }?.text
            }
            if let overlayMismatch {
                Issue.record("Overlay extraction differs at U+\(String(value, radix: 16)) in \(String(reflecting: overlayMismatch))")
                return
            }
        }
    }
}

private func referenceStripLeadingOSC133Zones(_ line: String) -> String {
    var result = line
    while let ansi = extractAnsiCode(result, at: 0) {
        let bellPrefix = "\u{001B}]133;"
        guard ansi.code.hasPrefix(bellPrefix) else { break }
        let body = ansi.code.dropFirst(bellPrefix.count)
        guard let zone = body.first, zone == "A" || zone == "B" || zone == "C" else { break }
        let suffix = body.dropFirst()
        guard suffix == "\u{0007}" || suffix == "\u{001B}\\" else { break }
        result.removeFirst(ansi.length)
    }
    return result
}

@Test("MT2 OSC 133 prefix differential")
func mt2OSC133Differential() {
    let codes = ["\u{001B}]133;A\u{0007}", "\u{001B}]133;B\u{001B}\\",
                 "\u{001B}]133;C\u{0007}", "\u{001B}]133;D\u{0007}"]
    var differences = 0
    for count in 0..<1000 {
        let prefix = (0..<(count % 15)).map { codes[($0 + count) % codes.count] }.joined()
        let input = prefix + "text界\u{001B}[31m"
        if referenceStripLeadingOSC133Zones(input) != stripLeadingOSC133Zones(input) { differences += 1 }
    }
    print("MT2 OSC 133 differential: 1,000 comparisons; \(differences) differences")
    #expect(differences == 0)
}


private func referenceEncodeKitty(
    base64Data: String,
    columns: Int? = nil,
    rows: Int? = nil,
    imageId: Int? = nil,
    moveCursor: Bool? = nil
) -> String {
    let chunkSize = 4096

    var params = ["a=T", "f=100", "q=2"]
    if moveCursor == false { params.append("C=1") }
    if let columns { params.append("c=\(columns)") }
    if let rows { params.append("r=\(rows)") }
    if let imageId, imageId != 0 { params.append("i=\(imageId)") }

    if base64Data.count <= chunkSize {
        return "\u{001B}_G" + params.joined(separator: ",") + ";" + base64Data + "\u{001B}\\"
    }

    var chunks: [String] = []
    var offset = 0
    var isFirst = true
    let count = base64Data.count

    while offset < count {
        let end = min(offset + chunkSize, count)
        let chunk = base64Data.substring(from: offset, length: end - offset)
        let isLast = end >= count

        if isFirst {
            chunks.append("\u{001B}_G" + params.joined(separator: ",") + ",m=1;" + chunk + "\u{001B}\\")
            isFirst = false
        } else if isLast {
            chunks.append("\u{001B}_Gm=0;" + chunk + "\u{001B}\\")
        } else {
            chunks.append("\u{001B}_Gm=1;" + chunk + "\u{001B}\\")
        }

        offset += chunkSize
    }

    return chunks.joined()
}

@Test("MT2 Kitty chunk differential")
func mt2KittyChunkDifferential() {
    var differences = 0
    for count in [0, 1, 4095, 4096, 4097, 11_000, 44_000, 88_000] {
        let input = String(repeating: "eA+/", count: count / 4) + String(repeating: "A", count: count % 4)
        if referenceEncodeKitty(base64Data: input, columns: 3, rows: 2, imageId: 7, moveCursor: false)
            != encodeKitty(base64Data: input, columns: 3, rows: 2, imageId: 7, moveCursor: false) {
            differences += 1
        }
    }
    print("MT2 Kitty differential: 8 comparisons; \(differences) differences")
    #expect(differences == 0)
}

