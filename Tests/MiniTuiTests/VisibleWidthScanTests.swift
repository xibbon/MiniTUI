import Testing
@testable import MiniTui

@Suite("Visible width escape scan")
struct VisibleWidthScanTests {
    @Test("styled ASCII, tabs, and terminal escapes")
    func styledASCII() {
        #expect(visibleWidth("\u{001B}[31mhello\u{001B}[39m") == 5)
        #expect(visibleWidth("a\tb") == 5)
        #expect(visibleWidth("\u{001B}]8;;https://example.com\u{0007}link\u{001B}]8;;\u{0007}") == 4)
        #expect(visibleWidth("\u{001B}_Gpayload\u{001B}\\text") == 4)
        #expect(visibleWidth("\u{001B}[31m日本語\u{001B}[39m") == 6)
    }

    @Test("incomplete escapes stay in the visible text")
    func incomplete() {
        #expect(stripTerminalSequences("a\u{001B}[31") == "a\u{001B}[31")
        #expect(visibleWidth("\u{001B}[31") == 3)
        #expect(visibleWidth("a\u{001B}") == 1)
    }

    @Test("offset based extraction and tracker keep their results")
    func extraction() {
        let text = "界\u{001B}[48;5;42mred\u{001B}[49m"
        #expect(extractAnsiCode(text, at: 1)?.code == "\u{001B}[48;5;42m")
        #expect(extractAnsiCode(text, at: 1)?.length == 10)
        #expect(getActiveBackgroundAnsi("\u{001B}[48;5;42mred") == "\u{001B}[48;5;42m")
        #expect(getActiveBackgroundAnsi(text) == "")
    }

    @Test("distinct framed rows")
    func framedRows() {
        for index in 0..<1024 {
            let number = String(String(10_000 + index).dropFirst())
            #expect(visibleWidth("\u{001B}[31m│ row \(number) │\u{001B}[0m") == 12)
        }
    }

    @Test("distinct rows with standalone non-ASCII text")
    func standaloneRows() {
        for index in 0..<1024 {
            let number = String(String(10_000 + index).dropFirst())
            #expect(visibleWidth("\u{001B}[31m│ café → 日本 \(number) │\u{001B}[0m") == 20)
        }
    }

    @Test("each box drawing and block element takes one column")
    func boxDrawingAndBlockWidths() {
        var blocks = ""
        for value in 0x2500...0x259F {
            let block = String(Unicode.Scalar(value)!)
            #expect(visibleWidth(block) == 1)
            blocks += block
        }
        #expect(visibleWidth(blocks) == 160)
        #expect(visibleWidth("╭─╮\t█░") == 8)
        #expect(visibleWidth("\u{001B}]8;;https://example.com\u{0007}│link│\u{001B}]8;;\u{0007}") == 6)
    }

    @Test("complex graphemes keep their widths")
    func complexGraphemes() {
        #expect(visibleWidth("│\u{0301}│") == 2)
        #expect(visibleWidth("─\u{093E}") == 2)
        #expect(visibleWidth("│日本│") == 6)
        #expect(visibleWidth("│👩‍💻│") == 4)
        #expect(visibleWidth("│❤️│") == 4)
        #expect(visibleWidth("café e\u{0301} →") == 8)
    }

    @Test("all box drawing and block elements agree with the general Unicode path")
    func generalPathAgreement() {
        for value in 0x2500...0x259F {
            let block = String(Unicode.Scalar(value)!)
            let inputs = [
                block, "a\(block)Z", "\(block)\u{0301}", "\(block)\u{FE0F}", "\(block)\u{200D}",
                "\u{001B}[31ma\(block)Z\u{001B}[0m", "\t\(block)\t",
                "\(block)\u{001B}[31m\u{0301}", "\(block)\t\u{093E}",
            ]
            for input in inputs {
                #expect(visibleWidth(input) == generalVisibleWidth(input),
                        "U+\(String(value, radix: 16)) in \(String(reflecting: input))")
            }
        }
    }
}
