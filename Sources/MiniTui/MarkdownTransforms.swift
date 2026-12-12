import Foundation

/// A width-aware Markdown source transform.
public typealias MarkdownSourceTransform = @Sendable (_ source: String, _ width: Int) -> String

private struct MarkdownFence {
    let character: Character
    let length: Int
    let closing: Bool
}

private func markdownFence(in line: String, openFence: MarkdownFence?) -> MarkdownFence? {
    let characters = Array(line)
    var position = 0
    while position < characters.count, position < 3, characters[position] == " " {
        position += 1
    }
    guard position < characters.count,
          characters[position] == "`" || characters[position] == "~" else { return nil }
    let character = characters[position]
    let start = position
    while position < characters.count, characters[position] == character { position += 1 }
    let length = position - start
    guard length >= 3 else { return nil }

    if let openFence {
        guard character == openFence.character, length >= openFence.length else { return nil }
        let remainder = characters[position...]
        guard remainder.allSatisfy({ $0 == " " || $0 == "\t" }) else { return nil }
        return MarkdownFence(character: character, length: length, closing: true)
    }
    return MarkdownFence(character: character, length: length, closing: false)
}

private func isEscaped(_ characters: [Character], at index: Int) -> Bool {
    var backslashes = 0
    var position = index - 1
    while position >= 0, characters[position] == "\\" {
        backslashes += 1
        position -= 1
    }
    return backslashes % 2 == 1
}

private func runLength(of character: Character, at index: Int, in characters: [Character]) -> Int {
    var position = index
    while position < characters.count, characters[position] == character { position += 1 }
    return position - index
}

private func findBacktickClose(run: Int, from start: Int, in characters: [Character]) -> Int? {
    var position = start
    while position < characters.count {
        if characters[position] == "`" {
            let candidateRun = runLength(of: "`", at: position, in: characters)
            if candidateRun == run { return position }
            position += candidateRun
        } else {
            position += 1
        }
    }
    return nil
}

private func findMathClose(
    delimiter: [Character],
    from start: Int,
    allowNewline: Bool,
    in characters: [Character]
) -> Int? {
    var position = start
    while position + delimiter.count <= characters.count {
        if !allowNewline, characters[position] == "\n" { return nil }
        if Array(characters[position..<(position + delimiter.count)]) == delimiter,
           !isEscaped(characters, at: position) {
            return position
        }
        position += 1
    }
    return nil
}

private func isLikelyInlineDollarMath(
    body: String,
    closeEnd: Int,
    characters: [Character]
) -> Bool {
    guard !body.isEmpty, body.first?.isWhitespace != true, body.last?.isWhitespace != true else { return false }
    if closeEnd < characters.count, characters[closeEnd].isNumber { return false }
    if body.contains("`") { return false }

    let bodyCharacters = Array(body)
    let isEnvironmentName = !bodyCharacters.isEmpty
        && (bodyCharacters[0].isUppercase || bodyCharacters[0] == "_")
        && bodyCharacters.allSatisfy { $0.isUppercase || $0.isNumber || $0 == "_" }
    if isEnvironmentName, closeEnd < characters.count {
        let next = characters[closeEnd]
        if next.isLetter || next == "_" { return false }
    }
    return true
}

// Match the table boundary used by the upstream display-math tokenizer. One of the
// two rows must have a pipe, so an ordinary thematic break is not a table boundary.
func containsMarkdownTableStart(_ source: String) -> Bool {
    let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
    let delimiter = #"^ {0,3}\|?[ \t]*:?-+:?[ \t]*(?:\|[ \t]*:?-+:?[ \t]*)*\|?[ \t]*$"#
    for index in lines.indices.dropLast() {
        let next = lines[index + 1]
        if (lines[index].contains("|") || next.contains("|")),
           next.range(of: delimiter, options: .regularExpression) != nil {
            return true
        }
    }
    return false
}

/// `protectDisplay`, when set, takes the raw source and the rendered layout (nil when LaTeX did not
/// render) of each display math span and returns a placeholder. The renderer then chooses the form
/// with the width of the block that holds the math.
private func transformMathSegment(_ source: String, width: Int, rawFallback: (String) -> String,
                                  protectDisplay: ((String, String?) -> String)? = nil) -> String {
    let characters = Array(source)
    var result = ""
    var position = 0

    while position < characters.count {
        if characters[position] == "`" {
            let run = runLength(of: "`", at: position, in: characters)
            if let close = findBacktickClose(run: run, from: position + run, in: characters) {
                result += String(characters[position..<(close + run)])
                position = close + run
            } else {
                result += String(characters[position...])
                break
            }
            continue
        }

        var opening: [Character]?
        var closing: [Character]?
        var display = false
        var allowNewline = false
        if characters[position] == "$", !isEscaped(characters, at: position) {
            if position + 1 < characters.count, characters[position + 1] == "$" {
                opening = ["$", "$"]
                closing = ["$", "$"]
                display = true
                allowNewline = true
            } else if position + 1 >= characters.count || characters[position + 1].isWhitespace == false {
                opening = ["$"]
                closing = ["$"]
            }
        } else if characters[position] == "\\", !isEscaped(characters, at: position),
                  position + 1 < characters.count {
            if characters[position + 1] == "(" {
                opening = ["\\", "("]
                closing = ["\\", ")"]
            } else if characters[position + 1] == "[" {
                opening = ["\\", "["]
                closing = ["\\", "]"]
                display = true
                allowNewline = true
            }
        }

        guard let opening, let closing,
              let close = findMathClose(
                delimiter: closing,
                from: position + opening.count,
                allowNewline: allowNewline,
                in: characters
              ) else {
            result.append(characters[position])
            position += 1
            continue
        }

        let body = String(characters[(position + opening.count)..<close])
        let closeEnd = close + closing.count
        if display, containsMarkdownTableStart(body) {
            result += String(opening)
            position += opening.count
            continue
        }
        if opening == ["$"], !isLikelyInlineDollarMath(body: body, closeEnd: closeEnd, characters: characters) {
            result.append(characters[position])
            position += 1
            continue
        }

        let latexSource = display ? body.trimmingCharacters(in: .whitespacesAndNewlines) : body
        if display, let protectDisplay {
            let raw = String(characters[position..<closeEnd]).trimmingCharacters(in: .whitespacesAndNewlines)
            result += protectDisplay(raw, renderLatex(latexSource, options: RenderLatexOptions(display: true)))
            position = closeEnd
            continue
        }
        if let rendered = renderLatex(latexSource, options: RenderLatexOptions(display: display)) {
            if display, rendered.split(separator: "\n", omittingEmptySubsequences: false).contains(where: { visibleWidth(String($0)) > width }) {
                result += rawFallback(String(characters[position..<closeEnd]).trimmingCharacters(in: .whitespacesAndNewlines))
            } else {
                // Swift Markdown changes soft line breaks to spaces. Use Markdown hard breaks so a
                // stacked layout remains a line array after parsing.
                result += display ? rendered.replacingOccurrences(of: "\n", with: "  \n") : rendered
            }
        } else {
            let raw = String(characters[position..<closeEnd])
            result += display ? rawFallback(raw.trimmingCharacters(in: .whitespacesAndNewlines)) : raw
        }
        position = closeEnd
    }
    return result
}

/// A display math span kept out of Markdown parsing: its raw source and its rendered layout.
struct MarkdownDisplayMath: Equatable {
    let raw: String
    let rendered: String?

    /// The rendered rows when every row fits `width`, else the raw source rows. A 2D layout
    /// cannot be wrapped row by row.
    func lines(width: Int) -> [String] {
        if let rendered {
            let rows = rendered.components(separatedBy: "\n")
            if rows.allSatisfy({ visibleWidth($0) <= width }) { return rows }
        }
        return raw.components(separatedBy: "\n")
    }
}

struct MarkdownLatexTransformResult {
    let source: String
    let rawDisplayMath: [String: MarkdownDisplayMath]
}

private func transformMarkdownLatexResult(_ source: String, width: Int, protectRaw: Bool) -> MarkdownLatexTransformResult {
    let lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    var result: [String] = []
    var pending: [String] = []
    var openFence: MarkdownFence?
    var rawDisplayMath: [String: MarkdownDisplayMath] = [:]
    var markerIndex = 0
    // Find literal placeholders once so each new display span can check for collisions.
    // Scalar rules here and literal searches in the renderer: one match rule in the two places.
    let sourceMarkers: Set<String> = if protectRaw, source.unicodeScalars.contains("\u{E000}") {
        Set(source.matches(of: /\u{E000}MiniTuiMath[0-9]+\u{E001}/.matchingSemantics(.unicodeScalar)).map { String($0.output) })
    } else {
        []
    }

    func protectDisplay(_ raw: String, _ rendered: String?) -> String {
        var marker = "\u{E000}MiniTuiMath\(markerIndex)\u{E001}"
        while sourceMarkers.contains(marker) {
            markerIndex += 1
            marker = "\u{E000}MiniTuiMath\(markerIndex)\u{E001}"
        }
        rawDisplayMath[marker] = MarkdownDisplayMath(raw: raw, rendered: rendered)
        markerIndex += 1
        return marker
    }

    func rawFallback(_ raw: String) -> String {
        guard protectRaw else { return raw }
        return protectDisplay(raw, nil)
    }

    func flushPending() {
        guard !pending.isEmpty else { return }
        let transformed = transformMathSegment(pending.joined(separator: "\n"), width: width, rawFallback: rawFallback,
                                               protectDisplay: protectRaw ? protectDisplay : nil)
        result += transformed.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        pending.removeAll(keepingCapacity: true)
    }

    for line in lines {
        if let currentFence = openFence {
            result.append(line)
            if markdownFence(in: line, openFence: currentFence)?.closing == true {
                openFence = nil
            }
            continue
        }

        if let fence = markdownFence(in: line, openFence: nil) {
            flushPending()
            result.append(line)
            openFence = fence
        } else {
            pending.append(line)
        }
    }
    flushPending()
    return MarkdownLatexTransformResult(source: result.joined(separator: "\n"), rawDisplayMath: rawDisplayMath)
}

/// Replace complete LaTeX spans in Markdown source with Unicode terminal text.
///
/// Fenced code blocks and inline code spans are not changed. Display layouts wider than the
/// available width stay as raw source.
public func transformMarkdownLatex(_ source: String, width: Int) -> String {
    transformMarkdownLatexResult(source, width: width, protectRaw: false).source
}

func transformMarkdownLatexForRendering(_ source: String, width: Int) -> MarkdownLatexTransformResult {
    transformMarkdownLatexResult(source, width: width, protectRaw: true)
}
