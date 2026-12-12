import Foundation

/// Replace each run of C0, DEL, or C1 control characters with one space.
public func replaceControlCharacters(_ text: String) -> String {
    var result = String.UnicodeScalarView()
    var inControls = false
    for scalar in text.unicodeScalars {
        let control = scalar.value <= 0x1f || (0x7f...0x9f).contains(scalar.value)
        if control {
            if !inControls { result.append(" ") }
        } else {
            result.append(scalar)
        }
        inControls = control
    }
    return String(result)
}
#if canImport(os)
import os
#else
import Synchronization
#endif

private let ansiEscape = "\u{001B}"

/// A failed search proves that later escapes of the same kind cannot close.
struct AnsiScanState {
    var csiExhausted = false
    var stringExhausted = false
    var visited = 0
}

func ansiCodeRange(
    in text: String, at start: String.Index, scanState: inout AnsiScanState
) -> Range<String.Index>? {
    scanState.visited += 1
    guard start < text.endIndex, text[start] == "\u{001B}" else { return nil }
    let second = text.index(after: start)
    guard second < text.endIndex else { return nil }
    let introducer = text[second]
    if introducer == "[", scanState.csiExhausted { return nil }
    if introducer == "]" || introducer == "_" {
        if scanState.stringExhausted { return nil }
    }
    let range = ansiCodeRange(in: text, at: start)
    if let range {
        scanState.visited += text.distance(from: start, to: range.upperBound)
    } else if introducer == "[" || introducer == "]" || introducer == "_" {
        scanState.visited += text.distance(from: start, to: text.endIndex)
    }
    if range == nil {
        if introducer == "[" { scanState.csiExhausted = true }
        if introducer == "]" || introducer == "_" { scanState.stringExhausted = true }
    }
    return range
}

private let visibleWidthCache = VisibleWidthCache(maxSize: 512)

/// Expand visible tabs to 3 spaces (the fixed width used by layout) so terminal tab stops
/// cannot wrap a logical line. Tabs inside ANSI escape sequences are left untouched.
public func normalizeTerminalOutput(_ str: String) -> String {
    guard str.contains("\t") else { return str }

    var result = ""
    var index = str.startIndex
    var scanState = AnsiScanState()
    while index < str.endIndex {
        if let range = ansiCodeRange(in: str, at: index, scanState: &scanState) {
            result += str[range]
            index = range.upperBound
            continue
        }

        let character = str[index]
        result += character == "\t" ? "   " : String(character)
        index = str.index(after: index)
    }
    return result
}

private struct VisibleWidthCacheState: Sendable {
    var values: [String: Int] = [:]
    var order: [String] = []
}

private final class VisibleWidthCache: Sendable {
    #if canImport(os)
    private let storage = OSAllocatedUnfairLock(initialState: VisibleWidthCacheState())
    #else
    private let storage = Mutex(VisibleWidthCacheState())
    #endif
    private let maxSize: Int

    init(maxSize: Int) {
        self.maxSize = maxSize
    }

    func get(_ key: String) -> Int? {
        storage.withLock { $0.values[key] }
    }

    func set(_ key: String, value: Int) {
        storage.withLock { state in
            if state.values[key] != nil {
                state.values[key] = value
                return
            }
            state.values[key] = value
            state.order.append(key)
            if state.order.count > maxSize, let oldest = state.order.first {
                state.order.removeFirst()
                state.values.removeValue(forKey: oldest)
            }
        }
    }
}

/// Return the display width of a string, ignoring ANSI escape codes.
public func visibleWidth(_ str: String) -> Int {
    guard !str.isEmpty else { return 0 }

    // Styled ASCII and framed lines avoid a copy, cache lookup, and width classification.
    var simpleWidth = 0
    var index = str.startIndex
    var scanState = AnsiScanState()
    var isSimple = true
    while index < str.endIndex {
        let character = str[index]
        if character == "\u{001B}", let range = ansiCodeRange(in: str, at: index, scanState: &scanState) {
            index = range.upperBound
            continue
        }
        if character == "\t" {
            simpleWidth += 3
        } else if let scalar = character.unicodeScalars.first,
                  character.unicodeScalars.count == 1,
                  (0x20...0x7E).contains(scalar.value) || (0x2500...0x259F).contains(scalar.value) {
            simpleWidth += 1
        } else {
            isSimple = false
            break
        }
        index = str.index(after: index)
    }
    if isSimple { return simpleWidth }

    if let cached = visibleWidthCache.get(str) {
        return cached
    }

    let width = generalVisibleWidth(str)
    visibleWidthCache.set(str, value: width)
    return width
}

/// Measure the normalized text with the general Unicode width rules.
func generalVisibleWidth(_ str: String) -> Int {
    var clean = str.replacingOccurrences(of: "\t", with: "   ")
    if clean.contains(ansiEscape) {
        clean = stripAnsiCodes(clean)
    }

    var width = 0
    for character in clean {
        width += graphemeWidth(character)
    }

    return width
}

func stripAnsiCodes(_ text: String) -> String {
    stripTerminalSequences(text)
}

/// Remove CSI, OSC, and APC control sequences while preserving visible text.
public func stripTerminalSequences(_ str: String) -> String {
    guard str.contains(ansiEscape) else { return str }

    var result = ""
    var index = str.startIndex
    var scanState = AnsiScanState()
    while index < str.endIndex {
        if let range = ansiCodeRange(in: str, at: index, scanState: &scanState) {
            index = range.upperBound
            continue
        }
        result.append(str[index])
        index = str.index(after: index)
    }
    return result
}

func graphemeWidth(_ grapheme: Character) -> Int {
    let scalars = Array(grapheme.unicodeScalars)

    if grapheme == "\t" {
        return 3
    }

    if scalars.allSatisfy(isTerminalSpacingMark) {
        return scalars.count
    }

    if scalars.allSatisfy({ isZeroWidthScalar($0) }) {
        return 0
    }

    if isEmoji(grapheme) {
        return 2
    }

    guard let baseIndex = scalars.firstIndex(where: { !isZeroWidthScalar($0) }) else {
        return 0
    }

    let baseScalars = Array(scalars[baseIndex...])
    let baseScalar = baseScalars[0]
    if isRegionalIndicator(baseScalar) {
        return 2
    }

    var width = eastAsianWidth(baseScalar)
    var followsMark = false

    for scalar in baseScalars.dropFirst() {
        if isTerminalSpacingMark(scalar) {
            width += 1
            followsMark = false
        } else if isMark(scalar) {
            followsMark = true
        } else if !isNonPrintingScalar(scalar) {
            if followsMark || (0xFF00...0xFFEF).contains(scalar.value) {
                width += eastAsianWidth(scalar)
            } else if scalar.value == 0x0E33 || scalar.value == 0x0EB3 {
                width += 1
            }
            followsMark = false
        }
    }

    return width
}

private func standaloneCharacterWidth(_ character: Character) -> Int? {
    // Swift finds the cluster boundary first. A mark or joiner in the cluster
    // keeps the full Unicode width calculation even when its base is standalone.
    var scalars = character.unicodeScalars.makeIterator()
    guard let scalar = scalars.next(), scalars.next() == nil else { return nil }
    let value = scalar.value
    if (0x20...0x7E).contains(value) { return 1 }
    if (0x0370...0x052F).contains(value) {
        return (0x0483...0x0489).contains(value) ? nil : 1
    }
    guard isStandaloneSliceScalar(value) else { return nil }
    if isTerminalSpacingMark(scalar) { return 1 }
    if isNonPrintingScalar(scalar) { return 0 }
    return scalar.properties.isEmojiPresentation ? 2 : eastAsianWidth(scalar)
}

private func isZeroWidthScalar(_ scalar: Unicode.Scalar) -> Bool {
    isNonPrintingScalar(scalar)
}

private func isNonPrintingScalar(_ scalar: Unicode.Scalar) -> Bool {
    if scalar.properties.isDefaultIgnorableCodePoint { return true }

    switch scalar.properties.generalCategory {
    case .nonspacingMark, .spacingMark, .enclosingMark, .format, .control, .surrogate:
        return true
    default:
        return false
    }
}

private func isMark(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.properties.generalCategory {
    case .nonspacingMark, .spacingMark, .enclosingMark:
        return true
    default:
        return false
    }
}

private func isTerminalSpacingMark(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x1734, 0x302E, 0x302F:
        return false
    case 0x065F, 0x0F7F, 0x102B, 0x102C, 0x1031, 0x1033...0x1035, 0x1038, 0x103A...0x103E:
        return true
    default:
        return scalar.properties.generalCategory == .spacingMark
    }
}

private func isRegionalIndicator(_ scalar: Unicode.Scalar) -> Bool {
    return scalar.value >= 0x1F1E6 && scalar.value <= 0x1F1FF
}

private func isEmoji(_ grapheme: Character) -> Bool {
    let scalars = Array(grapheme.unicodeScalars)

    // Regional indicator pairs (flag emoji like 🇺🇸) are always width 2.
    if scalars.count == 2 && isRegionalIndicator(scalars[0]) && isRegionalIndicator(scalars[1]) {
        return true
    }
    // A lone regional indicator is treated as width 2 for consistency.
    if scalars.count == 1 && isRegionalIndicator(scalars[0]) {
        return true
    }

    if scalars.contains(where: { $0.value == 0xFE0F }) {
        return scalars.contains(where: { $0.properties.isEmoji })
    }

    return scalars.first(where: { !$0.properties.isDefaultIgnorableCodePoint })?.properties.isEmojiPresentation == true
}

private func eastAsianWidth(_ scalar: Unicode.Scalar) -> Int {
    return isWideScalar(scalar.value) ? 2 : 1
}

private func isWideScalar(_ value: UInt32) -> Bool {
    switch value {
    case 0x1100...0x115F,
         0x2329, 0x232A,
         0x2E80...0xA4CF,
         0xAC00...0xD7A3,
         0xF900...0xFAFF,
         0xFE10...0xFE19,
         0xFE30...0xFE6F,
         0xFF00...0xFF60,
         0xFFE0...0xFFE6:
        return true
    default:
        return false
    }
}

/// Wrap text to a target width while preserving ANSI escape sequences.
public func wrapTextWithAnsi(_ text: String, width: Int) -> [String] {
    wrapTextWithAnsiUsingBreak(text, width: width) { word, width, tracker in
        var scanCount = 0
        return breakLongWord(word, width: width, tracker: tracker, scanCount: &scanCount)
    }
}

func wrapTextWithAnsiUsingBreak(
    _ text: String, width: Int,
    breakWord: (String, Int, AnsiCodeTracker) -> [String]
) -> [String] {
    guard !text.isEmpty else { return [""] }

    let normalizedLineEndings = text
        .replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\r", with: "\n")
    let inputLines = normalizedLineEndings.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    var result: [String] = []
    let tracker = AnsiCodeTracker()

    for inputLine in inputLines {
        let prefix = result.isEmpty ? "" : tracker.getActiveCodes()
        result.append(contentsOf: wrapSingleLine(prefix + inputLine, width: width, tracker: tracker, breakWord: breakWord))
        updateTrackerFromText(inputLine, tracker: tracker)
    }

    return result.isEmpty ? [""] : result
}

private func wrapSingleLine(
    _ line: String, width: Int, tracker: AnsiCodeTracker,
    breakWord: (String, Int, AnsiCodeTracker) -> [String]
) -> [String] {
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

            let broken = breakWord(token, width, tracker)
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

func ansiCodes(in text: String) -> String {
    var result = ""
    var index = text.startIndex
    var scanState = AnsiScanState()
    while index < text.endIndex {
        if let range = ansiCodeRange(in: text, at: index, scanState: &scanState) {
            result += text[range]
            index = range.upperBound
        } else {
            index = text.index(after: index)
        }
    }
    return result
}

/// Return true when a character is whitespace or a newline.
public func isWhitespaceChar(_ char: Character) -> Bool {
    return char.unicodeScalars.allSatisfy { CharacterSet.whitespacesAndNewlines.contains($0) }
}

/// A completion token ends at whitespace or CJK punctuation. CJK letters stay in the token.
func isAutocompleteSeparator(_ char: Character) -> Bool {
    if isWhitespaceChar(char) { return true }
    return isCJKPunctuation(char)
}

/// Match the CJK script families used to refresh symbol completion as users type.
func isCJKCharacter(_ char: Character) -> Bool {
    char.unicodeScalars.contains { scalar in
        let value = scalar.value
        return value == 0x3005
            || (0x3400...0x9FFF).contains(value)
            || (0x20000...0x323AF).contains(value)
            || (0x3040...0x30FF).contains(value)
            || (0x31F0...0x31FF).contains(value)
            || (0x1100...0x11FF).contains(value)
            || (0x3130...0x318F).contains(value)
            || (0xAC00...0xD7AF).contains(value)
            || (0x3100...0x312F).contains(value)
    }
}

private let punctuationSet = CharacterSet(charactersIn: "(){}[]<>.,;:'\"!?+-=*/\\|&%^$#@~`")

/// Return true when a character is treated as punctuation.
public func isPunctuationChar(_ char: Character) -> Bool {
    return char.unicodeScalars.allSatisfy { punctuationSet.contains($0) }
}

private func breakLongWord(_ word: String, width: Int, tracker: AnsiCodeTracker, scanCount: inout Int) -> [String] {
    var lines: [String] = []
    var currentLine = tracker.getActiveCodes()
    var currentWidth = 0

    var segments: [WrapSegment] = []
    let boundaries = Array(word.indices) + [word.endIndex]
    var i = 0
    let length = boundaries.count - 1
    var scanState = AnsiScanState()

    while i < length {
        scanCount += 1
        if let range = ansiCodeRange(in: word, at: boundaries[i], scanState: &scanState) {
            segments.append(.ansi(String(word[range])))
            i += word.distance(from: range.lowerBound, to: range.upperBound)
            continue
        }

        var end = i
        while end < length {
            scanCount += 1
            if ansiCodeRange(in: word, at: boundaries[end], scanState: &scanState) != nil {
                break
            }
            end += 1
        }

        let textPortion = word[boundaries[i]..<boundaries[end]]
        for character in textPortion {
            segments.append(.grapheme(character))
        }
        i = end
    }
    scanCount += length + scanState.visited + segments.count

    for segment in segments {
        switch segment {
        case .ansi(let code):
            currentLine += code
            tracker.process(code)
        case .grapheme(let grapheme):
            let graphemeWidth = standaloneCharacterWidth(grapheme) ?? visibleWidth(String(grapheme))
            if currentWidth + graphemeWidth > width {
                let lineEndReset = tracker.getLineEndReset()
                if !lineEndReset.isEmpty {
                    currentLine += lineEndReset
                }
                lines.append(currentLine)
                currentLine = tracker.getActiveCodes()
                currentWidth = 0
            }

            currentLine.append(grapheme)
            currentWidth += graphemeWidth
        }
    }

    if !currentLine.isEmpty {
        lines.append(currentLine)
    }

    return lines.isEmpty ? [""] : lines
}

/// Count the character positions inspected while splitting one long word.
func longWordWrapScanCount(_ word: String, width: Int) -> Int {
    var count = 0
    _ = breakLongWord(word, width: width, tracker: AnsiCodeTracker(), scanCount: &count)
    return count
}

/// Apply a background formatter to a padded line.
public func applyBackgroundToLine(_ line: String, width: Int, bgFn: (String) -> String) -> String {
    let visibleLen = visibleWidth(line)
    let paddingNeeded = max(0, width - visibleLen)
    let padding = String(repeating: " ", count: paddingNeeded)
    let withPadding = line + padding
    return bgFn(withPadding)
}

/// Truncate text to a visible width, preserving ANSI codes and adding an ellipsis.
/// Optionally pad the result with spaces to reach exactly maxWidth.
public func truncateToWidth(_ text: String, maxWidth: Int, ellipsis: String = "...", pad: Bool = false) -> String {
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

        let clippedEllipsis = truncateFragmentToWidth(ellipsis, maxWidth: maxWidth)
        if clippedEllipsis.width == 0 {
            return pad ? String(repeating: " ", count: maxWidth) : ""
        }
        return finalizeTruncatedResult(prefix: "", prefixWidth: 0, ellipsis: clippedEllipsis.text, ellipsisWidth: clippedEllipsis.width, maxWidth: maxWidth, pad: pad)
    }

    if isPrintableAscii(text) {
        if text.count <= maxWidth {
            return pad ? text + String(repeating: " ", count: maxWidth - text.count) : text
        }
        let targetWidth = maxWidth - ellipsisWidth
        return finalizeTruncatedResult(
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
    let hasAnsi = text.contains(ansiEscape)
    let hasTabs = text.contains("\t")

    if !hasAnsi && !hasTabs {
        for character in text {
            let width = standaloneCharacterWidth(character) ?? graphemeWidth(character)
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
        var cursor = text.startIndex
        var scanState = AnsiScanState()
        while cursor < text.endIndex {
            if let range = ansiCodeRange(in: text, at: cursor, scanState: &scanState) {
                pendingAnsi += text[range]
                index += text.distance(from: range.lowerBound, to: range.upperBound)
                cursor = range.upperBound
                continue
            }

            let character = text[cursor]
            let width = standaloneCharacterWidth(character) ?? graphemeWidth(character)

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
            cursor = text.index(after: cursor)
        }
    }

    if !overflowed, index >= length {
        return pad ? text + String(repeating: " ", count: max(0, maxWidth - visibleSoFar)) : text
    }

    return finalizeTruncatedResult(
        prefix: result,
        prefixWidth: keptWidth,
        ellipsis: ellipsis,
        ellipsisWidth: ellipsisWidth,
        maxWidth: maxWidth,
        pad: pad
    )
}

func isPrintableAscii(_ text: String) -> Bool {
    for scalar in text.unicodeScalars {
        if scalar.value < 0x20 || scalar.value > 0x7E {
            return false
        }
    }
    return true
}

private func truncateFragmentToWidth(_ text: String, maxWidth: Int) -> (text: String, width: Int) {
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
    var cursor = text.startIndex
    var scanState = AnsiScanState()

    while cursor < text.endIndex {
        if let range = ansiCodeRange(in: text, at: cursor, scanState: &scanState) {
            pendingAnsi += text[range]
            cursor = range.upperBound
            continue
        }

        let character = text[cursor]
        let characterWidth = standaloneCharacterWidth(character) ?? graphemeWidth(character)
        if width + characterWidth > maxWidth {
            break
        }
        if !pendingAnsi.isEmpty {
            result += pendingAnsi
            pendingAnsi = ""
        }
        result.append(character)
        width += characterWidth
        cursor = text.index(after: cursor)
    }

    return (result, width)
}

private func finalizeTruncatedResult(prefix: String, prefixWidth: Int, ellipsis: String, ellipsisWidth: Int, maxWidth: Int, pad: Bool) -> String {
    let reset = "\u{001B}[0m"
    let hyperlinkClose = getActiveOsc8Close(prefix)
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

private enum Osc8Terminator {
    case bell
    case stringTerminator
}

private func getActiveOsc8Close(_ prefix: String) -> String {
    guard prefix.contains("\u{001B}]8;") else { return "" }

    var activeTerminator: Osc8Terminator?
    var index = prefix.startIndex
    var scanState = AnsiScanState()
    while index < prefix.endIndex {
        guard let range = ansiCodeRange(in: prefix, at: index, scanState: &scanState) else {
            index = prefix.index(after: index)
            continue
        }
        let code = String(prefix[range])

        if code.hasPrefix("\u{001B}]8;") {
            let terminatorLength = code.hasSuffix("\u{0007}") ? 1 : 2
            let bodyLength = code.count - 4 - terminatorLength
            let body = code.substring(from: 4, length: max(0, bodyLength))
            if let separator = body.firstIndex(of: ";") {
                let url = body[body.index(after: separator)...]
                activeTerminator = url.isEmpty ? nil : (terminatorLength == 1 ? .bell : .stringTerminator)
            }
        }
        index = range.upperBound
    }

    switch activeTerminator {
    case .bell: return osc8HyperlinkCloseBell
    case .stringTerminator: return osc8HyperlinkCloseStringTerminator
    default: return ""
    }
}

/// The half-open terminal-cell range occupied by a grapheme.
public struct GraphemeCellRange: Equatable, Sendable {
    public let start: Int
    public let end: Int

    public init(start: Int, end: Int) {
        self.start = start
        self.end = end
    }
}

/// Return the terminal-cell range occupied by the grapheme at a visible column.
public func getGraphemeCellRange(line: String, column: Int) -> GraphemeCellRange? {
    guard column >= 0 else { return nil }

    var currentColumn = 0
    var index = line.startIndex
    var scanState = AnsiScanState()
    while index < line.endIndex {
        if let range = ansiCodeRange(in: line, at: index, scanState: &scanState) {
            index = range.upperBound
            continue
        }

        var textEnd = index
        while textEnd < line.endIndex, ansiCodeRange(in: line, at: textEnd, scanState: &scanState) == nil {
            textEnd = line.index(after: textEnd)
        }

        let text = line[index..<textEnd]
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

/// Extract a range of visible columns from a line. Handles ANSI codes and wide chars.
public func sliceByColumn(_ line: String, startCol: Int, length: Int, strict: Bool = false) -> String {
    return sliceWithWidth(line, startCol: startCol, length: length, strict: strict).text
}

/// These scalar ranges contain no marks, joiners, variation selectors,
/// regional indicators, Hangul jamo, emoji modifiers, or prepend characters.
func isStandaloneSliceScalar(_ value: UInt32) -> Bool {
    if (0x20...0x7E).contains(value) { return true }
    if (0xA0...0x2FF).contains(value) { return value != 0xAD }
    if (0x2010...0x2BFF).contains(value) {
        return !(0x2028...0x202E).contains(value)
            && !(0x2060...0x206F).contains(value)
            && !(0x20D0...0x20FF).contains(value)
    }
    return (0x3040...0x3096).contains(value)
        || (0x30A0...0x30FF).contains(value)
        || (0x4E00...0x9FFF).contains(value)
        || (0xFF01...0xFF60).contains(value)
}

/// Like sliceByColumn but also returns the actual visible width of the result.
public func sliceWithWidth(
    _ line: String,
    startCol: Int,
    length: Int,
    strict: Bool = false
) -> (text: String, width: Int) {
    if length <= 0 {
        return ("", 0)
    }

    let endCol = startCol + length

    // Every printable ASCII byte is one grapheme and one terminal cell.
    // This covers plain rows without an ANSI scan or per-character widths.
    if line.utf8.allSatisfy({ (0x20...0x7E).contains($0) }) {
        let from = max(0, startCol)
        let to = min(line.utf8.count, endCol)
        guard to > from else { return ("", 0) }
        let lower = line.utf8.index(line.utf8.startIndex, offsetBy: from)
        let upper = line.utf8.index(lower, offsetBy: to - from)
        return (String(line[lower..<upper]), to - from)
    }

    var result = ""
    var resultWidth = 0
    var currentCol = 0
    var index = line.startIndex
    var pendingAnsi = ""
    var scanState = AnsiScanState()

    while index < line.endIndex {
        if let range = ansiCodeRange(in: line, at: index, scanState: &scanState) {
            let code = line[range]
            if currentCol >= startCol && currentCol < endCol {
                // Keep codes before the range ahead of codes at the boundary.
                result += pendingAnsi
                result += code
                pendingAnsi = ""
            } else if currentCol < startCol {
                pendingAnsi += code
            }
            index = range.upperBound
            continue
        }

        var textEnd = index
        while textEnd < line.endIndex && ansiCodeRange(in: line, at: textEnd, scanState: &scanState) == nil {
            textEnd = line.index(after: textEnd)
        }

        let textPortion = line[index..<textEnd]
        // A printable ASCII run can be clipped with byte offsets. The byte
        // boundaries are also scalar and grapheme boundaries in this run.
        if textPortion.utf8.allSatisfy({ (0x20...0x7E).contains($0) }) {
            let count = textPortion.utf8.count
            let from = max(0, startCol - currentCol)
            let to = min(count, endCol - currentCol)
            if to > from {
                result += pendingAnsi
                pendingAnsi = ""
                let lower = textPortion.utf8.index(textPortion.utf8.startIndex, offsetBy: from)
                let upper = textPortion.utf8.index(lower, offsetBy: to - from)
                result += textPortion[lower..<upper]
                resultWidth += to - from
            }
            currentCol += count
            index = textEnd
            if currentCol >= endCol { break }
            continue
        }

        // A whole standalone run has one grapheme per scalar. The existing
        // visible-width cache memoizes widths for recurring non-ASCII scalars.
        if textPortion.unicodeScalars.allSatisfy({ isStandaloneSliceScalar($0.value) }) {
            for scalar in textPortion.unicodeScalars {
                let width = visibleWidth(String(scalar))
                let inRange = currentCol >= startCol && currentCol < endCol
                if inRange && (!strict || currentCol + width <= endCol) {
                    result += pendingAnsi
                    pendingAnsi = ""
                    result.unicodeScalars.append(scalar)
                    resultWidth += width
                }
                currentCol += width
                if currentCol >= endCol { break }
            }
            index = textEnd
            if currentCol >= endCol { break }
            continue
        }

        for grapheme in textPortion {
            let w = visibleWidth(String(grapheme))
            let inRange = currentCol >= startCol && currentCol < endCol
            let fits = !strict || currentCol + w <= endCol
            if inRange && fits {
                if !pendingAnsi.isEmpty {
                    result += pendingAnsi
                    pendingAnsi = ""
                }
                result.append(grapheme)
                resultWidth += w
            }
            currentCol += w
            if currentCol >= endCol {
                break
            }
        }
        index = textEnd
        if currentCol >= endCol {
            break
        }
    }

    return (result, resultWidth)
}

/// Extract "before" and "after" segments from a line in a single pass.
@MainActor
public func extractSegments(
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
    var index = line.startIndex
    var pendingAnsiBefore = ""
    var afterStarted = false
    let afterEnd = afterStart + afterLen
    var scanState = AnsiScanState()

    let pooledStyleTracker = AnsiCodeTracker()
    pooledStyleTracker.clear()

    while index < line.endIndex {
        if let range = ansiCodeRange(in: line, at: index, scanState: &scanState) {
            let code = String(line[range])
            pooledStyleTracker.process(code)
            if currentCol < beforeEnd {
                pendingAnsiBefore += code
            } else if currentCol >= afterStart && currentCol < afterEnd
                && (afterStarted || code.hasPrefix("\u{1b}_")) {
                // Keep APC markers at the start of the retained suffix.
                after += code
            }
            index = range.upperBound
            continue
        }

        var textEnd = index
        while textEnd < line.endIndex && ansiCodeRange(in: line, at: textEnd, scanState: &scanState) == nil {
            textEnd = line.index(after: textEnd)
        }

        let textPortion = line[index..<textEnd]
        for grapheme in textPortion {
            let w = standaloneCharacterWidth(grapheme) ?? visibleWidth(String(grapheme))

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

        index = textEnd
        let done = afterLen <= 0 ? currentCol >= beforeEnd : currentCol >= afterEnd
        if done { break }
    }

    return (before, beforeWidth, after, afterWidth)
}

private enum WrapSegment {
    case ansi(String)
    case grapheme(Character)
}

func trimTrailingSpaces(_ text: String) -> String {
    guard !text.isEmpty else { return text }
    var result = text
    while result.last == " " {
        result.removeLast()
    }
    return result
}

/// Extract one ANSI, OSC, or APC escape sequence at a character offset.
public func extractAnsiCode(_ text: String, at index: Int) -> (code: String, length: Int)? {
    guard index >= 0, index < text.count else { return nil }
    let start = text.index(text.startIndex, offsetBy: index)
    guard let range = ansiCodeRange(in: text, at: start) else { return nil }
    return (String(text[range]), text.distance(from: range.lowerBound, to: range.upperBound))
}

/// Scan from a native index so a caller can advance through long strings in linear time.
func ansiCodeRange(in text: String, at start: String.Index) -> Range<String.Index>? {
    guard start < text.endIndex, text[start] == "\u{001B}" else { return nil }
    let second = text.index(after: start)
    guard second < text.endIndex else { return nil }
    let introducer = text[second]
    var cursor = text.index(after: second)

    if introducer == "[" {
        while cursor < text.endIndex {
            if "mGKHJ".contains(text[cursor]) {
                return start..<text.index(after: cursor)
            }
            cursor = text.index(after: cursor)
        }
        return nil
    }
    if introducer == "]" || introducer == "_" {
        while cursor < text.endIndex {
            let character = text[cursor]
            if character == "\u{0007}" { return start..<text.index(after: cursor) }
            if character == "\u{001B}" {
                let next = text.index(after: cursor)
                if next < text.endIndex, text[next] == "\\" {
                    return start..<text.index(after: next)
                }
            }
            cursor = text.index(after: cursor)
        }
    }
    return nil
}

/// Return the background color active at the end of an ANSI string.
public func getActiveBackgroundAnsi(_ text: String) -> String {
    let tracker = AnsiCodeTracker()
    updateTrackerFromText(text, tracker: tracker)
    return tracker.activeBackgroundCode
}

func updateTrackerFromText(_ text: String, tracker: AnsiCodeTracker) {
    var index = text.startIndex
    var scanState = AnsiScanState()
    while index < text.endIndex {
        if let range = ansiCodeRange(in: text, at: index, scanState: &scanState) {
            tracker.process(String(text[range]))
            index = range.upperBound
        } else {
            index = text.index(after: index)
        }
    }
}

func splitIntoTokensWithAnsi(_ text: String) -> [String] {
    var tokens: [String] = []
    var current = ""
    var pendingAnsi = ""
    var inWhitespace = false

    var index = text.startIndex
    var scanState = AnsiScanState()
    while index < text.endIndex {
        if let range = ansiCodeRange(in: text, at: index, scanState: &scanState) {
            pendingAnsi += text[range]
            index = range.upperBound
            continue
        }

        let char = text[index]
        let charIsSpace = char == " "

        if charIsSpace != inWhitespace, !current.isEmpty {
            tokens.append(current)
            current = ""
        }

        if !pendingAnsi.isEmpty {
            current += pendingAnsi
            pendingAnsi = ""
        }

        inWhitespace = charIsSpace
        current.append(char)
        index = text.index(after: index)
    }

    if !pendingAnsi.isEmpty {
        current += pendingAnsi
    }

    if !current.isEmpty {
        tokens.append(current)
    }

    return tokens
}

final class AnsiCodeTracker {
    private var bold = false
    private var dim = false
    private var italic = false
    private var underline = false
    private var blink = false
    private var inverse = false
    private var hidden = false
    private var strikethrough = false
    private var fgColor: String?
    private var bgColor: String?
    var activeBackgroundCode: String { bgColor.map { "\u{001B}[\($0)m" } ?? "" }

    func process(_ ansiCode: String) {
        guard ansiCode.hasSuffix("m"), ansiCode.hasPrefix("\u{001B}[") else {
            return
        }

        let paramsStart = ansiCode.index(ansiCode.startIndex, offsetBy: 2)
        let paramsEnd = ansiCode.index(before: ansiCode.endIndex)
        let params = String(ansiCode[paramsStart..<paramsEnd])

        if params.isEmpty || params == "0" {
            reset()
            return
        }

        let parts = params.split(separator: ";")
        var i = 0
        while i < parts.count {
            let part = parts[i]
            let code = Int(part) ?? 0

            if code == 38 || code == 48 {
                if i + 2 < parts.count, parts[i + 1] == "5" {
                    let colorCode = "\(code);\(parts[i + 1]);\(parts[i + 2])"
                    if code == 38 {
                        fgColor = colorCode
                    } else {
                        bgColor = colorCode
                    }
                    i += 3
                    continue
                } else if i + 4 < parts.count, parts[i + 1] == "2" {
                    let colorCode = "\(code);\(parts[i + 1]);\(parts[i + 2]);\(parts[i + 3]);\(parts[i + 4])"
                    if code == 38 {
                        fgColor = colorCode
                    } else {
                        bgColor = colorCode
                    }
                    i += 5
                    continue
                }
            }

            switch code {
            case 0:
                reset()
            case 1:
                bold = true
            case 2:
                dim = true
            case 3:
                italic = true
            case 4:
                underline = true
            case 5:
                blink = true
            case 7:
                inverse = true
            case 8:
                hidden = true
            case 9:
                strikethrough = true
            case 21:
                bold = false
            case 22:
                bold = false
                dim = false
            case 23:
                italic = false
            case 24:
                underline = false
            case 25:
                blink = false
            case 27:
                inverse = false
            case 28:
                hidden = false
            case 29:
                strikethrough = false
            case 39:
                fgColor = nil
            case 49:
                bgColor = nil
            default:
                if (30...37).contains(code) || (90...97).contains(code) {
                    fgColor = String(code)
                } else if (40...47).contains(code) || (100...107).contains(code) {
                    bgColor = String(code)
                }
            }
            i += 1
        }
    }

    func clear() {
        reset()
    }

    func getActiveCodes() -> String {
        var codes: [String] = []
        if bold { codes.append("1") }
        if dim { codes.append("2") }
        if italic { codes.append("3") }
        if underline { codes.append("4") }
        if blink { codes.append("5") }
        if inverse { codes.append("7") }
        if hidden { codes.append("8") }
        if strikethrough { codes.append("9") }
        if let fgColor { codes.append(fgColor) }
        if let bgColor { codes.append(bgColor) }

        guard !codes.isEmpty else { return "" }
        return "\u{001B}[" + codes.joined(separator: ";") + "m"
    }

    func getLineEndReset() -> String {
        var reset = ""
        if underline {
            reset += "\u{001B}[24m"
        }
        if strikethrough {
            reset += "\u{001B}[29m"
        }
        return reset
    }

    private func reset() {
        bold = false
        dim = false
        italic = false
        underline = false
        blink = false
        inverse = false
        hidden = false
        strikethrough = false
        fgColor = nil
        bgColor = nil
    }
}
