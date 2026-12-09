import Testing
@testable import MiniTui

private struct TriggerAutocompleteProvider: AutocompleteProvider {
    let triggerCharacters: [String]

    func getSuggestions(lines: [String], cursorLine: Int, cursorCol: Int, signal: CancellationSignal?) -> (items: [AutocompleteItem], prefix: String)? {
        let currentLine = lines.indices.contains(cursorLine) ? lines[cursorLine] : ""
        let cursorIndex = currentLine.index(currentLine.startIndex, offsetBy: min(cursorCol, currentLine.count))
        let beforeCursor = String(currentLine[..<cursorIndex])
        guard let token = beforeCursor.split(whereSeparator: { $0.isWhitespace }).last,
              let first = token.first,
              triggerCharacters.contains(String(first)) else {
            return nil
        }
        return (
            [AutocompleteItem(value: "\(token)-completion", label: "\(token)-completion")],
            String(token)
        )
    }

    func applyCompletion(lines: [String], cursorLine: Int, cursorCol: Int, item: AutocompleteItem, prefix: String) -> (lines: [String], cursorLine: Int, cursorCol: Int) {
        var nextLines = lines
        let currentLine = lines.indices.contains(cursorLine) ? lines[cursorLine] : ""
        let prefixStartOffset = max(0, cursorCol - prefix.count)
        let prefixStart = currentLine.index(currentLine.startIndex, offsetBy: min(prefixStartOffset, currentLine.count))
        let cursorIndex = currentLine.index(currentLine.startIndex, offsetBy: min(cursorCol, currentLine.count))
        let beforePrefix = String(currentLine[..<prefixStart])
        let afterCursor = String(currentLine[cursorIndex...])
        nextLines[cursorLine] = beforePrefix + item.value + afterCursor
        return (nextLines, cursorLine, beforePrefix.count + item.value.count)
    }
}

private final class CountingTriggerAutocompleteProvider: AutocompleteProvider {
    let triggerCharacters: [String]
    private(set) var suggestionCalls = 0

    init(triggerCharacters: [String]) {
        self.triggerCharacters = triggerCharacters
    }

    func getSuggestions(lines: [String], cursorLine: Int, cursorCol: Int, signal: CancellationSignal?) -> (items: [AutocompleteItem], prefix: String)? {
        suggestionCalls += 1
        return TriggerAutocompleteProvider(triggerCharacters: triggerCharacters)
            .getSuggestions(lines: lines, cursorLine: cursorLine, cursorCol: cursorCol, signal: signal)
    }

    func applyCompletion(lines: [String], cursorLine: Int, cursorCol: Int, item: AutocompleteItem, prefix: String) -> (lines: [String], cursorLine: Int, cursorCol: Int) {
        TriggerAutocompleteProvider(triggerCharacters: triggerCharacters)
            .applyCompletion(lines: lines, cursorLine: cursorLine, cursorCol: cursorCol, item: item, prefix: prefix)
    }
}

private func waitForAutocompleteDebounce() async {
    try? await Task.sleep(nanoseconds: 60_000_000)
}

@MainActor
@Test("inserts shifted xterm modifyOtherKeys letters as text")
func editorInsertsShiftedModifyOtherKeysLetters() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.handleInput("\u{001B}[27;2;69~")
    #expect(editor.getText() == "E")
}

@MainActor
@Test("slash command tab completion does not chain into argument completions")
func slashCommandTabCompletionDoesNotChainIntoArguments() {
    let editor = Editor(theme: defaultEditorTheme)
    let provider = CombinedAutocompleteProvider(commands: [
        SlashCommand(
            name: "model",
            description: "Select model",
            getArgumentCompletions: { _ in
                [AutocompleteItem(value: "gpt-4.1", label: "gpt-4.1")]
            }
        ),
    ])
    editor.setAutocompleteProvider(provider)

    editor.handleInput("/")
    editor.handleInput("m")
    editor.handleInput("o")
    editor.handleInput("\t")
    editor.handleInput("\t")

    #expect(editor.getText() == "/model ")
    let rendered = editor.render(width: 80).joined(separator: "\n")
    #expect(!rendered.contains("gpt-4.1"))
}

@MainActor
@Test("does nothing on Up arrow when history is empty")
func historyUpWhenEmpty() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "")
}

@MainActor
@Test("shows most recent history entry on Up arrow when editor is empty")
func historyUpShowsMostRecent() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.addToHistory("first prompt")
    editor.addToHistory("second prompt")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "second prompt")
}

@MainActor
@Test("cycles through history entries on repeated Up arrow")
func historyCyclesUp() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.addToHistory("first")
    editor.addToHistory("second")
    editor.addToHistory("third")

    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "third")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "second")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "first")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "first")
}

@MainActor
@Test("returns to empty editor on Down arrow after browsing history")
func historyDownClears() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.addToHistory("prompt")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "prompt")
    editor.handleInput("\u{001B}[B")
    #expect(editor.getText() == "")
}

@MainActor
@Test("navigates forward through history with Down arrow")
func historyDownNavigates() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.addToHistory("first")
    editor.addToHistory("second")
    editor.addToHistory("third")

    editor.handleInput("\u{001B}[A")
    editor.handleInput("\u{001B}[A")
    editor.handleInput("\u{001B}[A")

    editor.handleInput("\u{001B}[B")
    #expect(editor.getText() == "second")
    editor.handleInput("\u{001B}[B")
    #expect(editor.getText() == "third")
    editor.handleInput("\u{001B}[B")
    #expect(editor.getText() == "")
}

@MainActor
@Test("exits history mode when typing a character")
func historyExitsOnTyping() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.addToHistory("old prompt")
    editor.handleInput("\u{001B}[A")
    editor.handleInput("x")
    #expect(editor.getText() == "old promptx")
}

@MainActor
@Test("exits history mode on setText")
func historyExitsOnSetText() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.addToHistory("first")
    editor.addToHistory("second")
    editor.handleInput("\u{001B}[A")
    editor.setText("")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "second")
}

@MainActor
@Test("does not add empty strings to history")
func historyIgnoresEmpty() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.addToHistory("")
    editor.addToHistory("   ")
    editor.addToHistory("valid")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "valid")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "valid")
}

@MainActor
@Test("does not add consecutive duplicates to history")
func historyNoConsecutiveDuplicates() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.addToHistory("same")
    editor.addToHistory("same")
    editor.addToHistory("same")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "same")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "same")
}

@MainActor
@Test("moves a non-consecutive duplicate to the most recent position")
func historyMovesNonConsecutiveDuplicate() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.addToHistory("first")
    editor.addToHistory("second")
    editor.addToHistory("first")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "first")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "second")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "second")
}

@MainActor
@Test("does not grow when the same prompts are re-added")
func historyDoesNotGrowWhenReadded() {
    let editor = Editor(theme: defaultEditorTheme)
    for prompt in ["p1", "p2", "p3", "p4", "p5"] { editor.addToHistory(prompt) }
    for prompt in ["p1", "p2", "p3"] { editor.addToHistory(prompt) }
    var browsed: [String] = []
    for _ in 0..<6 {
        editor.handleInput("\u{1B}[A")
        browsed.append(editor.getText())
    }
    #expect(browsed == ["p3", "p2", "p1", "p5", "p4", "p4"])
}

@MainActor
@Test("uses cursor movement instead of history when editor has content")
func historyNotWhenContentExists() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.addToHistory("history item")
    editor.setText("line1\nline2")
    editor.handleInput("\u{001B}[A")
    editor.handleInput("X")
    #expect(editor.getText() == "line1X\nline2")
}

@MainActor
@Test("limits history to 100 entries")
func historyLimit() {
    let editor = Editor(theme: defaultEditorTheme)
    for i in 0..<105 {
        editor.addToHistory("prompt \(i)")
    }
    for _ in 0..<100 {
        editor.handleInput("\u{001B}[A")
    }
    #expect(editor.getText() == "prompt 5")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "prompt 5")
}

@MainActor
@Test("allows cursor movement within multi-line history entry with Down")
func historyMultiLineDown() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.addToHistory("line1\nline2\nline3")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "line1\nline2\nline3")
    editor.handleInput("\u{001B}[B")
    #expect(editor.getText() == "")
}

@MainActor
@Test("allows cursor movement within multi-line history entry with Up")
func historyMultiLineUp() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.addToHistory("older entry")
    editor.addToHistory("line1\nline2\nline3")
    editor.handleInput("\u{001B}[A")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "line1\nline2\nline3")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "line1\nline2\nline3")
    editor.handleInput("\u{001B}[A")
    #expect(editor.getText() == "older entry")
}

@MainActor
@Test("navigates from multi-line entry back to newer via Down after cursor movement")
func historyMultiLineDownAfterMove() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.addToHistory("line1\nline2\nline3")
    editor.handleInput("\u{001B}[A")
    editor.handleInput("\u{001B}[A")
    editor.handleInput("\u{001B}[A")
    editor.handleInput("\u{001B}[B")
    #expect(editor.getText() == "line1\nline2\nline3")
    editor.handleInput("\u{001B}[B")
    #expect(editor.getText() == "line1\nline2\nline3")
    editor.handleInput("\u{001B}[B")
    #expect(editor.getText() == "")
}

@MainActor
@Test("Ctrl+] jumps forward to next matching character")
func jumpForwardCharacter() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.setText("hello world")
    editor.handleInput("\u{0001}") // Ctrl+A
    #expect(editor.getCursor().line == 0)
    #expect(editor.getCursor().col == 0)

    editor.handleInput("\u{001D}") // Ctrl+]
    editor.handleInput("o")

    #expect(editor.getCursor().line == 0)
    #expect(editor.getCursor().col == 4)
}

@MainActor
@Test("Ctrl+Alt+] jumps backward to previous matching character")
func jumpBackwardCharacter() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.setText("hello world")
    #expect(editor.getCursor().line == 0)
    #expect(editor.getCursor().col == 11)

    editor.handleInput("\u{001B}\u{001D}") // Ctrl+Alt+]
    editor.handleInput("o")

    #expect(editor.getCursor().line == 0)
    #expect(editor.getCursor().col == 7)
}

@MainActor
@Test("Up on first visual line moves to line start")
func upMovesToLineStart() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.setText("hello world")
    _ = editor.render(width: 5)
    for _ in 0..<9 {
        editor.handleInput("\u{001B}[D")
    }
    #expect(editor.getCursor().col == 2)

    editor.handleInput("\u{001B}[A")
    #expect(editor.getCursor().col == 0)
}

@MainActor
@Test("Down on last visual line moves to line end")
func downMovesToLineEnd() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.setText("hello world")
    _ = editor.render(width: 5)
    editor.handleInput("\u{001B}[D")
    #expect(editor.getCursor().col == 10)

    editor.handleInput("\u{001B}[B")
    #expect(editor.getCursor().col == 11)
}

@MainActor
@Test("returns cursor position")
func returnsCursorPosition() {
    let editor = Editor(theme: defaultEditorTheme)
    #expect(editor.getCursor().line == 0)
    #expect(editor.getCursor().col == 0)
    editor.handleInput("a")
    editor.handleInput("b")
    editor.handleInput("c")
    #expect(editor.getCursor().line == 0)
    #expect(editor.getCursor().col == 3)
    editor.handleInput("\u{001B}[D")
    #expect(editor.getCursor().col == 2)
}

@MainActor
@Test("returns lines as a defensive copy")
func returnsLinesCopy() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.setText("a\nb")
    var lines = editor.getLines()
    #expect(lines == ["a", "b"])
    lines[0] = "mutated"
    #expect(editor.getLines() == ["a", "b"])
}

@MainActor
@Test("inserts mixed ASCII, umlauts, and emojis as literal text")
func insertsUnicode() {
    let editor = Editor(theme: defaultEditorTheme)
    for char in ["H", "e", "l", "l", "o", " ", "ä", "ö", "ü", " ", "😀"] {
        editor.handleInput(char)
    }
    #expect(editor.getText() == "Hello äöü 😀")
}

@MainActor
@Test("backslash then Enter submits when Enter is the submit key")
func backslashEnterSubmits() {
    let editor = Editor(theme: defaultEditorTheme)
    var submitted: String? = nil
    editor.onSubmit = { submitted = $0 }
    editor.handleInput("\\")
    editor.handleInput("\r")
    #expect(submitted == "\\")
    #expect(editor.getText() == "")
}

@MainActor
@Test("inserts a literal backslash when not followed by Enter")
func shiftEnterBackslashLiteral() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.handleInput("\\")
    editor.handleInput("x")
    #expect(editor.getText() == "\\x")
}

@MainActor
@Suite("Shifted delete bindings", .serialized)
struct ShiftedDeleteBindingTests {
    @Test("deletes with Shift+Backspace and Shift+Delete")
    func defaultsDeleteInEditor() {
        let editor = Editor(theme: defaultEditorTheme)
        editor.setText("abcdef")
        editor.handleInput("\u{1B}[27;2;127~")
        editor.handleInput("\u{1B}[127;2u")
        #expect(editor.getText() == "abcd")
        editor.handleInput("\u{1B}[H")
        editor.handleInput("\u{1B}[3;2~")
        #expect(editor.getText() == "bcd")

        let bindings = TUIKeybindingsManager()
        let backward = ["backspace", "shift+backspace"]
        let forward = ["delete", "shift+delete", "ctrl+d"]
        #expect(bindings.getKeys(TUIKeybinding.editorDeleteCharBackward) == backward)
        #expect(bindings.getKeys(TUIKeybinding.editorDeleteCharForward) == forward)
        #expect(DEFAULT_EDITOR_KEYBINDINGS[.deleteCharBackward] == backward)
        #expect(DEFAULT_EDITOR_KEYBINDINGS[.deleteCharForward] == forward)
    }

    @Test("Input and Editor honor delete bindings that omit Shift")
    func overridesRemoveShiftedDelete() {
        let previous = getKeybindings()
        defer { setKeybindings(previous) }
        setKeybindings(TUIKeybindingsManager(userBindings: [
            TUIKeybinding.editorDeleteCharBackward: ["backspace"],
            TUIKeybinding.editorDeleteCharForward: ["delete"],
        ]))

        let editor = Editor(theme: defaultEditorTheme)
        editor.setText("abcdef")
        let input = Input()
        input.setValue("abcdef")
        for key in ["\u{1B}[27;2;127~", "\u{1B}[127;2u", "\u{1B}[H", "\u{1B}[3;2~"] {
            editor.handleInput(key)
            input.handleInput(key)
        }
        #expect(editor.getText() == "abcdef")
        #expect(input.getValue() == "abcdef")
        for key in ["\u{1B}[3~", "\u{1B}[F", "\u{7F}"] {
            editor.handleInput(key)
            input.handleInput(key)
        }
        #expect(editor.getText() == "bcde")
        #expect(input.getValue() == "bcde")
    }
}

@MainActor
@Test("deletes single-code-unit unicode characters with Backspace")
func deletesUmlauts() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.handleInput("ä")
    editor.handleInput("ö")
    editor.handleInput("ü")
    editor.handleInput("\u{007F}")
    #expect(editor.getText() == "äö")
}

@MainActor
@Test("deletes multi-code-unit emojis with single Backspace")
func deletesEmoji() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.handleInput("😀")
    editor.handleInput("👍")
    editor.handleInput("\u{007F}")
    #expect(editor.getText() == "😀")
}

@MainActor
@Test("inserts characters at the correct position after cursor movement over umlauts")
func insertsAfterCursorMoveUmlaut() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.handleInput("ä")
    editor.handleInput("ö")
    editor.handleInput("ü")
    editor.handleInput("\u{001B}[D")
    editor.handleInput("\u{001B}[D")
    editor.handleInput("x")
    #expect(editor.getText() == "äxöü")
}

@MainActor
@Test("moves cursor across multi-code-unit emojis with single arrow key")
func cursorMovesOverEmoji() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.handleInput("😀")
    editor.handleInput("👍")
    editor.handleInput("🎉")
    editor.handleInput("\u{001B}[D")
    editor.handleInput("\u{001B}[D")
    editor.handleInput("x")
    #expect(editor.getText() == "😀x👍🎉")
}

@MainActor
@Test("preserves umlauts across line breaks")
func preservesUmlautsAcrossLines() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.handleInput("ä")
    editor.handleInput("ö")
    editor.handleInput("ü")
    editor.handleInput("\n")
    editor.handleInput("Ä")
    editor.handleInput("Ö")
    editor.handleInput("Ü")
    #expect(editor.getText() == "äöü\nÄÖÜ")
}

@MainActor
@Test("replaces the entire document with unicode text via setText")
func setTextUnicode() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.setText("Hällö Wörld! 😀 äöüÄÖÜß")
    #expect(editor.getText() == "Hällö Wörld! 😀 äöüÄÖÜß")
}

@MainActor
@Test("moves cursor to document start on Ctrl+A and inserts at the beginning")
func ctrlAInsertsAtStart() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.handleInput("a")
    editor.handleInput("b")
    editor.handleInput("\u{0001}")
    editor.handleInput("x")
    #expect(editor.getText() == "xab")
}

@MainActor
@Test("deletes words correctly with Ctrl+W and Alt+Backspace")
func deletesWords() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.setText("foo bar baz")
    editor.handleInput("\u{0017}")
    #expect(editor.getText() == "foo bar ")

    editor.setText("foo bar   ")
    editor.handleInput("\u{0017}")
    #expect(editor.getText() == "foo ")

    editor.setText("foo bar...")
    editor.handleInput("\u{0017}")
    #expect(editor.getText() == "foo bar")

    editor.setText("line one\nline two")
    editor.handleInput("\u{0017}")
    #expect(editor.getText() == "line one\nline ")

    editor.setText("line one\n")
    editor.handleInput("\u{0017}")
    #expect(editor.getText() == "line one")

    editor.setText("foo 😀😀 bar")
    editor.handleInput("\u{0017}")
    #expect(editor.getText() == "foo 😀😀 ")
    editor.handleInput("\u{0017}")
    #expect(editor.getText() == "foo ")

    editor.setText("foo bar")
    editor.handleInput("\u{001B}\u{007F}")
    #expect(editor.getText() == "foo ")
}

@MainActor
@Test("navigates words correctly with Ctrl+Left/Right")
func navigatesWords() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.setText("foo bar... baz")

    editor.handleInput("\u{001B}[1;5D")
    #expect(editor.getCursor().col == 11)
    editor.handleInput("\u{001B}[1;5D")
    #expect(editor.getCursor().col == 7)
    editor.handleInput("\u{001B}[1;5D")
    #expect(editor.getCursor().col == 4)

    editor.handleInput("\u{001B}[1;5C")
    #expect(editor.getCursor().col == 7)
    editor.handleInput("\u{001B}[1;5C")
    #expect(editor.getCursor().col == 10)
    editor.handleInput("\u{001B}[1;5C")
    #expect(editor.getCursor().col == 14)

    editor.setText("   foo bar")
    editor.handleInput("\u{0001}")
    editor.handleInput("\u{001B}[1;5C")
    #expect(editor.getCursor().col == 6)
}

@MainActor
@Test("wraps lines correctly when text contains wide emojis")
func wrapsWideEmoji() {
    let editor = Editor(theme: defaultEditorTheme)
    let width = 20
    editor.setText("Hello ✅ World")
    let lines = editor.render(width: width)
    for line in lines.dropFirst().dropLast() {
        #expect(visibleWidth(line) == width)
    }
}

@MainActor
@Test("editor horizontal padding is configurable and non-negative")
func editorHorizontalPaddingConfigurable() {
    let editor = Editor(theme: defaultEditorTheme, options: EditorOptions(paddingX: 2))
    #expect(editor.getPaddingX() == 2)

    editor.setPaddingX(-4)
    #expect(editor.getPaddingX() == 0)

    editor.setPaddingX(3)
    #expect(editor.getPaddingX() == 3)
}

@MainActor
@Test("renders editor content with horizontal padding")
func rendersEditorContentWithHorizontalPadding() {
    let editor = Editor(theme: defaultEditorTheme, options: EditorOptions(paddingX: 2))
    editor.setText("abc")

    let lines = editor.render(width: 12)
    #expect(visibleWidth(lines[1]) == 12)

    let stripped = stripVTControlCharacters(lines[1])
    #expect(stripped.hasPrefix("  abc"))
}

@MainActor
@Test("wraps editor text using padded content width")
func wrapsEditorTextUsingPaddedContentWidth() {
    let editor = Editor(theme: defaultEditorTheme, options: EditorOptions(paddingX: 2))
    editor.setText("abcdefg")

    let lines = editor.render(width: 10)
    let contentLines = Array(lines.dropFirst().dropLast())

    #expect(contentLines.count == 2)
    #expect(contentLines.allSatisfy { visibleWidth($0) == 10 })
    #expect(stripVTControlCharacters(contentLines[0]).hasPrefix("  abcdef"))
    #expect(stripVTControlCharacters(contentLines[1]).hasPrefix("  g"))
}

@MainActor
@Test("renders autocomplete list inside editor padding")
func rendersAutocompleteInsideEditorPadding() {
    let editor = Editor(theme: defaultEditorTheme, options: EditorOptions(paddingX: 2, autocompleteMaxVisible: 3))
    editor.setAutocompleteProvider(CombinedAutocompleteProvider(commands: [
        SlashCommand(name: "help", description: "Show help"),
        SlashCommand(name: "history", description: "Show history"),
    ]))

    editor.handleInput("/")

    let lines = editor.render(width: 30)
    let autocompleteLine = lines.first { stripVTControlCharacters($0).contains("help") }

    #expect(autocompleteLine != nil)
    if let autocompleteLine {
        #expect(visibleWidth(autocompleteLine) == 30)
        #expect(stripVTControlCharacters(autocompleteLine).hasPrefix("  "))
    }
}

@MainActor
@Test("custom autocomplete trigger characters open suggestions at token boundary")
func customAutocompleteTriggerCharactersOpenSuggestions() async {
    let editor = Editor(theme: defaultEditorTheme)
    let provider = CountingTriggerAutocompleteProvider(triggerCharacters: ["!"])
    editor.setAutocompleteProvider(provider)

    editor.handleInput("!")

    #expect(provider.suggestionCalls == 0)
    #expect(!editor.isShowingAutocomplete())

    await waitForAutocompleteDebounce()

    #expect(provider.suggestionCalls == 1)
    #expect(editor.isShowingAutocomplete())
    let rendered = editor.render(width: 40).joined(separator: "\n")
    #expect(stripVTControlCharacters(rendered).contains("!-completion"))
}

@MainActor
@Test("custom autocomplete trigger characters do not fire inside words")
func customAutocompleteTriggerCharactersDoNotFireInsideWords() async {
    let editor = Editor(theme: defaultEditorTheme)
    let provider = CountingTriggerAutocompleteProvider(triggerCharacters: ["!"])
    editor.setAutocompleteProvider(provider)

    editor.handleInput("a")
    editor.handleInput("!")

    await waitForAutocompleteDebounce()

    #expect(provider.suggestionCalls == 0)
    #expect(!editor.isShowingAutocomplete())
}

@MainActor
@Test("custom autocomplete trigger context updates while typing token")
func customAutocompleteTriggerContextUpdatesWhileTypingToken() async {
    let editor = Editor(theme: defaultEditorTheme)
    let provider = CountingTriggerAutocompleteProvider(triggerCharacters: ["!"])
    editor.setAutocompleteProvider(provider)

    editor.handleInput("!")
    editor.handleInput("a")

    #expect(provider.suggestionCalls == 0)

    await waitForAutocompleteDebounce()

    #expect(provider.suggestionCalls == 1)
    #expect(editor.isShowingAutocomplete())
    let rendered = editor.render(width: 40).joined(separator: "\n")
    #expect(stripVTControlCharacters(rendered).contains("!a-completion"))
}

@MainActor
@Test("wraps long text with emojis at correct positions")
func wrapsLongEmoji() {
    let editor = Editor(theme: defaultEditorTheme)
    let width = 10
    editor.setText("✅✅✅✅✅✅")
    let lines = editor.render(width: width)
    for line in lines.dropFirst().dropLast() {
        #expect(visibleWidth(line) == width)
    }
}

@MainActor
@Test("wraps CJK characters correctly")
func wrapsCjk() {
    let editor = Editor(theme: defaultEditorTheme)
    let width = 10
    editor.setText("日本語テスト")
    let lines = editor.render(width: width)
    for line in lines.dropFirst().dropLast() {
        #expect(visibleWidth(line) == width)
    }
    // Upstream fake cursor APC markers require full terminal sequence stripping.
    let contentLines = lines.dropFirst().dropLast().map { stripTerminalSequences($0).trimmingCharacters(in: .whitespaces) }
    #expect(contentLines.count == 2)
    #expect(contentLines[0] == "日本語テ")
    #expect(contentLines[1] == "スト")
}

@MainActor
@Test("handles mixed ASCII and wide characters in wrapping")
func wrapsMixedWidth() {
    let editor = Editor(theme: defaultEditorTheme)
    let width = 15
    editor.setText("Test ✅ OK 日本")
    let lines = editor.render(width: width)
    let contentLines = Array(lines.dropFirst().dropLast())
    #expect(contentLines.count == 2)
    #expect(contentLines.allSatisfy { visibleWidth($0) == width })
}

@MainActor
@Test("renders cursor correctly on wide characters")
func rendersCursorOnWideChars() {
    let editor = Editor(theme: defaultEditorTheme)
    let width = 20
    editor.setText("A✅B")
    let lines = editor.render(width: width)
    let contentLine = lines[1]
    // Upstream direct Editor output now contains a fake cursor APC marker.
    #expect(contentLine.contains("\u{1b}_pi:fc\u{07}"))
    #expect(visibleWidth(contentLine) == width)
}

@MainActor
@Test("does not exceed terminal width with emoji at wrap boundary")
func emojiWrapBoundary() {
    let editor = Editor(theme: defaultEditorTheme)
    let width = 11
    editor.setText("0123456789✅")
    let lines = editor.render(width: width)
    for line in lines.dropFirst().dropLast() {
        #expect(visibleWidth(line) <= width)
    }
}

@MainActor
@Test("wraps at word boundaries without leading whitespace")
func wrapsAtWordBoundaries() {
    let editor = Editor(theme: defaultEditorTheme)
    let width = 20
    editor.setText("Word1 Word2 Word3 Word4 Word5 Word6")
    let lines = editor.render(width: width)

    for line in lines.dropFirst().dropLast() {
        // Upstream fake cursor APC markers require full terminal sequence stripping.
        let stripped = stripTerminalSequences(line).trimmingTrailingWhitespace()
        if stripped.isEmpty { continue }
        #expect(!stripped.first!.isWhitespace)
    }
}

@MainActor
@Test("breaks long words at character level")
func breaksLongWords() {
    let editor = Editor(theme: defaultEditorTheme)
    let width = 30
    editor.setText("Check https://example.com/very/long/path/that/exceeds/width here")
    let lines = editor.render(width: width)
    for line in lines.dropFirst().dropLast() {
        #expect(visibleWidth(line) == width)
    }
}

@MainActor
@Test("preserves multiple spaces within a line")
func preservesMultipleSpaces() {
    let editor = Editor(theme: defaultEditorTheme)
    let width = 50
    editor.setText("Word1   Word2    Word3")
    let lines = editor.render(width: width)
    let contentLine = stripVTControlCharacters(lines[1]).trimmingCharacters(in: .whitespaces)
    #expect(contentLine.contains("Word1   Word2"))
}

@MainActor
@Test("undo restores the last typed word")
func undoRestoresWord() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.handleInput("h")
    editor.handleInput("i")
    editor.handleInput("!")
    editor.handleInput("\u{001F}") // Ctrl+-
    #expect(editor.getText() == "")
}

@MainActor
@Test("yank-pop cycles through the kill ring")
func yankPopCyclesKillRing() {
    KillBuffer.shared.breakChain()
    let editor = Editor(theme: defaultEditorTheme)
    editor.setText("one two three")
    editor.handleInput("\u{0017}") // Ctrl+W kills "three"
    editor.handleInput("x") // Break kill chain
    editor.handleInput("\u{0017}") // Ctrl+W kills "x"
    editor.handleInput("\u{0019}") // Ctrl+Y yanks "x"
    #expect(editor.getText() == "one two x")
    editor.handleInput("\u{001B}y") // Alt+Y yank-pop -> "three"
    #expect(editor.getText() == "one two three")
}

@MainActor
@Test("Ctrl+U participates in kill ring for yank-pop")
func ctrlUKillYankPopCyclesKillRing() {
    KillBuffer.shared.breakChain()
    let editor = Editor(theme: defaultEditorTheme)
    editor.setText("one two three")
    editor.handleInput("\u{0015}") // Ctrl+U kills "one two three"
    editor.handleInput("x") // Break kill chain
    editor.handleInput("\u{0015}") // Ctrl+U kills "x"
    editor.handleInput("\u{0019}") // Ctrl+Y yanks "x"
    #expect(editor.getText() == "x")
    editor.handleInput("\u{001B}y") // Alt+Y yank-pop -> "one two three"
    #expect(editor.getText() == "one two three")
}

@MainActor
@Test("page up/down moves cursor by a page")
func pageScrollMovesCursor() {
    let editor = Editor(theme: defaultEditorTheme)
    let lines = (1...10).map { "line\($0)" }.joined(separator: "\n")
    editor.setText(lines)
    for _ in 0..<9 {
        editor.handleInput("\u{001B}[A")
    }
    editor.handleInput("\u{001B}[6~") // Page Down
    #expect(editor.getCursor().line == 5)
    editor.handleInput("\u{001B}[5~") // Page Up
    #expect(editor.getCursor().line == 0)
}

@MainActor
@Test("Alt+D deletes the next word")
func deleteWordForward() {
    let editor = Editor(theme: defaultEditorTheme)
    editor.setText("one two")
    editor.handleInput("\u{0001}") // Ctrl+A
    editor.handleInput("\u{001B}d") // Alt+D
    #expect(editor.getText() == " two")
}

@Suite("Sticky column")
struct StickyColumnTests {
    @MainActor
    @Test("preserves target column when moving up through a shorter line")
    func stickyColumnUp() {
        let editor = Editor(theme: defaultEditorTheme)
        editor.setText("2222222222x222\n\n1111111111_111111111111")

        #expect(editor.getCursor().line == 2)
        #expect(editor.getCursor().col == 23)
        editor.handleInput("\u{0001}") // Ctrl+A
        for _ in 0..<10 { editor.handleInput("\u{001B}[C") }
        #expect(editor.getCursor().line == 2)
        #expect(editor.getCursor().col == 10)

        editor.handleInput("\u{001B}[A")
        #expect(editor.getCursor().line == 1)
        #expect(editor.getCursor().col == 0)

        editor.handleInput("\u{001B}[A")
        #expect(editor.getCursor().line == 0)
        #expect(editor.getCursor().col == 10)
    }

    @MainActor
    @Test("preserves target column when moving down through a shorter line")
    func stickyColumnDown() {
        let editor = Editor(theme: defaultEditorTheme)
        editor.setText("1111111111_111\n\n2222222222x222222222222")

        editor.handleInput("\u{001B}[A")
        editor.handleInput("\u{001B}[A")
        editor.handleInput("\u{0001}")
        for _ in 0..<10 { editor.handleInput("\u{001B}[C") }
        #expect(editor.getCursor().line == 0)
        #expect(editor.getCursor().col == 10)

        editor.handleInput("\u{001B}[B")
        #expect(editor.getCursor().line == 1)
        #expect(editor.getCursor().col == 0)

        editor.handleInput("\u{001B}[B")
        #expect(editor.getCursor().line == 2)
        #expect(editor.getCursor().col == 10)
    }

    @MainActor
    @Test("resets sticky column on horizontal movement")
    func stickyColumnResetsOnHorizontalMove() {
        let editor = Editor(theme: defaultEditorTheme)
        editor.setText("1234567890\n\n1234567890")
        editor.handleInput("\u{0001}")
        for _ in 0..<5 { editor.handleInput("\u{001B}[C") }
        editor.handleInput("\u{001B}[A")
        editor.handleInput("\u{001B}[A")
        #expect(editor.getCursor().line == 0)
        #expect(editor.getCursor().col == 5)

        editor.handleInput("\u{001B}[D")
        #expect(editor.getCursor().col == 4)

        editor.handleInput("\u{001B}[B")
        editor.handleInput("\u{001B}[B")
        #expect(editor.getCursor().line == 2)
        #expect(editor.getCursor().col == 4)
    }

    @MainActor
    @Test("resets sticky column on typing and backspace")
    func stickyColumnResetsOnEdit() {
        let editor = Editor(theme: defaultEditorTheme)
        editor.setText("1234567890\n\n1234567890")
        editor.handleInput("\u{0001}")
        for _ in 0..<8 { editor.handleInput("\u{001B}[C") }
        editor.handleInput("\u{001B}[A")
        editor.handleInput("\u{001B}[A")
        #expect(editor.getCursor().line == 0)
        #expect(editor.getCursor().col == 8)

        editor.handleInput("X")
        #expect(editor.getCursor().col == 9)

        editor.handleInput("\u{001B}[B")
        editor.handleInput("\u{001B}[B")
        #expect(editor.getCursor().line == 2)
        #expect(editor.getCursor().col == 9)

        editor.handleInput("\u{001B}[A")
        editor.handleInput("\u{001B}[A")
        editor.handleInput("\u{007F}")
        #expect(editor.getCursor().line == 0)
        #expect(editor.getCursor().col == 8)
    }

    @MainActor
    @Test("resets sticky column on Ctrl+A and Ctrl+E")
    func stickyColumnResetsOnLineMoves() {
        let editor = Editor(theme: defaultEditorTheme)
        editor.setText("12345\n\n1234567890")
        editor.handleInput("\u{0001}")
        for _ in 0..<3 { editor.handleInput("\u{001B}[C") }
        editor.handleInput("\u{001B}[A")
        editor.handleInput("\u{001B}[A")
        #expect(editor.getCursor().line == 0)
        #expect(editor.getCursor().col == 3)

        editor.handleInput("\u{0005}")
        #expect(editor.getCursor().col == 5)

        editor.handleInput("\u{001B}[B")
        editor.handleInput("\u{001B}[B")
        #expect(editor.getCursor().line == 2)
        #expect(editor.getCursor().col == 5)
    }

    @MainActor
    @Test("resets sticky column on word movement and undo")
    func stickyColumnResetsOnWordMoveAndUndo() {
        let editor = Editor(theme: defaultEditorTheme)
        editor.setText("hello world\n\nhello world")
        editor.handleInput("\u{001B}[A")
        editor.handleInput("\u{001B}[A")
        editor.handleInput("\u{0001}")
        for _ in 0..<11 { editor.handleInput("\u{001B}[C") }
        #expect(editor.getCursor().line == 0)
        #expect(editor.getCursor().col == 11)

        editor.handleInput("\u{001B}[1;5D")
        #expect(editor.getCursor().col == 6)

        editor.handleInput("\u{001B}[B")
        editor.handleInput("\u{001B}[B")
        #expect(editor.getCursor().line == 2)
        #expect(editor.getCursor().col == 6)

        editor.handleInput("X")
        editor.handleInput("\u{001B}[45;5u")
        #expect(editor.getText() == "hello world\n\nhello world")
    }

    @MainActor
    @Test("handles setText resetting sticky column")
    func stickyColumnResetsOnSetText() {
        let editor = Editor(theme: defaultEditorTheme)
        editor.setText("1234567890\n\n1234567890")
        editor.handleInput("\u{0001}")
        for _ in 0..<8 { editor.handleInput("\u{001B}[C") }
        editor.handleInput("\u{001B}[A")

        editor.setText("abcdefghij\n\nabcdefghij")
        #expect(editor.getCursor().line == 2)
        #expect(editor.getCursor().col == 10)
        editor.handleInput("\u{001B}[A")
        editor.handleInput("\u{001B}[A")
        #expect(editor.getCursor().line == 0)
        #expect(editor.getCursor().col == 10)
    }

    @MainActor
    @Test("sets preferred column when pressing right at end of prompt")
    func stickyColumnRightAtEnd() {
        let editor = Editor(theme: defaultEditorTheme)
        editor.setText("111111111x1111111111\n\n333333333_")

        editor.handleInput("\u{001B}[A")
        editor.handleInput("\u{001B}[A")
        editor.handleInput("\u{0005}")
        #expect(editor.getCursor().line == 0)
        #expect(editor.getCursor().col == 20)

        editor.handleInput("\u{001B}[B")
        editor.handleInput("\u{001B}[B")
        #expect(editor.getCursor().line == 2)
        #expect(editor.getCursor().col == 10)

        editor.handleInput("\u{001B}[C")
        #expect(editor.getCursor().col == 10)

        editor.handleInput("\u{001B}[A")
        editor.handleInput("\u{001B}[A")
        #expect(editor.getCursor().line == 0)
        #expect(editor.getCursor().col == 10)
    }

    @MainActor
    @Test("moves correctly through wrapped visual lines")
    func stickyColumnWrappedLines() {
        let editor = Editor(theme: defaultEditorTheme)
        editor.setText("short\n123456789012345678901234567890")
        _ = editor.render(width: 15)

        #expect(editor.getCursor().line == 1)
        #expect(editor.getCursor().col == 30)

        editor.handleInput("\u{001B}[A")
        editor.handleInput("\u{001B}[A")
        editor.handleInput("\u{001B}[A")
        #expect(editor.getCursor().line == 0)
    }
}

// MARK: - Paste marker tests

@MainActor
@Test("deleting a paste marker removes stale paste state and renumbers later markers")
func deletingPasteMarkerCompactsPasteState() {
    let editor = Editor(theme: defaultEditorTheme)
    let firstPaste = (1...11).map { "first \($0)" }.joined(separator: "\n")
    let secondPaste = (1...11).map { "second \($0)" }.joined(separator: "\n")
    let thirdPaste = (1...11).map { "third \($0)" }.joined(separator: "\n")

    editor.handleInput("\u{001B}[200~\(firstPaste)\u{001B}[201~")
    editor.handleInput(" ")
    editor.handleInput("\u{001B}[200~\(secondPaste)\u{001B}[201~")

    editor.handleInput("\u{0001}") // Ctrl+A, immediately before the first marker.
    editor.handleInput("\u{001B}[3~") // Forward delete removes that marker atomically.

    #expect(editor.getText().contains("[paste #1 +11 lines]"))
    #expect(!editor.getExpandedText().contains("first 1"))
    #expect(editor.getExpandedText().contains("second 1"))

    editor.handleInput("\u{001B}[200~\(thirdPaste)\u{001B}[201~")
    #expect(editor.getText().contains("[paste #2 +11 lines]"))
}

@MainActor
@Test("undo after paste marker deletion restores paste state")
func undoPasteMarkerDeletionRestoresPasteState() {
    let editor = Editor(theme: defaultEditorTheme)
    let pasted = (1...11).map { "line \($0)" }.joined(separator: "\n")

    editor.handleInput("\u{001B}[200~\(pasted)\u{001B}[201~")
    editor.handleInput("\u{007F}")
    editor.handleInput("\u{001F}")

    #expect(editor.getExpandedText() == pasted)
}

@MainActor
@Test("setText clears paste-marker accounting")
func setTextClearsPasteMarkerState() {
    let editor = Editor(theme: defaultEditorTheme)
    let pasted = (1...11).map { "line \($0)" }.joined(separator: "\n")

    editor.handleInput("\u{001B}[200~\(pasted)\u{001B}[201~")
    editor.setText("")
    editor.handleInput("\u{001B}[200~\(pasted)\u{001B}[201~")

    #expect(editor.getText().contains("[paste #1 +11 lines]"))
    #expect(editor.getExpandedText() == pasted)
}

@Test("segmentWithMarkers returns atomic segments for valid paste markers")
func segmentWithMarkersAtomicMarkers() {
    let text = "before [paste #1 +5 lines] after"
    let segments = segmentWithMarkers(text, validPasteIds: [1])

    let atomicSegments = segments.filter { $0.isAtomicMarker }
    #expect(atomicSegments.count == 1)
    #expect(atomicSegments.first?.text == "[paste #1 +5 lines]")
}

@Test("segmentWithMarkers treats invalid paste IDs as normal graphemes")
func segmentWithMarkersInvalidIds() {
    let text = "[paste #99 +5 lines]"
    let segments = segmentWithMarkers(text, validPasteIds: [1])

    let atomicSegments = segments.filter { $0.isAtomicMarker }
    #expect(atomicSegments.isEmpty)
    // All characters should be individual grapheme segments
    #expect(segments.count == text.count)
}

@Test("segmentWithMarkers handles multiple markers in same line")
func segmentWithMarkersMultipleMarkers() {
    let text = "[paste #1 +3 lines] text [paste #2 10 chars]"
    let segments = segmentWithMarkers(text, validPasteIds: [1, 2])

    let atomicSegments = segments.filter { $0.isAtomicMarker }
    #expect(atomicSegments.count == 2)
    #expect(atomicSegments[0].text == "[paste #1 +3 lines]")
    #expect(atomicSegments[1].text == "[paste #2 10 chars]")
}

@Test("segmentWithMarkers with no valid IDs returns all graphemes")
func segmentWithMarkersNoIds() {
    let text = "hello"
    let segments = segmentWithMarkers(text, validPasteIds: [])
    #expect(segments.count == 5)
    #expect(segments.allSatisfy { !$0.isAtomicMarker })
}

@MainActor
@Test("getExpandedText replaces paste markers with stored content")
func expandPasteMarkersReplacesContent() {
    let editor = Editor(theme: defaultEditorTheme)
    // Simulate a large paste (>10 lines) to trigger marker creation
    let longText = (1...15).map { "line \($0)" }.joined(separator: "\n")
    // Use bracket paste mode to trigger handlePaste
    editor.handleInput("\u{001B}[200~\(longText)\u{001B}[201~")

    let rawText = editor.getText()
    let expandedText = editor.getExpandedText()

    // Raw text should contain a paste marker
    #expect(rawText.contains("[paste #"))
    // Expanded text should contain the actual content
    #expect(expandedText.contains("line 1"))
    #expect(expandedText.contains("line 15"))
    #expect(!expandedText.contains("[paste #"))
}
