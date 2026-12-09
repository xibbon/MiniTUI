import Testing
@testable import MiniTui

@MainActor
@Test("Ctrl-D triggers onEnd only when input is empty")
func ctrlDEndsInputWhenEmpty() {
    let input = Input()
    var didEnd = false
    var submitted: String?

    input.onEnd = {
        didEnd = true
    }
    input.onSubmit = { value in
        submitted = value
    }

    input.handleInput("\u{0004}")

    #expect(didEnd)
    #expect(submitted == nil)
    #expect(input.getValue() == "")
}

@MainActor
@Test("Ctrl-D deletes forward when input is not empty")
func ctrlDDeletesWhenNotEmpty() {
    let input = Input()
    var didEnd = false
    var submitted: String?

    input.setValue("hello")
    input.handleInput("\u{0001}")
    input.onEnd = {
        didEnd = true
    }
    input.onSubmit = { value in
        submitted = value
    }

    input.handleInput("\u{0004}")

    #expect(!didEnd)
    #expect(submitted == nil)
    #expect(input.getValue() == "ello")
}

@MainActor
@Test("Ctrl-U kill can be yanked back in input")
func ctrlUKillCanBeYankedBack() {
    let input = Input()
    input.setValue("one two three")
    input.handleInput("\u{0005}") // Ctrl+E

    input.handleInput("\u{0015}") // Ctrl+U
    #expect(input.getValue() == "")

    input.handleInput("\u{0019}") // Ctrl+Y
    #expect(input.getValue() == "one two three")
}

@MainActor
@Test("input yank-pop cycles kill ring entries")
func inputYankPopCyclesKillRing() {
    let input = Input()
    input.setValue("one two three")
    input.handleInput("\u{0005}") // Ctrl+E

    input.handleInput("\u{0015}") // Ctrl+U kills "one two three"
    input.handleInput("x") // Break kill chain
    input.handleInput("\u{0015}") // Ctrl+U kills "x"
    input.handleInput("\u{0019}") // Ctrl+Y yanks "x"
    #expect(input.getValue() == "x")

    input.handleInput("\u{001B}y") // Alt+Y yank-pop -> "one two three"
    #expect(input.getValue() == "one two three")
}

// MARK: - Wide character input tests

@MainActor
@Test("wide character input stores CJK text correctly")
func wideCharInputStoresCorrectly() {
    let input = Input()
    input.setValue("你好世界") // 4 CJK chars = 8 visible columns
    #expect(input.getValue() == "你好世界")
}

@MainActor
@Test("wide character input supports cursor movement")
func wideCharCursorMovement() {
    let input = Input()
    input.setValue("你好世界")
    // Move to beginning with Ctrl+A, then delete forward with Ctrl+D
    input.handleInput("\u{0001}") // Ctrl+A = beginning of line
    input.handleInput("\u{0004}") // Ctrl+D = delete forward
    #expect(input.getValue() == "好世界")
}

@MainActor
@Test("wide character input handles mixed ASCII and CJK")
func wideCharMixedContent() {
    let input = Input()
    input.setValue("hello你好world")
    #expect(input.getValue() == "hello你好world")
    // Kill line (Ctrl+U) should clear everything
    input.handleInput("\u{0005}") // Ctrl+E = end of line
    input.handleInput("\u{0015}") // Ctrl+U = kill line
    #expect(input.getValue() == "")
    // Yank it back
    input.handleInput("\u{0019}") // Ctrl+Y = yank
    #expect(input.getValue() == "hello你好world")
}

@MainActor
@Suite("Single-line input edits")
struct InputEditTests {
    private let input = Input(killBuffer: KillBuffer())
    private let undo = "\u{1b}[45;5u"

    @Test("puts the cursor after the value, so typing and Backspace continue it")
    func continuePrefill() {
        input.setValue("son")
        for char in "net" { input.handleInput(String(char)) }
        #expect(input.getValue() == "sonnet")
        input.handleInput("\u{7f}")
        #expect(input.getValue() == "sonne")
    }

    @Test("puts the cursor after a shorter value that replaces a longer one")
    func shorterReplacement() {
        input.setValue("hello world")
        input.handleInput("\u{01}")
        input.handleInput("\u{1b}[C")
        input.setValue("abc")
        input.handleInput("d")
        #expect(input.getValue() == "abcd")
    }

    @Test("is one undo step, and typing after it starts a new one")
    func undoReplacement() {
        for char in "foo bar" { input.handleInput(String(char)) }
        input.setValue("")
        input.handleInput("x")
        input.handleInput(undo)
        #expect(input.getValue() == "")
        input.handleInput(undo)
        #expect(input.getValue() == "foo bar")
        input.handleInput(undo)
        #expect(input.getValue() == "foo")
    }

    @Test("An equal replacement moves the cursor and keeps the undo stack")
    func equalReplacement() {
        input.setValue("e\u{301}👩🏽‍💻")
        input.handleInput("\u{01}")
        input.setValue(input.getValue())
        input.handleInput("!")
        #expect(input.getValue() == "e\u{301}👩🏽‍💻!")
        input.handleInput(undo)
        #expect(input.getValue() == "e\u{301}👩🏽‍💻")
        input.handleInput(undo)
        #expect(input.getValue().isEmpty)
    }

    @Test("ends a kill, so the next kill is a new kill ring entry")
    func endKill() {
        input.setValue("one two")
        input.handleInput("\u{17}")
        input.setValue("first")
        input.handleInput("\u{17}")
        input.handleInput("\u{19}")
        #expect(input.getValue() == "first")
        input.setValue("")
        input.handleInput("\u{19}")
        #expect(input.getValue() == "first")
    }

    @Test("ends a yank, so yank-pop after it does nothing")
    func endYank() {
        input.setValue("one two")
        input.handleInput("\u{17}")
        input.handleInput("\u{01}")
        input.handleInput("\u{0b}")
        input.handleInput("\u{19}")
        input.setValue("abcdef")
        input.handleInput("\u{1b}y")
        #expect(input.getValue() == "abcdef")
    }

    @Test("accepts shifted xterm modifyOtherKeys and Kitty CSI-u printable input")
    func decodedInput() {
        for key in ["\u{1b}[27;2;69~", "\u{1b}[27;2;34~", "\u{1b}[27;2;58~",
                    "\u{1b}[97:65;2u", "\u{1b}[98u", "\u{1b}[27;5;69~"] {
            input.handleInput(key)
        }
        #expect(input.getValue() == "E\":Ab")
    }

    @Test("deletes with Shift+Backspace and Shift+Delete like the editor")
    func shiftedDelete() {
        input.setValue("abcdef")
        input.handleInput("\u{1b}[27;2;127~")
        input.handleInput("\u{1b}[127;2u")
        #expect(input.getValue() == "abcd")
        input.handleInput("\u{1b}[H")
        input.handleInput("\u{1b}[3;2~")
        #expect(input.getValue() == "bcd")
    }

    @Test("Undo restores text and the grapheme cursor after each edit", arguments: [
        "\u{7f}", "\u{1b}[3~", "\u{17}", "\u{1b}d", "\u{15}", "\u{0b}",
        "\u{1b}[200~p\tq\n\u{1b}[201~",
    ])
    func undoGraphemeEdit(key: String) {
        input.setValue("A👩🏽‍💻界B")
        input.handleInput("\u{01}")
        input.handleInput("\u{1b}[C")
        input.handleInput("\u{1b}[C")
        input.handleInput(key)
        #expect(input.getValue() != "A👩🏽‍💻界B")
        input.handleInput(undo)
        #expect(input.getValue() == "A👩🏽‍💻界B")
        input.setValue("")
        input.handleInput(undo)
        input.handleInput("|")
        #expect(input.getValue() == "A👩🏽‍💻|界B")
    }

    @Test("Undo restores the text before each yank and yank-pop")
    func undoYank() {
        for text in ["first", "second"] {
            input.setValue(text)
            input.handleInput("\u{15}")
        }
        input.handleInput("\u{19}")
        #expect(input.getValue() == "second")
        input.handleInput("\u{1b}y")
        #expect(input.getValue() == "first")
        input.handleInput(undo)
        #expect(input.getValue() == "second")
        input.handleInput(undo)
        #expect(input.getValue().isEmpty)
    }

    @Test("does not overflow with wide CJK and fullwidth text", arguments: [
        "가나다라마바사아자차카타파하 한글 텍스트가 터미널 너비를 초과하면 크래시가 발생합니다 이것은 재현용 테스트입니다",
        "これはテスト文章です。日本語のテキストが正しく表示されるかどうかを確認するためのサンプルテキストです。あいうえお",
        "这是一段测试文本，用于验证中文字符在终端中的显示宽度是否被正确计算，如果不正确就会导致用户界面崩溃的问题",
        "ＡＢＣＤＥＦＧＨＩＪＫＬＭＮＯＰＱＲＳＴＵＶＷＸＹＺ０１２３４５６７８９ａｂｃｄｅｆｇｈｉｊｋｌｍ",
    ])
    func wideTextWidth(text: String) {
        let width = 93
        input.setValue(text)
        input.focused = true
        input.handleInput("\u{01}") // input.test.ts:128 selects the start after prefill.
        #expect(visibleWidth(input.render(width: width)[0]) <= width)
        for _ in 0..<10 { input.handleInput("\u{1b}[C") }
        #expect(visibleWidth(input.render(width: width)[0]) <= width)
        input.handleInput("\u{05}")
        #expect(visibleWidth(input.render(width: width)[0]) <= width)
    }
}
