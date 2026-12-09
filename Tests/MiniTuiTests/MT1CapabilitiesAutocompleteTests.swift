import Foundation
import Testing
@testable import MiniTui

@Suite("MT1 Rex capabilities")
struct MT1RexCapabilityTests {
    @Test("Rex supports Kitty images, truecolor, and hyperlinks with or without Kitty variables")
    func rexCapabilities() {
        // Keep the upstream v1.4.0 vector and a clean environment.
        for environment in [
            ["TERM_PROGRAM": "rex", "TERM": "xterm-256color", "KITTY_WINDOW_ID": "1"],
            ["TERM_PROGRAM": "rex", "TERM": "xterm-256color"],
            ["TERM_PROGRAM": "ReX"],
        ] {
            let capabilities = detectCapabilities(environment: environment)
            #expect(capabilities.images == .kitty)
            #expect(capabilities.trueColor)
            #expect(capabilities.hyperlinks)
        }
        #expect(!detectCapabilities(environment: ["TERM_PROGRAM": "rex", "PI_HYPERLINKS": "0"]).hyperlinks)
    }

    @Test("Rex uses multiplexer limits before terminal capabilities")
    func rexMultiplexers() {
        for hints in [
            ["TMUX": "/tmp/tmux"], ["STY": "session"],
            ["TERM": "tmux-256color"], ["TERM": "screen-256color"],
        ] {
            let environment = hints.merging(["TERM_PROGRAM": "rex", "KITTY_WINDOW_ID": "1"]) { _, value in value }
            let capabilities = detectCapabilities(environment: environment)
            #expect(capabilities.images == nil)
            #expect(!capabilities.trueColor)
            #expect(!capabilities.hyperlinks)
            let withColorHint = detectCapabilities(environment: environment.merging(["COLORTERM": "truecolor"]) { _, value in value })
            // d87e3273f: screen ignores the inherited color hint.
            #expect(withColorHint.trueColor == (hints["TERM"] != "screen-256color"))
        }
        let forwarded = detectCapabilities(environment: ["TERM_PROGRAM": "rex", "TMUX": "/tmp/tmux"], tmuxForwardsHyperlink: { true })
        #expect(forwarded.images == nil)
        #expect(forwarded.hyperlinks)
    }

    @Test("Rex environment overrides take priority over terminal and multiplexer limits")
    func rexOverrides() {
        let disabled = detectCapabilities(environment: [
            "TERM_PROGRAM": "rex", "PI_IMAGE_PROTOCOL": "none", "PI_TRUE_COLOR": "0", "PI_HYPERLINKS": "0",
        ])
        #expect(disabled.images == nil)
        #expect(!disabled.trueColor)
        #expect(!disabled.hyperlinks)
        var didProbe = false
        let enabled = detectCapabilities(environment: [
            "TERM_PROGRAM": "rex", "TMUX": "/tmp/tmux", "PI_IMAGE_PROTOCOL": "iterm2",
            "PI_TRUE_COLOR": "1", "PI_HYPERLINKS": "1",
        ], tmuxForwardsHyperlink: { didProbe = true; return false })
        #expect(enabled.images == .iterm2)
        #expect(enabled.trueColor)
        #expect(enabled.hyperlinks)
        #expect(!didProbe)
    }
}

@MainActor
@Suite("MT1 literal fd queries")
struct MT1LiteralFdQueryTests {
    private nonisolated static let installedFd: String? = {
        let env = ProcessInfo.processInfo.environment
        let paths = (env["PATH"] ?? "").components(separatedBy: ":")
        let piBin = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".pi/agent/bin").path
        return (paths + [piBin]).map { URL(fileURLWithPath: $0).appendingPathComponent("fd").path }
            .first(where: FileManager.default.isExecutableFile(atPath:))
    }()

    @Test("matches leading-hyphen queries literally without treating them as fd flags", .enabled(if: installedFd != nil))
    func leadingHyphenResults() throws {
        let fixture = try MT1FdFixture(files: ["ignored-u.txt", "ignored--no-ignore.txt", "user-test.ts",
                                              "src/-config.ts", "-top.ts", "flag-u.ts", "flag--no-ignore.ts"])
        defer { fixture.remove() }
        try FileManager.default.createDirectory(at: fixture.base.appendingPathComponent(".git"), withIntermediateDirectories: false)
        try "ignored-u.txt\nignored--no-ignore.txt\n".write(to: fixture.base.appendingPathComponent(".gitignore"),
                                                           atomically: true, encoding: .utf8)
        let provider = CombinedAutocompleteProvider(basePath: fixture.base.path, fdPath: Self.installedFd)
        for (line, expected) in [("@-test", "@user-test.ts"), ("@src/-config", "@src/-config.ts"),
                                 ("@-top", "@-top.ts"), ("@-u", "@flag-u.ts"), ("@--no-ignore", "@flag--no-ignore.ts")] {
            let items = provider.getSuggestions(lines: [line], cursorLine: 0, cursorCol: line.count)?.items
            #expect(items?.map(\.value) == [expected])
        }
    }

    @Test("passes -- before the fd query pattern so leading hyphens are not parsed as flags")
    func leadingHyphenArguments() throws {
        let fixture = try MT1FdFixture(files: ["src/-config.ts"])
        defer { fixture.remove() }
        let provider = CombinedAutocompleteProvider(basePath: fixture.base.path, fdPath: fixture.executable.path)
        for (line, pattern) in [("@-test", "-test"), ("@src/-config", "-config"), ("@-u", "-u"), ("@--no-ignore", "--no-ignore")] {
            try "".write(to: fixture.argv, atomically: true, encoding: .utf8)
            _ = provider.getSuggestions(lines: [line], cursorLine: 0, cursorCol: line.count)
            let calls = try fixture.arguments()
            #expect(calls.map { $0.contains("--max-depth") } == [true, false])
            for args in calls {
                #expect(Array(args.suffix(2)) == ["--", pattern])
            }
        }
    }

    @Test("omits -- when the @ query is empty")
    func emptyQueryArguments() throws {
        let fixture = try MT1FdFixture(files: [])
        defer { fixture.remove() }
        let provider = CombinedAutocompleteProvider(basePath: fixture.base.path, fdPath: fixture.executable.path)
        _ = provider.getSuggestions(lines: ["@"], cursorLine: 0, cursorCol: 1)
        let calls = try fixture.arguments()
        #expect(calls.map { $0.contains("--max-depth") } == [true, false])
        for args in calls {
            #expect(!args.contains("--"))
            #expect(!args.contains(""))
        }
    }

    @Test("fd matches the exact upstream literal query vectors")
    func literalQueries() throws {
        let fixture = try MT1FdFixture(files: ["pages/[id].tsx", "pages/(group).ts", "pages/index.tsx"])
        defer { fixture.remove() }
        let provider = CombinedAutocompleteProvider(commands: [], items: [], basePath: fixture.base.path, fdPath: fixture.executable.path)
        for (line, expected, query, searchBase) in [
            ("@pages/[", "@pages/[id].tsx", #"\["#, fixture.base.appendingPathComponent("pages").path),
            ("@pages/(", "@pages/(group).ts", #"\("#, fixture.base.appendingPathComponent("pages").path),
            ("@[id", "@pages/[id].tsx", #"\[id"#, fixture.base.path),
        ] {
            try "".write(to: fixture.calls, atomically: true, encoding: .utf8)
            let result = provider.getSuggestions(lines: [line], cursorLine: 0, cursorCol: line.count)
            #expect(result?.items.map(\.value) == [expected])
            // Check both searches, the existing directory scope, and --full-path.
            let calls = try fixture.recordedCalls()
            #expect(calls == ["\(searchBase)\t1\t1\t\(query)", "\(searchBase)\t\t1\t\(query)"])
        }
    }

    // The tag's case also feeds Windows output (`.\-folder\`); Swift keeps "\" (accepted divergence,
    // Porting-Guide §1), so the directory comes as `./-folder/` here.
    @Test("strips one ./ before filtering and classifying scoped fd results")
    func prefixedFdResults() throws {
        let fixture = try MT1FdFixture(files: ["src/-config.ts"])
        defer { fixture.remove() }
        let script = #"""
        #!/bin/sh
        printf '%s\n' './-config.ts' '././-other.ts' './-folder/' './.git' './.git/config'
        """#
        try script.write(to: fixture.executable, atomically: false, encoding: .utf8)
        let provider = CombinedAutocompleteProvider(basePath: fixture.base.path, fdPath: fixture.executable.path)
        let line = "@src/"
        let items = provider.getSuggestions(lines: [line], cursorLine: 0, cursorCol: line.count)?.items ?? []
        #expect(items.map(\.value).sorted() == ["@src/-config.ts", "@src/-folder/", "@src/./-other.ts"])
        #expect(items.first { $0.value == "@src/-folder/" }?.label == "-folder/")
    }

    @Test("fd arguments escape each regex metacharacter while ranking uses the original query")
    func allMetacharacters() throws {
        let query = #"a.*+?^${}()|[]\"#
        let fixture = try MT1FdFixture(files: [query, "ordinary.txt"])
        defer { fixture.remove() }
        let provider = CombinedAutocompleteProvider(commands: [], items: [], basePath: fixture.base.path, fdPath: fixture.executable.path)
        let line = "@" + query
        let result = provider.getSuggestions(lines: [line], cursorLine: 0, cursorCol: line.count)
        #expect(result?.items.map(\.value) == [line])
        let escaped = #"a\.\*\+\?\^\$\{\}\(\)\|\[\]\\"#
        let calls = try fixture.recordedCalls()
        #expect(calls == ["\(fixture.base.path)\t1\t1\t\(escaped)", "\(fixture.base.path)\t\t1\t\(escaped)"])
    }
}

private struct MT1FdFixture {
    let root: URL
    let base: URL
    let executable: URL
    let calls: URL
    var argv: URL { root.appendingPathComponent("argv") }

    init(files: [String]) throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("mt1-fd-\(UUID().uuidString)")
        base = root.appendingPathComponent("cwd")
        executable = root.appendingPathComponent("fake-fd.sh")
        calls = root.appendingPathComponent("calls")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        for file in files {
            let url = base.appendingPathComponent(file)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "x".write(to: url, atomically: true, encoding: .utf8)
        }
        // Use Bash's regex engine so that a raw '[' or '(' query fails.
        let script = #"""
        #!/bin/bash
        { printf '%s\t' "$@"; printf '\n'; } >> "$(dirname "$0")/argv"
        base=""
        query=""
        depth=""
        full_path=""
        while [[ $# -gt 0 ]]; do
          case "$1" in
            --base-directory) base="$2"; shift 2 ;;
            --max-depth) depth="$2"; shift 2 ;;
            --max-results|--type|--exclude) shift 2 ;;
            --full-path) full_path=1; shift ;;
            --follow|--hidden) shift ;;
            *) query="$1"; shift ;;
          esac
        done
        printf '%s\t%s\t%s\t%s\n' "$base" "$depth" "$full_path" "$query" >> "$(dirname "$0")/calls"
        while IFS= read -r path; do
          relative="${path#"${base%/}"/}"
          if [[ "$depth" == 1 && "$relative" == */* ]]; then continue; fi
          if [[ -z "$query" || "$relative" =~ $query ]]; then
            printf '%s\n' "$relative"
          fi
        done < <(/usr/bin/find "${base%/}" -type f)
        """#
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    func arguments() throws -> [[String]] {
        try String(contentsOf: argv, encoding: .utf8).split(separator: "\n").map {
            $0.dropLast().components(separatedBy: "\t")
        }
    }

    func recordedCalls() throws -> [String] {
        try String(contentsOf: calls, encoding: .utf8).split(separator: "\n").map { line in
            var fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            // Foundation can preserve a final slash on a directory argument.
            fields[0] = URL(fileURLWithPath: fields[0]).standardizedFileURL.path
            return fields.joined(separator: "\t")
        }
    }
}
