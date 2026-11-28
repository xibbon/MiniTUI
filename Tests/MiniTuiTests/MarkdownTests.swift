import Testing
import MiniTui

@MainActor
@Test("keeps soft line breaks in ordinary paragraphs")
func markdownSoftBreaksInParagraphs() {
    for (source, expected) in [
        ("plain one\nplain two", ["plain one", "plain two"]),
        ("costs $5 and\nmore text", ["costs $5 and", "more text"]),
        ("pay $5 or $6\nnext", ["pay $5 or $6", "next"]),
    ] {
        let output = Markdown(source, paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme)
            .render(width: 80).map { stripAnsiCodes($0).trimmedRight() }
        #expect(output == expected)
    }
}

@MainActor
@Test("keeps soft line breaks and prefixes in list items and blockquotes")
func markdownSoftBreaksInContainers() {
    let list = Markdown("- first\n  second", paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme)
        .render(width: 80).map { stripAnsiCodes($0).trimmedRight() }
    #expect(list == ["- first", "  second"])
    let quote = Markdown("> first\n> second", paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme)
        .render(width: 80).map { stripAnsiCodes($0).trimmedRight() }
    #expect(quote == ["│ first", "│ second"])
}

@MainActor
@Test("keeps Markdown after an unclosed currency dollar sign")
func keepsMarkdownAfterUnclosedCurrencyDollar() {
    let cases: [(String, [String])] = [
        ("Costs +$50 for **this** option.", ["Costs +$50 for this option."]),
        ("**A:** costs +$50 (once).\n**B:** next.", ["A: costs +$50 (once).", "B: next."]),
        ("**A:** costs $x + y\n**B:** next.", ["A: costs $x + y", "B: next."]),
    ]
    for (source, expected) in cases {
        for renderLatex in [false, true] {
            let markdown = Markdown(source, paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme,
                options: MarkdownOptions(renderLatex: renderLatex))
            #expect(markdown.render(width: 80).map { stripAnsiCodes($0).trimmedRight() } == expected)
        }
    }
}

@MainActor
@Test("should not hyperlink a bare URL that runs into a very long line")
func markdownLongBareURL() {
    let url = "https://example.com/path,data:" + String(repeating: "x", count: 20_000)
    let markdown = Markdown(url, paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme)
    let output = markdown.render(width: 80).joined()
    #expect(!output.contains("\u{1B}]8;"))
    #expect(output.count < 3 * url.count)
    #expect(stripAnsiCodes(output).filter { !$0.isWhitespace } == url)
}

@MainActor
@Test("normalizes backslash escapes by default and preserves them on request")
func markdownBackslashEscapeOption() {
    let source = "\\\""
    let defaultMarkdown = Markdown(source, paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme)
    let preservingMarkdown = Markdown(
        source,
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme,
        options: MarkdownOptions(preserveBackslashEscapes: true)
    )

    #expect(stripAnsiCodes(defaultMarkdown.render(width: 80)[0]).trimmedRight() == "\"")
    #expect(stripAnsiCodes(preservingMarkdown.render(width: 80)[0]).trimmedRight() == source)
}

@MainActor
@Test("stabilizes partial closing code fences while streaming")
func markdownPartialClosingFence() {
    let partial = Markdown("```ts\nconst x = 1;\n``", paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme)
    let complete = Markdown("```ts\nconst x = 1;\n```", paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme)

    let partialLines = partial.render(width: 80).map { stripAnsiCodes($0).trimmedRight() }
    let completeLines = complete.render(width: 80).map { stripAnsiCodes($0).trimmedRight() }
    #expect(partialLines == ["```ts", "  const x = 1;", "```"])
    #expect(partialLines.count == completeLines.count)
}

@MainActor
@Test("renders simple nested list")
func rendersSimpleNestedList() {
    let markdown = Markdown(
        """
- Item 1
  - Nested 1.1
  - Nested 1.2
- Item 2
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 80)
    let plainLines = lines.map(stripAnsiCodes)
    #expect(plainLines.contains(where: { $0.contains("- Item 1") }))
    #expect(plainLines.contains(where: { $0.contains("  - Nested 1.1") }))
    #expect(plainLines.contains(where: { $0.contains("  - Nested 1.2") }))
    #expect(plainLines.contains(where: { $0.contains("- Item 2") }))
}

@MainActor
@Test("renders deeply nested list")
func rendersDeepNestedList() {
    let markdown = Markdown(
        """
- Level 1
  - Level 2
    - Level 3
      - Level 4
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 80)
    let plainLines = lines.map(stripAnsiCodes)
    #expect(plainLines.contains(where: { $0.contains("- Level 1") }))
    #expect(plainLines.contains(where: { $0.contains("  - Level 2") }))
    #expect(plainLines.contains(where: { $0.contains("    - Level 3") }))
    #expect(plainLines.contains(where: { $0.contains("      - Level 4") }))
}

@MainActor
@Test("renders ordered nested list")
func rendersOrderedNestedList() {
    let markdown = Markdown(
        """
1. First
   1. Nested first
   2. Nested second
2. Second
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 80)
    let plainLines = lines.map(stripAnsiCodes)
    #expect(plainLines.contains(where: { $0.contains("1. First") }))
    #expect(plainLines.contains(where: { $0.contains("  1. Nested first") }))
    #expect(plainLines.contains(where: { $0.contains("  2. Nested second") }))
    #expect(plainLines.contains(where: { $0.contains("2. Second") }))
}

@MainActor
@Test("renders mixed ordered and unordered nested lists")
func rendersMixedLists() {
    let markdown = Markdown(
        """
1. Ordered item
   - Unordered nested
   - Another nested
2. Second ordered
   - More nested
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 80)
    let plainLines = lines.map(stripAnsiCodes)
    #expect(plainLines.contains(where: { $0.contains("1. Ordered item") }))
    #expect(plainLines.contains(where: { $0.contains("  - Unordered nested") }))
    #expect(plainLines.contains(where: { $0.contains("2. Second ordered") }))
}

@MainActor
@Test("renders simple table")
func rendersSimpleTable() {
    let markdown = Markdown(
        """
| Name | Age |
| --- | --- |
| Alice | 30 |
| Bob | 25 |
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 80)
    let plainLines = lines.map(stripAnsiCodes)
    #expect(plainLines.contains(where: { $0.contains("Name") }))
    #expect(plainLines.contains(where: { $0.contains("Age") }))
    #expect(plainLines.contains(where: { $0.contains("Alice") }))
    #expect(plainLines.contains(where: { $0.contains("Bob") }))
    #expect(plainLines.contains(where: { $0.contains("│") }))
    #expect(plainLines.contains(where: { $0.contains("─") }))
}

@MainActor
@Test("renders table with alignment")
func rendersTableWithAlignment() {
    let markdown = Markdown(
        """
| Left | Center | Right |
| :--- | :---: | ---: |
| A | B | C |
| Long text | Middle | End |
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 80)
    let plainLines = lines.map(stripAnsiCodes)
    #expect(plainLines.contains(where: { $0.contains("Left") }))
    #expect(plainLines.contains(where: { $0.contains("Center") }))
    #expect(plainLines.contains(where: { $0.contains("Right") }))
    #expect(plainLines.contains(where: { $0.contains("Long text") }))
}

@MainActor
@Test("handles tables with varying column widths")
func handlesVaryingTableWidths() {
    let markdown = Markdown(
        """
| Short | Very long column header |
| --- | --- |
| A | This is a much longer cell content |
| B | Short |
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 80)
    let plainLines = lines.map(stripAnsiCodes)
    #expect(plainLines.contains(where: { $0.contains("Very long column header") }))
    #expect(plainLines.contains(where: { $0.contains("This is a much longer cell content") }))
}

@MainActor
@Test("wraps table cells when table exceeds available width")
func wrapsTableCells() {
    let markdown = Markdown(
        """
| Command | Description | Example |
| --- | --- | --- |
| npm install | Install all dependencies | npm install |
| npm run build | Build the project | npm run build |
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 50)
    let plainLines = lines.map { stripAnsiCodes($0).trimmingTrailingWhitespace() }

    for line in plainLines {
        #expect(line.count <= 50)
    }

    let allText = plainLines.joined(separator: " ")
    #expect(allText.contains("Command"))
    #expect(allText.contains("Description"))
    #expect(allText.contains("npm install"))
    #expect(allText.contains("Install"))
}

@MainActor
@Test("wraps long cell content to multiple lines")
func wrapsLongCellContent() {
    let markdown = Markdown(
        """
| Header |
| --- |
| This is a very long cell content that should wrap |
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 25)
    let plainLines = lines.map { stripAnsiCodes($0).trimmingTrailingWhitespace() }
    let dataRows = plainLines.filter { $0.hasPrefix("│") && !$0.contains("─") }
    #expect(dataRows.count > 2)

    let allText = plainLines.joined(separator: " ")
    #expect(allText.contains("very long"))
    #expect(allText.contains("cell content"))
    #expect(allText.contains("should wrap"))
}

@MainActor
@Test("wraps long unbroken tokens inside table cells")
func wrapsLongTokensInTableCells() {
    let url = "https://example.com/this/is/a/very/long/url/that/should/wrap"
    let markdown = Markdown(
        """
| Value |
| --- |
| prefix \(url) |
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let width = 30
    let lines = markdown.render(width: width)
    let plainLines = lines.map { stripAnsiCodes($0).trimmingTrailingWhitespace() }
    for line in plainLines {
        #expect(line.count <= width)
    }

    let tableLines = plainLines.filter { $0.hasPrefix("│") }
    for line in tableLines {
        let borderCount = line.split(separator: "│", omittingEmptySubsequences: false).count - 1
        #expect(borderCount == 2)
    }

    let extracted = plainLines.joined().replacingOccurrences(of: "│", with: "").replacingOccurrences(of: "├", with: "").replacingOccurrences(of: "┤", with: "").replacingOccurrences(of: "─", with: "").replacingOccurrences(of: " ", with: "")
    #expect(extracted.contains("prefix"))
    #expect(extracted.contains(url))
}

@MainActor
@Test("wraps styled inline code inside table cells")
func wrapsStyledInlineCode() {
    let markdown = Markdown(
        """
| Code |
| --- |
| `averyveryveryverylongidentifier` |
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let width = 20
    let lines = markdown.render(width: width)
    let joinedOutput = lines.joined(separator: "\n")
    #expect(joinedOutput.contains("\u{001B}[33m"))

    let plainLines = lines.map { stripAnsiCodes($0).trimmingTrailingWhitespace() }
    for line in plainLines {
        #expect(line.count <= width)
    }

    let tableLines = plainLines.filter { $0.hasPrefix("│") }
    for line in tableLines {
        let borderCount = line.split(separator: "│", omittingEmptySubsequences: false).count - 1
        #expect(borderCount == 2)
    }
}

@MainActor
@Test("handles extremely narrow width gracefully")
func handlesExtremelyNarrowWidth() {
    let markdown = Markdown(
        """
| A | B | C |
| --- | --- | --- |
| 1 | 2 | 3 |
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 15)
    let plainLines = lines.map { stripAnsiCodes($0).trimmingTrailingWhitespace() }
    #expect(!lines.isEmpty)
    for line in plainLines {
        #expect(line.count <= 15)
    }
}

@MainActor
@Test("renders table correctly when it fits naturally")
func rendersTableNaturally() {
    let markdown = Markdown(
        """
| A | B |
| --- | --- |
| 1 | 2 |
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 80)
    let plainLines = lines.map { stripAnsiCodes($0).trimmingTrailingWhitespace() }

    let headerLine = plainLines.first(where: { $0.contains("A") && $0.contains("B") })
    #expect(headerLine != nil)
    #expect(headerLine?.contains("│") == true)

    let separatorLine = plainLines.first(where: { $0.contains("├") && $0.contains("┼") })
    #expect(separatorLine != nil)

    let dataLine = plainLines.first(where: { $0.contains("1") && $0.contains("2") })
    #expect(dataLine != nil)
}

@MainActor
@Test("respects paddingX when calculating table width")
func respectsPaddingX() {
    let markdown = Markdown(
        """
| Column One | Column Two |
| --- | --- |
| Data 1 | Data 2 |
""",
        paddingX: 2,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 80)
    let plainLines = lines.map { stripAnsiCodes($0).trimmingTrailingWhitespace() }
    for line in plainLines {
        #expect(line.count <= 40)
    }

    let tableRow = plainLines.first(where: { $0.contains("│") })
    #expect(tableRow?.hasPrefix("  ") == true)
}

@MainActor
@Test("renders lists and tables together")
func rendersListsAndTables() {
    let markdown = Markdown(
        """
# Test Document

- Item 1
  - Nested item
- Item 2

| Col1 | Col2 |
| --- | --- |
| A | B |
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 80)
    let plainLines = lines.map(stripAnsiCodes)
    #expect(plainLines.contains(where: { $0.contains("Test Document") }))
    #expect(plainLines.contains(where: { $0.contains("- Item 1") }))
    #expect(plainLines.contains(where: { $0.contains("  - Nested item") }))
    #expect(plainLines.contains(where: { $0.contains("Col1") }))
    #expect(plainLines.contains(where: { $0.contains("│") }))
}

@MainActor
@Test("preserves gray italic styling after inline code")
func preservesGrayItalicAfterInlineCode() {
    let markdown = Markdown(
        "This is thinking with `inline code` and more text after",
        paddingX: 1,
        paddingY: 0,
        theme: defaultMarkdownTheme,
        defaultTextStyle: DefaultTextStyle(color: { Ansi.gray($0) }, italic: true)
    )

    let lines = markdown.render(width: 80)
    let joinedOutput = lines.joined(separator: "\n")
    #expect(joinedOutput.contains("inline code"))
    #expect(joinedOutput.contains("\u{001B}[90m"))
    #expect(joinedOutput.contains("\u{001B}[3m"))
    #expect(joinedOutput.contains("\u{001B}[33m"))
}

@MainActor
@Test("preserves gray italic styling after bold text")
func preservesGrayItalicAfterBold() {
    let markdown = Markdown(
        "This is thinking with **bold text** and more after",
        paddingX: 1,
        paddingY: 0,
        theme: defaultMarkdownTheme,
        defaultTextStyle: DefaultTextStyle(color: { Ansi.gray($0) }, italic: true)
    )

    let lines = markdown.render(width: 80)
    let joinedOutput = lines.joined(separator: "\n")
    #expect(joinedOutput.contains("bold text"))
    #expect(joinedOutput.contains("\u{001B}[90m"))
    #expect(joinedOutput.contains("\u{001B}[3m"))
    #expect(joinedOutput.contains("\u{001B}[1m"))
}

@MainActor
@Test("has only one blank line between code block and following paragraph")
func spacingAfterCodeBlock() {
    let markdown = Markdown(
        """
hello world

```js
const hello = "world";
```

again, hello world
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 80)
    let plainLines = lines.map { stripAnsiCodes($0).trimmingTrailingWhitespace() }
    guard let closingIndex = plainLines.firstIndex(of: "```") else {
        #expect(Bool(false))
        return
    }
    let afterBackticks = plainLines.suffix(from: closingIndex + 1)
    let emptyLineCount = afterBackticks.prefix(while: { $0.isEmpty }).count
    #expect(emptyLineCount == 1)
}

@MainActor
@Test("has only one blank line between divider and following paragraph")
func spacingAfterDivider() {
    let markdown = Markdown(
        """
hello world

---

again, hello world
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 80)
    let plainLines = lines.map { stripAnsiCodes($0).trimmingTrailingWhitespace() }
    let dividerIndex = plainLines.firstIndex(where: { $0.contains("─") })
    #expect(dividerIndex != nil)
    if let dividerIndex {
        let afterDivider = plainLines.suffix(from: dividerIndex + 1)
        let emptyLineCount = afterDivider.prefix(while: { $0.isEmpty }).count
        #expect(emptyLineCount == 1)
    }
}

@MainActor
@Test("has only one blank line between heading and following paragraph")
func spacingAfterHeading() {
    let markdown = Markdown(
        """
# Hello

This is a paragraph
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 80)
    let plainLines = lines.map { stripAnsiCodes($0).trimmingTrailingWhitespace() }
    let headingIndex = plainLines.firstIndex(where: { $0.contains("Hello") })
    #expect(headingIndex != nil)
    if let headingIndex {
        let afterHeading = plainLines.suffix(from: headingIndex + 1)
        let emptyLineCount = afterHeading.prefix(while: { $0.isEmpty }).count
        #expect(emptyLineCount == 1)
    }
}

@MainActor
@Test("has only one blank line between blockquote and following paragraph")
func spacingAfterBlockquote() {
    let markdown = Markdown(
        """
hello world

> This is a quote

again, hello world
""",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 80)
    let plainLines = lines.map { stripAnsiCodes($0).trimmingTrailingWhitespace() }
    let quoteIndex = plainLines.firstIndex(where: { $0.contains("This is a quote") })
    #expect(quoteIndex != nil)
    if let quoteIndex {
        let afterQuote = plainLines.suffix(from: quoteIndex + 1)
        let emptyLineCount = afterQuote.prefix(while: { $0.isEmpty }).count
        #expect(emptyLineCount == 1)
    }
}

@MainActor
@Test("renders HTML-like tags as text")
func rendersHtmlLikeTags() {
    let markdown = Markdown(
        "This is text with <thinking>hidden content</thinking> that should be visible",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme
    )

    let lines = markdown.render(width: 80)
    let plainLines = lines.map(stripAnsiCodes)
    let joined = plainLines.joined(separator: " ")
    #expect(joined.contains("hidden content") || joined.contains("<thinking>"))
}

@MainActor
@Test("renders HTML tags in code blocks correctly")
func rendersHtmlInCodeBlocks() {
    let markdown = Markdown("```html\n<div>Some HTML</div>\n```", paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme)
    let lines = markdown.render(width: 80)
    let plainLines = lines.map(stripAnsiCodes)
    let joined = plainLines.joined(separator: "\n")
    #expect(joined.contains("<div>") && joined.contains("</div>"))
}

@MainActor
@Test("preserves heading styling after inline code")
func preservesHeadingStylingAfterInlineCode() {
    let markdown = Markdown("### Why `sourceInfo` should not be optional", paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme)
    let output = markdown.render(width: 80).joined(separator: "\n")

    #expect(output.contains("\u{001B}[33m"))
    let afterCodeIndex = output.range(of: "should not be optional")?.lowerBound
    #expect(afterCodeIndex != nil)
    if let afterCodeIndex {
        let chunkStart = output.index(afterCodeIndex, offsetBy: -min(40, output.distance(from: output.startIndex, to: afterCodeIndex)))
        let precedingChunk = String(output[chunkStart..<afterCodeIndex])
        #expect(precedingChunk.contains("\u{001B}[1m"))
        #expect(precedingChunk.contains("\u{001B}[1;36m") || precedingChunk.contains("\u{001B}[36m"))
    }
}

@MainActor
@Test("preserves h1 styling after inline code")
func preservesH1StylingAfterInlineCode() {
    let markdown = Markdown("# Title with `code` inside", paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme)
    let output = markdown.render(width: 80).joined(separator: "\n")

    let afterCodeIndex = output.range(of: "inside")?.lowerBound
    #expect(afterCodeIndex != nil)
    if let afterCodeIndex {
        let chunkStart = output.index(afterCodeIndex, offsetBy: -min(50, output.distance(from: output.startIndex, to: afterCodeIndex)))
        let precedingChunk = String(output[chunkStart..<afterCodeIndex])
        #expect(precedingChunk.contains("\u{001B}[1m"))
        #expect(precedingChunk.contains("\u{001B}[1;36m") || precedingChunk.contains("\u{001B}[36m"))
        #expect(precedingChunk.contains("\u{001B}[4m"))
    }
}

@MainActor
@Test("does not leave h1 style prefix after trailing inline code")
func removesTrailingH1StylePrefixAfterInlineCode() {
    let markdown = Markdown("# Important distinction from `open()`", paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme)
    let line = markdown.render(width: 80)[0]
    #expect(!line.hasSuffix("\u{001B}[1;36m\u{001B}[1m\u{001B}[4m"))
}

@MainActor
@Test("preserves heading styling after bold text")
func preservesHeadingStylingAfterBoldText() {
    let markdown = Markdown("## Heading with **bold** and more", paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme)
    let output = markdown.render(width: 80).joined(separator: "\n")

    let afterBoldIndex = output.range(of: "and more")?.lowerBound
    #expect(afterBoldIndex != nil)
    if let afterBoldIndex {
        let chunkStart = output.index(afterBoldIndex, offsetBy: -min(40, output.distance(from: output.startIndex, to: afterBoldIndex)))
        let precedingChunk = String(output[chunkStart..<afterBoldIndex])
        #expect(precedingChunk.contains("\u{001B}[1m"))
        #expect(precedingChunk.contains("\u{001B}[1;36m") || precedingChunk.contains("\u{001B}[36m"))
    }
}

@MainActor
@Test("renders double tilde text as strikethrough")
func rendersDoubleTildeAsStrikethrough() {
    let markdown = Markdown("Use ~~strikethrough~~ here", paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme)
    let lines = markdown.render(width: 80)
    let output = lines.joined(separator: "\n")
    let plain = lines.map(stripAnsiCodes).joined(separator: " ")

    #expect(output.contains("\u{001B}[9m"))
    #expect(plain.contains("strikethrough"))
    #expect(!plain.contains("~~strikethrough~~"))
}

@MainActor
@Test("keeps single tilde text plain")
func keepsSingleTildeTextPlain() {
    let markdown = Markdown("Use ~strikethrough~ literally", paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme)
    let lines = markdown.render(width: 80)
    let output = lines.joined(separator: "\n")
    let plain = lines.map(stripAnsiCodes).joined(separator: " ")

    #expect(plain.contains("~strikethrough~"))
    #expect(!output.contains("\u{001B}[9m"))
}

@MainActor
@Test("restores blockquote style after inline link")
func restoresBlockquoteStyleAfterInlineLink() {
    setCapabilities(TerminalCapabilities(images: nil, trueColor: true, hyperlinks: false))
    defer { setCapabilities(nil) }

    let markdown = Markdown("> Quote [link](https://example.com) after", paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme)
    let output = markdown.render(width: 80).joined(separator: "\n")
    let afterIndex = output.range(of: "after")?.lowerBound

    #expect(afterIndex != nil)
    if let afterIndex {
        let chunkStart = output.index(afterIndex, offsetBy: -min(50, output.distance(from: output.startIndex, to: afterIndex)))
        let precedingChunk = String(output[chunkStart..<afterIndex])
        #expect(precedingChunk.contains("\u{001B}[3m"))
    }
}

@MainActor
@Test("renders inline and display math when enabled")
func markdownRendersOptInMath() {
    let inline = Markdown(
        "Value: $x^2$",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme,
        options: MarkdownOptions(renderLatex: true)
    )
    let display = Markdown(
        #"$$\frac{x^2+1}{x-1}$$"#,
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme,
        options: MarkdownOptions(renderLatex: true)
    )

    #expect(stripAnsiCodes(inline.render(width: 80)[0]).trimmedRight() == "Value: x²")
    #expect(
        display.render(width: 80).map { stripAnsiCodes($0).trimmedRight() }
            == ["x²+1", "────", "x-1"]
    )
}

@MainActor
@Test("does not transform math in code")
func markdownProtectsMathInCode() {
    let source = """
`$x^2$`

```tex
$x^2$
```
"""
    let markdown = Markdown(
        source,
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme,
        options: MarkdownOptions(renderLatex: true)
    )
    let output = markdown.render(width: 80).map { stripAnsiCodes($0).trimmedRight() }.joined(separator: "\n")

    #expect(output.contains("$x^2$"))
    #expect(output.components(separatedBy: "$x^2$").count == 3)
    #expect(!output.contains("x²"))
}

@MainActor
@Test("keeps math source unchanged by default")
func markdownMathIsDisabledByDefault() {
    let markdown = Markdown("Value: $x^2$", paddingX: 0, paddingY: 0, theme: defaultMarkdownTheme)
    #expect(stripAnsiCodes(markdown.render(width: 80)[0]).trimmedRight() == "Value: $x^2$")
}

@MainActor
@Test("applies source transforms in order")
func markdownChainsSourceTransforms() {
    let markdown = Markdown(
        "source",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme,
        options: MarkdownOptions(sourceTransforms: [
            { source, _ in source + " A" },
            { source, _ in source + " B" },
        ])
    )
    #expect(stripAnsiCodes(markdown.render(width: 80)[0]).trimmedRight() == "source A B")
}

@MainActor
@Test("re-renders width-dependent transformed math")
func markdownMathCacheUsesTransformResult() {
    let markdown = Markdown(
        "source",
        paddingX: 0,
        paddingY: 0,
        theme: defaultMarkdownTheme,
        options: MarkdownOptions(
            renderLatex: true,
            sourceTransforms: [{ _, width in width >= 40 ? "$x^2$" : "$y^3$" }]
        )
    )

    #expect(stripAnsiCodes(markdown.render(width: 80)[0]).trimmedRight() == "x²")
    #expect(stripAnsiCodes(markdown.render(width: 20)[0]).trimmedRight() == "y³")
}
