import Foundation

public struct InputOptions {
    public var prompt: String
    public var placeholder: String
    public var placeholderStyle: (String) -> String
    public init(prompt: String = "> ", placeholder: String = "", placeholderStyle: @escaping (String) -> String = { $0 }) {
        self.prompt = prompt; self.placeholder = placeholder; self.placeholderStyle = placeholderStyle
    }
}

/// Single-line text input with cursor and editing shortcuts.
public final class Input: SystemCursorAware, KillBufferAware, Focusable {
    private enum LastAction {
        case kill
        case yank
        case typingWord
    }

    private let options: InputOptions
    private let killBuffer: KillBuffer
    private var renderedStartColumn = 0
    public var focused = false
    private var value: String = ""
    private var cursor: Int = 0
    private var lastAction: LastAction?
    private var undoStack: [(value: String, cursor: Int)] = []
    /// Called when the user submits with Enter.
    public var onSubmit: ((String) -> Void)?
    /// Called when the user cancels with Escape or Ctrl+C.
    public var onEscape: (() -> Void)?
    /// Called when the user presses Ctrl-D on an empty input.
    public var onEnd: (() -> Void)?
    /// When true, do not render a custom cursor and rely on the system cursor.
    public var usesSystemCursor = false

    private var pasteBuffer: String = ""
    private var isInPaste = false

    /// Create an empty input.
    public convenience init(options: InputOptions = InputOptions()) {
        self.init(options: options, killBuffer: .shared)
    }

    init(options: InputOptions = InputOptions(), killBuffer: KillBuffer) {
        self.options = options
        self.killBuffer = killBuffer
    }

    /// Return the current input value.
    public func getValue() -> String {
        return value
    }

    /// Replace the value and put the cursor at the end. Undo restores the previous edit.
    public func setValue(_ value: String) {
        // Break the shared kill chain only when this input made it, so a programmatic
        // update does not join the kills of a different component.
        setLastAction(nil, breakSharedChain: lastAction == .kill)
        if !self.value.utf8.elementsEqual(value.utf8) {
            pushUndoSnapshot()
        }
        self.value = value
        cursor = value.count
    }

    /// Handle raw terminal input when focused.
    public func handleInput(_ data: String) {
        var input = data

        if input.contains("\u{001B}[200~") {
            isInPaste = true
            pasteBuffer = ""
            input = input.replacingOccurrences(of: "\u{001B}[200~", with: "")
        }

        if isInPaste {
            pasteBuffer += input
            if let endRange = pasteBuffer.range(of: "\u{001B}[201~") {
                let pasteContent = String(pasteBuffer[..<endRange.lowerBound])
                handlePaste(pasteContent)
                isInPaste = false

                let remaining = String(pasteBuffer[endRange.upperBound...])
                pasteBuffer = ""
                if !remaining.isEmpty {
                    handleInput(remaining)
                }
            }
            return
        }

        let kb = getKeybindings()

        if isSuspendKey(input, keybindings: kb) {
            setLastAction(nil)
            sendSuspendSignal()
            return
        }

        if matchesKey(input, Key.ctrl("d")) {
            if value.isEmpty {
                setLastAction(nil)
                onEnd?()
                return
            }
        }

        if kb.matches(input, TUIKeybinding.selectCancel) {
            setLastAction(nil)
            onEscape?()
            return
        }

        if kb.matches(input, TUIKeybinding.editorUndo) {
            if let snapshot = undoStack.popLast() {
                value = snapshot.value
                cursor = snapshot.cursor
                setLastAction(nil)
            }
            return
        }

        if kb.matches(input, TUIKeybinding.inputSubmit) || input == "\n" {
            setLastAction(nil)
            onSubmit?(value)
            return
        }

        if kb.matches(input, TUIKeybinding.editorDeleteCharBackward) {
            setLastAction(nil)
            if cursor > 0 {
                pushUndoSnapshot()
                let before = value.prefixCharacters(cursor - 1)
                let after = value.substring(from: cursor, length: value.count - cursor)
                value = before + after
                cursor -= 1
            }
            return
        }

        if kb.matches(input, TUIKeybinding.editorDeleteCharForward) {
            setLastAction(nil)
            if cursor < value.count {
                pushUndoSnapshot()
                let before = value.prefixCharacters(cursor)
                let after = value.substring(from: cursor + 1, length: value.count - cursor - 1)
                value = before + after
            }
            return
        }

        if kb.matches(input, TUIKeybinding.editorDeleteWordBackward) {
            killWordBackwards()
            return
        }

        if kb.matches(input, TUIKeybinding.editorDeleteToLineStart) {
            killToStartOfLine()
            return
        }

        if kb.matches(input, TUIKeybinding.editorDeleteToLineEnd) {
            killToEndOfLine()
            return
        }

        if kb.matches(input, TUIKeybinding.editorYank) {
            yankKillBuffer()
            return
        }

        if kb.matches(input, TUIKeybinding.editorYankPop) {
            yankPop()
            return
        }

        if kb.matches(input, TUIKeybinding.editorDeleteWordForward) {
            killWordForwards()
            return
        }

        if kb.matches(input, TUIKeybinding.editorCursorLeft) {
            setLastAction(nil)
            if cursor > 0 {
                cursor -= 1
            }
            return
        }

        if kb.matches(input, TUIKeybinding.editorCursorRight) {
            setLastAction(nil)
            if cursor < value.count {
                cursor += 1
            }
            return
        }

        if kb.matches(input, TUIKeybinding.editorCursorLineStart) {
            setLastAction(nil)
            cursor = 0
            return
        }

        if kb.matches(input, TUIKeybinding.editorCursorLineEnd) {
            setLastAction(nil)
            cursor = value.count
            return
        }

        if kb.matches(input, TUIKeybinding.editorCursorWordLeft) {
            setLastAction(nil)
            moveWordBackwards()
            return
        }

        if kb.matches(input, TUIKeybinding.editorCursorWordRight) {
            setLastAction(nil)
            moveWordForwards()
            return
        }

        if let printable = decodePrintableKey(input) {
            insertTypedText(printable)
            return
        }

        let hasControlChars = input.unicodeScalars.contains { scalar in
            let value = scalar.value
            return value < 32 || value == 0x7F || (0x80...0x9F).contains(value)
        }
        if !hasControlChars {
            insertTypedText(input)
        }
    }

    public func handleMouse(_ event: TuiMouseEvent) -> TuiMouseEventResult? {
        guard event.type == .press, event.button == .left, event.y == 0 else { return nil }
        let targetColumn = renderedStartColumn + max(0, event.x - 2)
        var column = 0
        cursor = value.count
        for (index, grapheme) in value.enumerated() {
            let next = column + visibleWidth(String(grapheme))
            if targetColumn < next { cursor = index; break }
            column = next
        }
        setLastAction(nil)
        return TuiMouseEventResult(handled: true, focus: true)
    }

    /// Render the input line with a prompt and cursor.
    public func render(width: Int) -> [String] {
        let prompt = options.prompt
        let availableWidth = width - visibleWidth(prompt)
        if availableWidth <= 0 {
            return [truncateToWidth(prompt, maxWidth: width, ellipsis: "")]
        }

        if value.isEmpty, !options.placeholder.isEmpty {
            let placeholder = truncateToWidth(options.placeholder, maxWidth: availableWidth, ellipsis: "")
            let first = placeholder.first.map(String.init) ?? " "
            let rest = String(placeholder.dropFirst())
            let marker = focused || usesSystemCursor ? systemCursorMarker : ""
            let text = marker + renderFakeCursor(options.placeholderStyle(first)) + options.placeholderStyle(rest)
            return [prompt + text + String(repeating: " ", count: max(0, availableWidth - visibleWidth(text)))]
        }
        renderedStartColumn = 0
        var visibleText = ""
        var cursorDisplay = cursor

        let totalWidth = visibleWidth(value)
        if totalWidth < availableWidth {
            visibleText = value
        } else {
            // Measure the visible width of text before the cursor for scroll calculations
            let textBeforeCursor = value.prefixCharacters(cursor)
            let cursorColWidth = visibleWidth(textBeforeCursor)
            let scrollWidth = cursor == value.count ? max(0, availableWidth - 1) : availableWidth
            let halfWidth = scrollWidth / 2

            if cursorColWidth < halfWidth {
                visibleText = sliceByColumn(value, startCol: 0, length: scrollWidth, strict: true)
                cursorDisplay = cursor
            } else if cursorColWidth > totalWidth - halfWidth {
                let startCol = max(0, totalWidth - scrollWidth)
                renderedStartColumn = startCol
                visibleText = sliceByColumn(value, startCol: startCol, length: scrollWidth, strict: true)
                cursorDisplay = visibleText.count - (value.count - cursor)
            } else {
                let startCol = max(0, cursorColWidth - halfWidth)
                renderedStartColumn = startCol
                visibleText = sliceByColumn(value, startCol: startCol, length: scrollWidth, strict: true)
                let slicedBefore = sliceByColumn(value, startCol: startCol, length: cursorColWidth - startCol, strict: true)
                cursorDisplay = slicedBefore.count
            }
        }

        let beforeCursor = visibleText.prefixCharacters(cursorDisplay)
        let afterCursor = visibleText.substring(from: cursorDisplay, length: max(0, visibleText.count - cursorDisplay))
        let textWithCursor: String

        let atCursor = afterCursor.isEmpty ? " " : afterCursor.prefixCharacters(1)
        let remaining = afterCursor.isEmpty ? "" : afterCursor.substring(from: 1, length: max(0, afterCursor.count - 1))
        let cursorChar = renderFakeCursor(atCursor)
        textWithCursor = beforeCursor + (focused || usesSystemCursor ? systemCursorMarker : "") + cursorChar + remaining

        let visualLength = visibleWidth(textWithCursor)
        let padding = String(repeating: " ", count: max(0, availableWidth - visualLength))
        let line = prompt + textWithCursor + padding

        return [line]
    }

    private func deleteWordBackwards() {
        guard cursor > 0 else { return }

        let oldCursor = cursor
        moveWordBackwards()
        let deleteFrom = cursor
        cursor = oldCursor

        let before = value.prefixCharacters(deleteFrom)
        let after = value.substring(from: cursor, length: value.count - cursor)
        value = before + after
        cursor = deleteFrom
    }

    private func moveWordBackwards() {
        guard cursor > 0 else { return }

        var textBeforeCursor = Array(value.prefixCharacters(cursor))

        while let last = textBeforeCursor.last, isWhitespaceChar(last) {
            textBeforeCursor.removeLast()
            cursor -= 1
        }

        if let last = textBeforeCursor.last {
            if isPunctuationChar(last) {
                while let tail = textBeforeCursor.last, isPunctuationChar(tail) {
                    textBeforeCursor.removeLast()
                    cursor -= 1
                }
            } else {
                while let tail = textBeforeCursor.last,
                      !isWhitespaceChar(tail),
                      !isPunctuationChar(tail) {
                    textBeforeCursor.removeLast()
                    cursor -= 1
                }
            }
        }
    }

    private func moveWordForwards() {
        guard cursor < value.count else { return }

        let textAfterCursor = Array(value.substring(from: cursor, length: value.count - cursor))
        var index = 0

        while index < textAfterCursor.count, isWhitespaceChar(textAfterCursor[index]) {
            cursor += 1
            index += 1
        }

        if index < textAfterCursor.count {
            let first = textAfterCursor[index]
            if isPunctuationChar(first) {
                while index < textAfterCursor.count, isPunctuationChar(textAfterCursor[index]) {
                    cursor += 1
                    index += 1
                }
            } else {
                while index < textAfterCursor.count,
                      !isWhitespaceChar(textAfterCursor[index]),
                      !isPunctuationChar(textAfterCursor[index]) {
                    cursor += 1
                    index += 1
                }
            }
        }
    }

    private func pushUndoSnapshot() {
        undoStack.append((value, cursor))
    }

    private func insertTypedText(_ text: String) {
        guard !text.isEmpty else { return }
        if lastAction != .typingWord || text.unicodeScalars.contains(where: { $0.properties.isWhitespace || $0 == "\u{FEFF}" }) {
            pushUndoSnapshot()
        }
        setLastAction(.typingWord)
        insertAtCursor(text)
    }

    private func insertAtCursor(_ text: String) {
        let prefix = value.prefixCharacters(cursor) + text
        let suffix = value.substring(from: cursor, length: value.count - cursor)
        value = prefix + suffix
        cursor = prefix.count
    }

    private func handlePaste(_ pastedText: String) {
        pushUndoSnapshot()
        setLastAction(nil)
        insertAtCursor(Input.singleLineText(pastedText))
    }

    /// Make text safe for the single-line value: a tab becomes four spaces, and
    /// line breaks and other C0, DEL and C1 control characters are removed.
    static func singleLineText(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x09:
                scalars.append(contentsOf: "    ".unicodeScalars)
            case 0x00...0x1F, 0x7F...0x9F:
                continue
            default:
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    private func killToStartOfLine() {
        guard cursor > 0 else { return }
        pushUndoSnapshot()
        let deleted = value.prefixCharacters(cursor)
        let remaining = value.substring(from: cursor, length: value.count - cursor)
        killBuffer.registerKill(deleted, append: true, prepend: true)
        value = remaining
        cursor = 0
        setLastAction(.kill)
    }

    private func killToEndOfLine() {
        guard cursor < value.count else { return }
        pushUndoSnapshot()
        let before = value.prefixCharacters(cursor)
        let after = value.substring(from: cursor, length: value.count - cursor)
        killBuffer.registerKill(after, append: true)
        value = before
        setLastAction(.kill)
    }

    private func yankKillBuffer() {
        let text = Input.singleLineText(killBuffer.yank())
        guard !text.isEmpty else { return }
        pushUndoSnapshot()
        insertAtCursor(text)
        setLastAction(.yank)
    }

    private func yankPop() {
        guard lastAction == .yank, killBuffer.hasMultipleEntries() else { return }
        pushUndoSnapshot()

        let previousText = Input.singleLineText(killBuffer.yank())
        let deleteLength = min(previousText.count, cursor)
        if deleteLength > 0 {
            let before = value.prefixCharacters(cursor - deleteLength)
            let after = value.substring(from: cursor, length: value.count - cursor)
            value = before + after
            cursor -= deleteLength
        }

        insertAtCursor(Input.singleLineText(killBuffer.rotate()))
        setLastAction(.yank)
    }

    private func killWordBackwards() {
        guard cursor > 0 else { return }
        pushUndoSnapshot()

        let oldCursor = cursor
        moveWordBackwards()
        let deleteFrom = cursor
        cursor = oldCursor

        let before = value.prefixCharacters(deleteFrom)
        let after = value.substring(from: cursor, length: value.count - cursor)
        let deleted = value.substring(from: deleteFrom, length: max(0, cursor - deleteFrom))
        value = before + after
        cursor = deleteFrom

        killBuffer.registerKill(deleted, append: true, prepend: true)
        setLastAction(.kill)
    }

    private func killWordForwards() {
        guard cursor < value.count else { return }
        pushUndoSnapshot()

        let textAfterCursor = Array(value.substring(from: cursor, length: value.count - cursor))
        var index = 0

        while index < textAfterCursor.count, isWhitespaceChar(textAfterCursor[index]) {
            index += 1
        }

        if index < textAfterCursor.count {
            let first = textAfterCursor[index]
            if isPunctuationChar(first) {
                while index < textAfterCursor.count, isPunctuationChar(textAfterCursor[index]) {
                    index += 1
                }
            } else {
                while index < textAfterCursor.count,
                      !isWhitespaceChar(textAfterCursor[index]),
                      !isPunctuationChar(textAfterCursor[index]) {
                    index += 1
                }
            }
        }

        let deleteTo = cursor + index
        let before = value.prefixCharacters(cursor)
        let after = value.substring(from: deleteTo, length: value.count - deleteTo)
        let deleted = value.substring(from: cursor, length: max(0, deleteTo - cursor))
        value = before + after

        killBuffer.registerKill(deleted, append: true)
        setLastAction(.kill)
    }

    private func setLastAction(_ action: LastAction?, breakSharedChain: Bool = true) {
        lastAction = action
        if action != .kill && breakSharedChain {
            killBuffer.breakChain()
        }
    }
}
