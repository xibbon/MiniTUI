import Foundation
import Testing
@testable import MiniTui

/// Regression tests for the findings of the review of commit e47cb2d.
@MainActor
@Suite("Review e47cb2d fixes")
struct ReviewE47cb2dTests {
    @Test("Input yank, yank-pop and paste keep the value on one line")
    func inputSingleLineText() {
        let buffer = KillBuffer()
        buffer.registerKill("a\nb", append: false)
        buffer.breakChain()
        buffer.registerKill("\u{1b}[31mred\tx\u{85}", append: false)
        let input = Input(killBuffer: buffer)

        input.handleInput("\u{19}") // Ctrl+Y
        #expect(input.getValue() == "[31mred    x")
        input.handleInput("\u{1b}y") // Alt+Y
        #expect(input.getValue() == "ab")

        let pasted = Input(killBuffer: KillBuffer())
        pasted.handleInput("\u{1b}[200~one\r\ntwo\u{7}\u{1b}[2J\u{9b}\u{1b}[201~")
        #expect(pasted.getValue() == "onetwo[2J")
        #expect(pasted.render(width: 40).allSatisfy { !$0.contains("\n") })
    }

    @Test("Ctrl+Z bound to undo undoes in Input and Editor and does not suspend")
    func ctrlZUndo() {
        let previous = getKeybindings()
        defer { setKeybindings(previous) }
        setKeybindings(TUIKeybindingsManager(userBindings: [TUIKeybinding.editorUndo: [Key.ctrl("z")]]))
        let kb = getKeybindings()
        #expect(!isSuspendKey("\u{1a}", keybindings: kb))
        #expect(isSuspendKey("\u{1a}", keybindings: TUIKeybindingsManager()))
        guard !isSuspendKey("\u{1a}", keybindings: kb) else { return }

        let input = Input(killBuffer: KillBuffer())
        input.handleInput("a")
        input.handleInput(" ")
        input.handleInput("b")
        input.handleInput("\u{1a}")
        #expect(input.getValue() == "a")

        let editor = Editor(theme: defaultEditorTheme)
        editor.handleInput("a")
        editor.handleInput(" ")
        editor.handleInput("b")
        editor.handleInput("\u{1a}")
        #expect(editor.getText() == "a")
    }

    @Test("Input.setValue does not break the kill chain of another component")
    func setValueKeepsSharedChain() {
        let buffer = KillBuffer()
        let input = Input(killBuffer: buffer)
        buffer.registerKill("one ", append: true)
        input.setValue("x")
        buffer.registerKill("two", append: true)
        #expect(buffer.yank() == "one two")
        #expect(!buffer.hasMultipleEntries())
    }

    @Test("Input.setValue after an Input kill starts a new kill entry")
    func setValueBreaksOwnChain() {
        let buffer = KillBuffer()
        let input = Input(killBuffer: buffer)
        input.setValue("hello")
        input.handleInput("\u{15}") // Ctrl+U
        input.setValue("world")
        input.handleInput("\u{15}")
        #expect(buffer.yank() == "world")
        #expect(buffer.hasMultipleEntries())
    }

    @Test("Kitty decoding: Shift without a shifted key, and key release")
    func kittyPrintable() {
        #expect(decodePrintableKey("\u{1b}[97;2u") == "A")
        #expect(decodePrintableKey("\u{1b}[97:65;2u") == "A")
        #expect(decodePrintableKey("\u{1b}[32;2u") == " ")
        #expect(decodePrintableKey("\u{1b}[49;2u") == nil)
        #expect(decodePrintableKey("\u{1b}[49:33;2u") == "!")
        #expect(decodePrintableKey("\u{1b}[97;1:3u") == nil)
        #expect(decodePrintableKey("\u{1b}[97;1:2u") == "a")
        #expect(decodePrintableKey("\u{1b}[97;1:1u") == "a")
    }

    @Test("SettingsList search ignores Shift+Space")
    func settingsListShiftSpace() {
        var items = [SettingItem(id: "theme", label: "Theme", currentValue: "dark")]
        items.append(SettingItem(id: "other", label: "Other", currentValue: "x"))
        let list = SettingsList(items: items, maxVisible: 5, theme: SettingsListTheme(label: { text, _ in text }, value: { text, _ in text },
                                description: { $0 }, cursor: "> ", hint: { $0 }),
                                onChange: { _, _ in }, onCancel: {}, options: SettingsListOptions(enableSearch: true))
        list.handleInput("t")
        let before = list.render(width: 40)
        for sequence in ["\u{1b}[32;2u", "\u{1b}[27;2;32~"] {
            list.handleInput(sequence)
            #expect(list.render(width: 40) == before)
        }
    }

    @Test("A screen session with a non-screen TERM gets no images and no inherited true color")
    func screenSessionCapabilities() {
        let env = ["STY": "1234.pts-0", "TERM": "xterm-256color", "KITTY_WINDOW_ID": "1"]
        let caps = detectCapabilities(environment: env)
        #expect(caps.images == nil)
        #expect(!caps.trueColor)
        #expect(detectCapabilities(environment: env.merging(["COLORTERM": "truecolor"]) { _, new in new }).trueColor)
    }

    @Test("An empty TMUX is not a multiplexer for mouse motion")
    func emptyTmux() {
        #expect(AltScreenMouseMotion.resolved(.auto, environment: ["TMUX": "", "TERM": "xterm-256color"]) == .all)
        #expect(AltScreenMouseMotion.resolved(.auto, environment: ["TMUX": "/tmp/tmux"]) == .button)
    }

    @Test("Directory suggestions keep their full name when fd prints no trailing slash")
    func directoryWithoutSlash() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("review-e47cb2d-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("src"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fd = root.appendingPathComponent("fd")
        try "#!/bin/sh\nprintf '%s\\n' src\n".write(to: fd, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fd.path)
        let provider = CombinedAutocompleteProvider(basePath: root.path, fdPath: fd.path)
        let items = provider.getSuggestions(lines: ["@sr"], cursorLine: 0, cursorCol: 3)?.items ?? []
        #expect(items.map(\.value) == ["@src/"])
        #expect(items.map(\.label) == ["src/"])
    }

    @Test("Display math in a blockquote or list uses the width of that block")
    func mathPerBlockWidth() {
        let math = #"$$\frac{a+b+c+d+e+f+g}{x}$$"#
        for (source, prefix) in [("> " + math, "│ "), ("- item\n\n  " + math, "  ")] {
            let markdown = Markdown(source, paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme,
                                    options: MarkdownOptions(renderLatex: true))
            let wide = markdown.render(width: 20).map { stripAnsiCodes($0).trimmingTrailingWhitespace() }
            #expect(wide.contains(prefix + "a+b+c+d+e+f+g"), "\(source)")
            // At width 14 the 13-column layout fits the whole width but not the block.
            let narrow = markdown.render(width: 14).map { stripAnsiCodes($0).trimmingTrailingWhitespace() }
            #expect(narrow.contains { $0.hasPrefix(prefix + "$$") }, "\(source): \(narrow)")
            #expect(!narrow.contains { $0.contains("─") }, "\(source): \(narrow)")
        }
    }

    @Test("Wide display math inside paragraph text shows the raw source, not a placeholder")
    func mathInParagraphText() {
        let markdown = Markdown("Text\n$$\\frac{a+b+c+d+e+f+g+h}{x}$$\nafter", paddingX: 0, paddingY: 0,
                                theme: defaultMarkdownTheme, options: MarkdownOptions(renderLatex: true))
        let lines = markdown.render(width: 12).map { stripAnsiCodes($0) }
        #expect(!lines.joined().contains("MiniTuiMath"))
        #expect(lines.joined().contains("$$\\frac"))
    }

    @Test("Block children of a list item use the item width")
    func listItemWidth() {
        let rule = Markdown("- item\n\n  ---", paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme)
        let lines = rule.render(width: 40).map { stripAnsiCodes($0).trimmingTrailingWhitespace() }
        #expect(lines == ["- item", "  " + String(repeating: "─", count: 38)])

        let table = Markdown("- item\n\n  | a | b | c |\n  |---|---|---|\n  | 1 | 2 | 3 |", paddingX: 0, paddingY: 0,
                             theme: defaultMarkdownTheme)
        for line in table.render(width: 30) {
            #expect(visibleWidth(line) <= 30)
        }
    }
}
