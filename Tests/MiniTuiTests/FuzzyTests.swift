import Testing
import MiniTui

@Test("empty query matches everything with score 0")
func fuzzyMatchEmptyQuery() {
    let result = fuzzyMatch("", "anything")
    #expect(result.matches)
    #expect(result.score == 0)
}

@Test("query longer than text does not match")
func fuzzyMatchQueryLongerThanText() {
    let result = fuzzyMatch("longquery", "short")
    #expect(!result.matches)
}

@Test("exact match scores well")
func fuzzyMatchExactMatchScore() {
    let result = fuzzyMatch("test", "test")
    #expect(result.matches)
    #expect(result.score < 0)
}

@Test("characters must appear in order")
func fuzzyMatchOrderMatters() {
    let matchInOrder = fuzzyMatch("abc", "aXbXc")
    #expect(matchInOrder.matches)

    let matchOutOfOrder = fuzzyMatch("abc", "cba")
    #expect(!matchOutOfOrder.matches)
}

@Test("case insensitive matching")
func fuzzyMatchCaseInsensitive() {
    let result = fuzzyMatch("ABC", "abc")
    #expect(result.matches)

    let result2 = fuzzyMatch("abc", "ABC")
    #expect(result2.matches)
}

@Test("consecutive matches score better than scattered matches")
func fuzzyMatchConsecutiveScore() {
    let consecutive = fuzzyMatch("foo", "foobar")
    let scattered = fuzzyMatch("foo", "fxoxoxbar")
    #expect(consecutive.matches)
    #expect(scattered.matches)
    #expect(consecutive.score < scattered.score)
}

@Test("word boundary matches score better")
func fuzzyMatchWordBoundary() {
    let atBoundary = fuzzyMatch("fb", "foo-bar")
    let notAtBoundary = fuzzyMatch("fb", "afbx")
    #expect(atBoundary.matches)
    #expect(notAtBoundary.matches)
    #expect(atBoundary.score < notAtBoundary.score)
}

@Test("fuzzyFilter returns all items when query is empty")
func fuzzyFilterEmptyQuery() {
    let items = ["alpha", "beta", "gamma"]
    let result = fuzzyFilter(items, query: "") { $0 }
    #expect(result == items)
}

@Test("fuzzyFilter matches all tokens")
func fuzzyFilterMultipleTokens() {
    let items = ["foo bar", "foo baz", "bar baz"]
    let result = fuzzyFilter(items, query: "foo ba") { $0 }
    #expect(result == ["foo bar", "foo baz"])
}

@Test("adds the penalty to the match score: it reorders close matches but not a clearly better one")
func fuzzyFilterAddsPenaltyToMatchScore() {
    let items: [(text: String, penalty: Double)] = [
        ("qwen3.8-27b-draft", 40), ("qwen3.8-27b", 0), ("llama-3b", 20),
    ]
    let original = fuzzyFilter(items, query: "qwen") { $0.text }
    #expect(original.map(\.text) == ["qwen3.8-27b-draft", "qwen3.8-27b"])
    let ranked = fuzzyFilter(items, query: "qwen", getText: \.text, getPenalty: \.penalty)
    #expect(ranked.map(\.text) == ["qwen3.8-27b", "qwen3.8-27b-draft"])
    let betterMatch = fuzzyFilter(items, query: "3b", getText: \.text, getPenalty: \.penalty)
    #expect(betterMatch.first?.text == "llama-3b")
}

@Test("matches slash-separated provider/model queries against reordered text")
func fuzzyFilterSlashSeparatedTokens() {
    let items = ["gpt-5.5 openai-codex", "gpt-5.5 other"]
    let result = fuzzyFilter(items, query: "openai-codex/gpt-5.5", getText: { $0 })
    #expect(result == [items[0]])
}

@Test func fuzzyFilterCallsPenaltyOncePerMatch() {
    let items = ["first", "partial", "second", "third"]
    var calls: [String] = []
    let result = fuzzyFilter(items, query: " / cat//\tdog / ", getText: { item in
        item == "partial" ? "cat" : "dog cat"
    }, getPenalty: { item in
        calls.append(item)
        return item == "first" ? 0.25 : -0.25
    })
    #expect(calls == ["first", "second", "third"])
    #expect(result == ["second", "third", "first"])
}

@Test func fuzzyFilterSkipsCallbacksWithoutTokens() {
    let items = ["b", "a", "a"]
    for query in ["", "   ", " /\t//\n\u{FEFF}"] {
        let result = fuzzyFilter(items, query: query, getText: { item in
            Issue.record("Called getText without tokens")
            return item
        }, getPenalty: { _ in
            Issue.record("Called getPenalty without tokens")
            return 1
        })
        #expect(result == items)
    }
}

@Test func fuzzyMatchScoresInitialRunAndSwap() {
    #expect(fuzzyMatch("a", "ab").score == -15)
    #expect(abs(fuzzyMatch("AB", "ab").score - (-124.9)) < 1e-10)
    #expect(abs(fuzzyMatch("a1", "1a").score - (-119.9)) < 1e-10)
    #expect(abs(fuzzyMatch("1a", "a1").score - (-119.9)) < 1e-10)
    #expect(!fuzzyMatch("b\u{FE0F}2", "2b\u{FE0F}").matches)
}

@Test func fuzzyMatchUsesLowercaseUTF16Units() {
    #expect(fuzzyMatch("a", "😀a").score == 0.2)
    // The first emoji supplies the high surrogate. The second supplies the low surrogate.
    #expect(abs(fuzzyMatch("😀", "😁😀").score - (-10.7)) < 1e-10)
    #expect(fuzzyMatch("i", "İ").matches)
    #expect(!fuzzyMatch("é", "e\u{301}").matches)
    #expect(fuzzyMatch("ος", "ΟΣ") == fuzzyMatch("ος", "ος"))
}

@Test func fuzzyWhitespaceAndWordBoundaries() {
    for separator in [" ", "\t", "\n", "\u{00A0}", "\u{2028}", "\u{FEFF}", "-", "_", ".", "/", ":"] {
        #expect(fuzzyMatch("a", separator + "a").score == -9.9)
    }
    #expect(fuzzyMatch("a", "\u{0085}a").score == 0.1)
    let items = ["b a", "other"]
    #expect(fuzzyFilter(items, query: "a\u{FEFF}b") { $0 } == ["b a"])
    #expect(fuzzyFilter(items, query: "\u{0085}") { $0 }.isEmpty)
    #expect(fuzzyFilter(["\u{301}"], query: "/\u{301}") { $0 } == ["\u{301}"])
}
