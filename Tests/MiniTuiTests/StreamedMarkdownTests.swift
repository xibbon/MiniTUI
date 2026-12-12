import Testing
@testable import MiniTui

@MainActor
struct StreamedMarkdownTests {
    @Test("every streamed Markdown prefix renders like a fresh component")
    func streamedPrefixes() {
        setCapabilities(TerminalCapabilities(images: nil, trueColor: false, hyperlinks: false))
        defer { resetCapabilitiesCache() }

        // Source text from pi-mono v1.9.1, packages/tui/test/markdown.test.ts:165–174.
        let taggedSources = [
            "# Title\n\nSee issue\n#6665 for details.\n\n- one\n- two\n  - nested *em*\n\n1. Both\n+++ answers\n",
            "Intro.\n\n```ts\nconst a = 1;\n```\n\n| a | b |\n|---|---|\n| *x* | `y` |\n\n> quote **bold**\n> more\n\nEnd.\n",
            "One.\n\n<!-- c1 -->\n\n- item\n  <!-- c2 -->\n\nTwo $x^2$.\n\n$$\n\\frac{1}{2}\n$$\n\nThree.\n",
            "A <a href=x>open\n\nwww.example.com\n\n</a> www.example.org\n\nB <pre>raw\n\n*not em*\n\n</pre> *em*\n",
            "See [foo].\n\nMore [foo].\n\n[foo]: https://a.example\n\nTail [foo].\n",
            "CRLF **one**\r\n\r\n- a\r\n- b\r\n\r\nTwo\r\n",
        ]
        let width = 60
        let options = MarkdownOptions(renderLatex: true)
        let literalMarkers = "Literal \u{E000}MiniTuiMath0\u{E001} and \u{E000}MiniTuiMath1\u{E001}\u{0301}.\n\n$$\nx^2\n$$\n\n"
            + "Later \u{E000}MiniTuiMath2\u{E001}.\n\n$$\ny^2\n$$\n"
        let transformed = transformMarkdownLatexForRendering(literalMarkers, width: width - 2)
        #expect(Set(transformed.rawDisplayMath.keys) == ["\u{E000}MiniTuiMath3\u{E001}", "\u{E000}MiniTuiMath4\u{E001}"])

        func component(_ source: String) -> Markdown {
            Markdown(source, paddingX: 1, paddingY: 0, theme: defaultMarkdownTheme, options: options)
        }

        // A literal placeholder before a spacing mark is still a placeholder for the renderer's
        // literal search, so the display span must not reuse its number.
        let spacingMark = "\u{E000}MiniTuiMath0\u{E001}\u{093E} text\n\n$$\nx^2\n$$\n"
        let marked = transformMarkdownLatexForRendering(spacingMark, width: width - 2)
        #expect(Set(marked.rawDisplayMath.keys) == ["\u{E000}MiniTuiMath1\u{E001}"])
        let firstParagraph = component(spacingMark).render(width: width).first ?? ""
        #expect(firstParagraph.contains("MiniTuiMath0") && !firstParagraph.contains("²") && !firstParagraph.contains("^"))

        for source in taggedSources + [literalMarkers] {
            let units = Array(source.utf16)
            for step in [1, 5] {
                let streamed = component("")
                func check(_ prefix: String, end: Int) {
                    streamed.setText(prefix)
                    let actual = streamed.render(width: width)
                    let fresh = component(prefix).render(width: width)
                    #expect(actual == fresh,
                            "Step \(step), UTF-16 length \(end), prefix \(String(reflecting: prefix))")
                }
                for end in stride(from: step, to: units.count, by: step) {
                    check(String(decoding: units[..<end], as: UTF16.self), end: end)
                }
                check(source, end: units.count)
            }
        }
    }
}
