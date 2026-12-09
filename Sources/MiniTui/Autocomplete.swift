import Foundation

private let pathDelimiters: Set<Character> = [" ", "\t", "\"", "'", "="]
private let pathWrappers: [Character: Character] = ["(": ")", "[": "]", "{": "}", "<": ">", "`": "`"]

/// Remove leading whitespace with the same scalar set as JavaScript trimStart().
func trimCommandStart(_ text: String) -> String {
    String(text.unicodeScalars.drop(while: { scalar in
        switch scalar.value {
        case 0x0009...0x000D, 0x0020, 0x00A0, 0x1680, 0x2000...0x200A,
             0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF:
            true
        default:
            false
        }
    }))
}

/// Remove an opening wrapper only when its closer is absent from the token.
private func stripLeadingWrappers(_ token: String) -> String {
    var result = token[...]
    while let opener = result.first, let closer = pathWrappers[opener] {
        let rest = result.dropFirst()
        if rest.contains(closer) { break }
        result = rest
    }
    return String(result)
}

private func findLastDelimiter(_ text: String) -> Int {
    guard !text.isEmpty else { return -1 }
    let chars = Array(text)
    for i in stride(from: chars.count - 1, through: 0, by: -1) {
        if pathDelimiters.contains(chars[i]) || isAutocompleteSeparator(chars[i]) {
            return i
        }
    }
    return -1
}

private func findUnclosedQuoteStart(_ text: String) -> Int? {
    let chars = Array(text)
    var inQuotes = false
    var quoteStart = -1
    for i in 0..<chars.count {
        if chars[i] == "\"" {
            inQuotes.toggle()
            if inQuotes {
                quoteStart = i
            }
        }
    }
    return inQuotes ? quoteStart : nil
}

private func isTokenStart(_ text: String, _ index: Int) -> Bool {
    let chars = Array(text)
    var start = index
    while start > 0, pathWrappers[chars[start - 1]] != nil {
        start -= 1
    }
    if start == 0 { return true }
    return pathDelimiters.contains(chars[start - 1]) || isAutocompleteSeparator(chars[start - 1])
}

private func substring(_ text: String, from offset: Int) -> String {
    let idx = text.index(text.startIndex, offsetBy: max(0, offset))
    return String(text[idx...])
}

private func extractQuotedPrefix(_ text: String) -> String? {
    guard let quoteStart = findUnclosedQuoteStart(text) else { return nil }
    let chars = Array(text)
    if quoteStart > 0, chars[quoteStart - 1] == "@" {
        guard isTokenStart(text, quoteStart - 1) else { return nil }
        return substring(text, from: quoteStart - 1)
    }
    guard isTokenStart(text, quoteStart) else { return nil }
    return substring(text, from: quoteStart)
}

private func parsePathPrefix(_ prefix: String) -> (rawPrefix: String, isAtPrefix: Bool, isQuotedPrefix: Bool) {
    if prefix.hasPrefix("@\"") {
        return (String(prefix.dropFirst(2)), true, true)
    }
    if prefix.hasPrefix("\"") {
        return (String(prefix.dropFirst(1)), false, true)
    }
    if prefix.hasPrefix("@") {
        return (String(prefix.dropFirst(1)), true, false)
    }
    return (prefix, false, false)
}

private func buildCompletionValue(
    _ path: String,
    isAtPrefix: Bool,
    isQuotedPrefix: Bool
) -> String {
    let needsQuotes = isQuotedPrefix || path.contains(where: isAutocompleteSeparator)
    let prefix = isAtPrefix ? "@" : ""
    if !needsQuotes {
        return "\(prefix)\(path)"
    }
    return "\(prefix)\"\(path)\""
}

private func escapeFdRegex(_ query: String) -> String {
    let metacharacters: Set<Character> = Set(".*+?^${}()|[]\\")
    return query.reduce(into: "") { result, character in
        if metacharacters.contains(character) { result.append("\\") }
        result.append(character)
    }
}

private func walkDirectoryWithFd(
    baseDir: String,
    fdPath: String,
    query: String,
    maxResults: Int,
    maxDepth: Int? = nil
) -> [(path: String, isDirectory: Bool)] {
    var args = [
        "--base-directory",
        baseDir,
        "--max-results",
        String(maxResults),
        "--type",
        "f",
        "--type",
        "d",
        "--follow",
        "--full-path",
        "--hidden",
        "--exclude",
        ".git",
        "--exclude",
        ".git/*",
        "--exclude",
        ".git/**",
    ]
    if let maxDepth { args += ["--max-depth", String(maxDepth)] }
    if !query.isEmpty {
        args += ["--", escapeFdRegex(query)]
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: fdPath)
    process.arguments = args

    let outputPipe = Pipe()
    process.standardOutput = outputPipe
    process.standardError = FileHandle.nullDevice

    do {
        try process.run()
    } catch {
        return []
    }

    // Read before the wait: a large listing fills the pipe and blocks fd.
    let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()

    guard process.terminationStatus == 0 else {
        return []
    }

    guard let output = String(data: data, encoding: .utf8), !output.isEmpty else {
        return []
    }

    let lines = output.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    return lines.compactMap { line in
        // fd prefixes a path that starts with "-" with "./" (autocomplete.ts:229 at v1.8.0). The tag's
        // `toDisplayPath` also turns "\" into "/": a Windows separator rule. On Apple platforms "\" is
        // an ordinary file name character, so it is kept (Porting-Guide §1, accepted divergence).
        var path = line
        if path.hasPrefix("./") { path.removeFirst(2) }
        let normalized = path.hasSuffix("/") ? String(path.dropLast()) : path
        if normalized == ".git" || normalized.hasPrefix(".git/") || normalized.contains("/.git/") {
            return nil
        }
        var isDirFlag: ObjCBool = false
        let fullPath = joinPath(baseDir, normalized)
        let isDirectory = FileManager.default.fileExists(atPath: fullPath, isDirectory: &isDirFlag)
            ? isDirFlag.boolValue
            : path.hasSuffix("/")
        // Some fd versions print a directory without the trailing "/". The callers expect it.
        if isDirectory && !path.hasSuffix("/") { path += "/" }
        return (path: path, isDirectory: isDirectory)
    }
}

/// Display item for autocomplete suggestions.
public typealias AutocompleteItem = SelectItem

/// Slash command definition used by the editor autocomplete.
public struct SlashCommand {
    /// Command name without the leading slash.
    public let name: String
    /// Optional description shown in the list.
    public let description: String?
    /// v0.67.6: optional argument hint shown before the description in the autocomplete dropdown.
    /// Convention: `<required>` for required args, `[optional]` for optional args.
    /// Example: `argumentHint: "<path> [--force]"`.
    public let argumentHint: String?
    /// Optional provider for argument completions.
    public let getArgumentCompletions: ((String) -> [AutocompleteItem]?)?

    /// Create a slash command.
    public init(
        name: String,
        description: String? = nil,
        argumentHint: String? = nil,
        getArgumentCompletions: ((String) -> [AutocompleteItem]?)? = nil
    ) {
        self.name = name
        self.description = description
        self.argumentHint = argumentHint
        self.getArgumentCompletions = getArgumentCompletions
    }
}

/// Provider interface for editor autocomplete suggestions.
///
/// v0.65.0: an optional `CancellationSignal` is threaded through `getSuggestions` so callers
/// can abort long-running fuzzy searches (e.g., slow `fd` over network mounts) when the
/// user keeps typing. Implementations should voluntarily check `signal?.isCancelled`
/// at safe checkpoints; the legacy 0-arg form remains the default for source compat.
public protocol AutocompleteProvider {
    /// Characters that should naturally trigger this provider at token boundaries.
    var triggerCharacters: [String] { get }

    /// Return suggestions and the prefix that should be replaced, or nil for none.
    /// Implementations should poll `signal?.isCancelled` periodically and bail out early
    /// when set; returning nil on cancel is the convention.
    func getSuggestions(lines: [String], cursorLine: Int, cursorCol: Int, signal: CancellationSignal?) -> (items: [AutocompleteItem], prefix: String)?
    /// Apply a chosen completion and return updated text and cursor.
    func applyCompletion(lines: [String], cursorLine: Int, cursorCol: Int, item: AutocompleteItem, prefix: String) -> (lines: [String], cursorLine: Int, cursorCol: Int)
}

public extension AutocompleteProvider {
    var triggerCharacters: [String] { [] }

    /// Convenience overload — defaults `signal` to `nil` for callers that don't need
    /// cancellation.
    func getSuggestions(lines: [String], cursorLine: Int, cursorCol: Int) -> (items: [AutocompleteItem], prefix: String)? {
        getSuggestions(lines: lines, cursorLine: cursorLine, cursorCol: cursorCol, signal: nil)
    }
}

/// Autocomplete provider that combines slash commands and file suggestions.
public final class CombinedAutocompleteProvider: AutocompleteProvider {
    private let commands: [Command]
    private let basePath: String
    private let fdPath: String?

    private enum Command {
        case slash(SlashCommand)
        case item(AutocompleteItem)

        var name: String {
            switch self {
            case .slash(let command):
                return command.name
            case .item(let item):
                return item.value
            }
        }

        var label: String {
            switch self {
            case .slash(let command):
                return command.name
            case .item(let item):
                return item.label
            }
        }

        var description: String? {
            switch self {
            case .slash(let command):
                return command.description
            case .item(let item):
                return item.description
            }
        }

        var argumentCompletions: ((String) -> [AutocompleteItem]?)? {
            switch self {
            case .slash(let command):
                return command.getArgumentCompletions
            case .item:
                return nil
            }
        }
    }

    /// Create a combined provider with commands, static items, and file lookup settings.
    public init(commands: [SlashCommand] = [], items: [AutocompleteItem] = [], basePath: String = FileManager.default.currentDirectoryPath, fdPath: String? = nil) {
        self.commands = commands.map { .slash($0) } + items.map { .item($0) }
        self.basePath = basePath
        self.fdPath = fdPath
    }

    /// Return suggestions for the current cursor position, if any.
    public func getSuggestions(lines: [String], cursorLine: Int, cursorCol: Int, signal: CancellationSignal?) -> (items: [AutocompleteItem], prefix: String)? {
        if signal?.isCancelled == true { return nil }
        let currentLine = lines[safe: cursorLine] ?? ""
        let textBeforeCursor = currentLine.substring(from: 0, length: cursorCol)

        if let atPrefix = extractAtPrefix(textBeforeCursor) {
            let parsed = parsePathPrefix(atPrefix)
            let suggestions = getFuzzyFileSuggestions(query: parsed.rawPrefix, isQuotedPrefix: parsed.isQuotedPrefix, signal: signal)
            if signal?.isCancelled == true { return nil }
            if suggestions.isEmpty { return nil }
            return (suggestions, atPrefix)
        }

        let commandText = trimCommandStart(textBeforeCursor)
        if commandText.hasPrefix("/") {
            if let spaceIndex = commandText.firstIndex(of: " ") {
                let commandName = String(commandText[commandText.index(after: commandText.startIndex)..<spaceIndex])
                let argumentText = String(commandText[commandText.index(after: spaceIndex)...])
                guard let command = commands.first(where: { $0.name == commandName }), let completions = command.argumentCompletions else {
                    return nil
                }
                guard let suggestions = completions(argumentText), !suggestions.isEmpty else {
                    return nil
                }
                return (suggestions, argumentText)
            } else {
                let prefix = String(commandText.dropFirst())
                let bareNameMatches = fuzzyFilter(commands, query: prefix) { command in
                    command.name.hasPrefix("skill:") ? String(command.name.dropFirst("skill:".count)) : command.name
                }
                let bareNameMatchNames = Set(bareNameMatches.map(\.name))
                let fullNameOnlyMatches = fuzzyFilter(
                    commands.filter { $0.name.hasPrefix("skill:") && !bareNameMatchNames.contains($0.name) },
                    query: prefix
                ) { $0.name }
                let filtered = bareNameMatches + fullNameOnlyMatches
                if filtered.isEmpty { return nil }
                let items = filtered.map { command in
                    AutocompleteItem(value: command.name, label: command.label, description: command.description)
                }
                return (items, commandText)
            }
        }

        if let pathPrefix = extractPathPrefix(textBeforeCursor, forceExtract: false) {
            let suggestions = getFileSuggestions(prefix: pathPrefix)
            if suggestions.isEmpty { return nil }

            if suggestions.count == 1, suggestions[0].value == pathPrefix, !pathPrefix.hasSuffix("/") {
                return (suggestions, pathPrefix)
            }

            return (suggestions, pathPrefix)
        }

        return nil
    }

    /// Apply a suggestion and return updated text and cursor.
    public func applyCompletion(lines: [String], cursorLine: Int, cursorCol: Int, item: AutocompleteItem, prefix: String) -> (lines: [String], cursorLine: Int, cursorCol: Int) {
        let currentLine = lines[safe: cursorLine] ?? ""
        let beforePrefix = currentLine.substring(from: 0, length: max(0, cursorCol - prefix.count))
        let afterCursor = currentLine.substring(from: cursorCol, length: max(0, currentLine.count - cursorCol))

        let isQuotedPrefix = prefix.hasPrefix("\"") || prefix.hasPrefix("@\"")
        let hasLeadingQuoteAfterCursor = afterCursor.hasPrefix("\"")
        let hasTrailingQuoteInItem = item.value.hasSuffix("\"")
        let adjustedAfterCursor = isQuotedPrefix && hasTrailingQuoteInItem && hasLeadingQuoteAfterCursor
            ? String(afterCursor.dropFirst())
            : afterCursor

        let isSlashCommand = prefix.hasPrefix("/") && trimCommandStart(beforePrefix).isEmpty && !prefix.dropFirst().contains("/")
        if isSlashCommand {
            let newLine = "\(beforePrefix)/\(item.value) \(adjustedAfterCursor)"
            var newLines = lines
            newLines[cursorLine] = newLine
            return (newLines, cursorLine, beforePrefix.count + item.value.count + 2)
        }

        if prefix.hasPrefix("@") {
            let isDirectory = item.label.hasSuffix("/")
            let suffix = isDirectory ? "" : " "
            let newLine = "\(beforePrefix)\(item.value)\(suffix)\(adjustedAfterCursor)"
            var newLines = lines
            newLines[cursorLine] = newLine
            let cursorOffset = isDirectory && hasTrailingQuoteInItem ? item.value.count - 1 : item.value.count
            return (newLines, cursorLine, beforePrefix.count + cursorOffset + suffix.count)
        }

        let textBeforeCursor = currentLine.prefixCharacters(cursorCol)
        if textBeforeCursor.contains("/") && textBeforeCursor.contains(" ") {
            let newLine = beforePrefix + item.value + adjustedAfterCursor
            var newLines = lines
            newLines[cursorLine] = newLine
            let isDirectory = item.label.hasSuffix("/")
            let cursorOffset = isDirectory && hasTrailingQuoteInItem ? item.value.count - 1 : item.value.count
            return (newLines, cursorLine, beforePrefix.count + cursorOffset)
        }

        let newLine = beforePrefix + item.value + adjustedAfterCursor
        var newLines = lines
        newLines[cursorLine] = newLine
        let isDirectory = item.label.hasSuffix("/")
        let cursorOffset = isDirectory && hasTrailingQuoteInItem ? item.value.count - 1 : item.value.count
        return (newLines, cursorLine, beforePrefix.count + cursorOffset)
    }

    /// Force file suggestions even when the prefix is not obviously a path.
    public func getForceFileSuggestions(lines: [String], cursorLine: Int, cursorCol: Int) -> (items: [AutocompleteItem], prefix: String)? {
        let currentLine = lines[safe: cursorLine] ?? ""
        let textBeforeCursor = currentLine.substring(from: 0, length: cursorCol)

        if textBeforeCursor.trimmingCharacters(in: .whitespaces).hasPrefix("/") && !textBeforeCursor.trimmingCharacters(in: .whitespaces).contains(" ") {
            return nil
        }

        guard let pathPrefix = extractPathPrefix(textBeforeCursor, forceExtract: true) else {
            return nil
        }

        let suggestions = getFileSuggestions(prefix: pathPrefix)
        if suggestions.isEmpty { return nil }
        return (suggestions, pathPrefix)
    }

    /// Return whether file completion should trigger for the current context.
    public func shouldTriggerFileCompletion(lines: [String], cursorLine: Int, cursorCol: Int) -> Bool {
        let currentLine = lines[safe: cursorLine] ?? ""
        let textBeforeCursor = currentLine.substring(from: 0, length: cursorCol)
        if textBeforeCursor.trimmingCharacters(in: .whitespaces).hasPrefix("/") && !textBeforeCursor.trimmingCharacters(in: .whitespaces).contains(" ") {
            return false
        }
        return true
    }

    private func extractAtPrefix(_ text: String) -> String? {
        if let quoted = extractQuotedPrefix(text), quoted.hasPrefix("@\"") {
            return quoted
        }

        let lastDelimiterIndex = findLastDelimiter(text)
        let token = stripLeadingWrappers(lastDelimiterIndex == -1 ? text : substring(text, from: lastDelimiterIndex + 1))
        return token.hasPrefix("@") ? token : nil
    }

    private func extractPathPrefix(_ text: String, forceExtract: Bool) -> String? {
        if let quoted = extractQuotedPrefix(text) {
            return quoted
        }

        let lastDelimiterIndex = findLastDelimiter(text)
        let pathPrefix = stripLeadingWrappers(lastDelimiterIndex == -1 ? text : substring(text, from: lastDelimiterIndex + 1))

        if forceExtract {
            return pathPrefix
        }

        if pathPrefix.contains("/") || pathPrefix.hasPrefix(".") || pathPrefix.hasPrefix("~/") {
            return pathPrefix
        }

        if pathPrefix.isEmpty && !text.isEmpty && text.last.map(isAutocompleteSeparator) == true {
            return pathPrefix
        }

        return nil
    }

    private func expandHomePath(_ path: String) -> String {
        if path.hasPrefix("~/") {
            let expanded = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(String(path.dropFirst(2))).path
            if path.hasSuffix("/") && !expanded.hasSuffix("/") {
                return expanded + "/"
            }
            return expanded
        } else if path == "~" {
            return FileManager.default.homeDirectoryForCurrentUser.path
        }
        return path
    }

    private func resolveScopedFuzzyQuery(_ rawQuery: String) -> (baseDir: String, query: String, displayBase: String)? {
        guard let slashIndex = rawQuery.lastIndex(of: "/") else { return nil }
        let baseEnd = rawQuery.index(after: slashIndex)
        let displayBase = String(rawQuery[..<baseEnd])
        let query = String(rawQuery[baseEnd...])

        let baseDir: String
        if displayBase.hasPrefix("~/") {
            baseDir = expandHomePath(displayBase)
        } else if displayBase.hasPrefix("/") {
            baseDir = displayBase
        } else {
            baseDir = joinPath(basePath, displayBase)
        }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: baseDir, isDirectory: &isDirectory), isDirectory.boolValue else {
            return nil
        }

        return (baseDir: baseDir, query: query, displayBase: displayBase)
    }

    private func scopedPathForDisplay(displayBase: String, relativePath: String) -> String {
        if displayBase == "/" {
            return "/\(relativePath)"
        }
        return "\(displayBase)\(relativePath)"
    }

    private func getFileSuggestions(prefix: String) -> [AutocompleteItem] {
        do {
            let parsed = parsePathPrefix(prefix)
            var searchDir = ""
            var searchPrefix = ""
            var expandedPrefix = parsed.rawPrefix

            if expandedPrefix.hasPrefix("~") {
                expandedPrefix = expandHomePath(expandedPrefix)
            }

            let isRootPrefix =
                parsed.rawPrefix.isEmpty ||
                parsed.rawPrefix == "./" ||
                parsed.rawPrefix == "../" ||
                parsed.rawPrefix == "~" ||
                parsed.rawPrefix == "~/" ||
                parsed.rawPrefix == "/" ||
                (parsed.isAtPrefix && parsed.rawPrefix.isEmpty)

            if isRootPrefix {
                if parsed.rawPrefix.hasPrefix("~") || expandedPrefix.hasPrefix("/") {
                    searchDir = expandedPrefix
                } else {
                    searchDir = joinPath(basePath, expandedPrefix)
                }
                searchPrefix = ""
            } else if parsed.rawPrefix.hasSuffix("/") {
                if parsed.rawPrefix.hasPrefix("~") || expandedPrefix.hasPrefix("/") {
                    searchDir = expandedPrefix
                } else {
                    searchDir = joinPath(basePath, expandedPrefix)
                }
                searchPrefix = ""
            } else {
                let dir = dirname(expandedPrefix)
                let file = basename(expandedPrefix)
                if parsed.rawPrefix.hasPrefix("~") || expandedPrefix.hasPrefix("/") {
                    searchDir = dir
                } else {
                    searchDir = joinPath(basePath, dir)
                }
                searchPrefix = file
            }

            let entries = try FileManager.default.contentsOfDirectory(atPath: searchDir)
            var suggestions: [AutocompleteItem] = []

            for entry in entries {
                if !entry.lowercased().hasPrefix(searchPrefix.lowercased()) {
                    continue
                }

                let fullPath = joinPath(searchDir, entry)
                var isDirFlag: ObjCBool = false
                guard FileManager.default.fileExists(atPath: fullPath, isDirectory: &isDirFlag) else {
                    continue
                }

                let isDirectory = isDirFlag.boolValue
                let displayPrefix = parsed.rawPrefix
                var relativePath = ""

                if displayPrefix.hasSuffix("/") {
                    relativePath = displayPrefix + entry
                } else if displayPrefix.contains("/") {
                    if displayPrefix.hasPrefix("~/") {
                        let homeRelativeDir = String(displayPrefix.dropFirst(2))
                        let dir = dirname(homeRelativeDir)
                        relativePath = "~/" + (dir == "." ? entry : joinPath(dir, entry))
                    } else if displayPrefix.hasPrefix("/") {
                        let dir = dirname(displayPrefix)
                        relativePath = dir == "/" ? "/\(entry)" : "\(dir)/\(entry)"
                    } else {
                        let dir = dirname(displayPrefix)
                        let joined = joinPath(dir, entry)
                        // Preserve ./ prefix when the user typed it explicitly
                        if displayPrefix.hasPrefix("./") && !joined.hasPrefix("./") {
                            relativePath = "./" + joined
                        } else {
                            relativePath = joined
                        }
                    }
                } else {
                    if displayPrefix.hasPrefix("~") {
                        relativePath = "~/" + entry
                    } else {
                        relativePath = entry
                    }
                }

                let pathValue = isDirectory ? "\(relativePath)/" : relativePath
                let value = buildCompletionValue(pathValue, isAtPrefix: parsed.isAtPrefix, isQuotedPrefix: parsed.isQuotedPrefix)
                let label = entry + (isDirectory ? "/" : "")
                suggestions.append(AutocompleteItem(value: value, label: label, description: nil))
            }

            suggestions.sort { a, b in
                let aIsDir = a.label.hasSuffix("/")
                let bIsDir = b.label.hasSuffix("/")
                if aIsDir != bIsDir {
                    return aIsDir
                }
                return a.label.localizedCaseInsensitiveCompare(b.label) == .orderedAscending
            }

            return suggestions
        } catch {
            return []
        }
    }

    private func scoreEntry(filePath: String, query: String, isDirectory: Bool) -> Int {
        let fileName = basename(filePath)
        let lowerFileName = fileName.lowercased()
        let lowerQuery = query.lowercased()
        var score = 0

        if lowerFileName == lowerQuery {
            score = 100
        } else if lowerFileName.hasPrefix(lowerQuery) {
            score = 80
        } else if lowerFileName.contains(lowerQuery) {
            score = 50
        } else {
            // v0.68.0: only fall back to full-path matching when the query itself contains a
            // path separator (e.g. `dir/file`). Plain queries like `plan` should not score
            // against parent worktree/cwd path fragments — that crowds out real results when
            // the cwd happens to contain the query text.
            if lowerQuery.contains("/"), filePath.lowercased().contains(lowerQuery) {
                score = 30
            }
        }

        if isDirectory && score > 0 {
            score += 10
        }

        return score
    }

    private func getFuzzyFileSuggestions(query: String, isQuotedPrefix: Bool, signal: CancellationSignal? = nil) -> [AutocompleteItem] {
        guard let fdPath, !fdPath.isEmpty else {
            return []
        }
        if signal?.isCancelled == true { return [] }

        let scopedQuery = resolveScopedFuzzyQuery(query)
        let fdBaseDir = scopedQuery?.baseDir ?? basePath
        let fdQuery = scopedQuery?.query ?? query
        let baseEntries = walkDirectoryWithFd(baseDir: fdBaseDir, fdPath: fdPath, query: fdQuery, maxResults: 100, maxDepth: 1)
        let recursiveEntries = walkDirectoryWithFd(baseDir: fdBaseDir, fdPath: fdPath, query: fdQuery, maxResults: 100)
        var seen = Set(baseEntries.map { $0.path })
        let entries = baseEntries + recursiveEntries.filter { seen.insert($0.path).inserted }
        if signal?.isCancelled == true { return [] }
        let scored = entries
            .map { entry in
                (entry: entry, score: fdQuery.isEmpty ? 1 : scoreEntry(filePath: entry.path, query: fdQuery, isDirectory: entry.isDirectory))
            }
            .filter { $0.score > 0 }
            .sorted { a, b in
                if a.score != b.score { return a.score > b.score }
                let aDepth = a.entry.path.replacingOccurrences(of: "\\", with: "/").split(separator: "/").count
                let bDepth = b.entry.path.replacingOccurrences(of: "\\", with: "/").split(separator: "/").count
                if aDepth != bDepth { return aDepth < bDepth }
                if a.entry.path.utf16.count != b.entry.path.utf16.count { return a.entry.path.utf16.count < b.entry.path.utf16.count }
                return a.entry.path.localizedCompare(b.entry.path) == .orderedAscending
            }
            .prefix(20)
        if signal?.isCancelled == true { return [] }

        return scored.map { scoredEntry in
            let entryPath = scoredEntry.entry.path
            let isDirectory = scoredEntry.entry.isDirectory
            let pathWithoutSlash = isDirectory && entryPath.hasSuffix("/") ? String(entryPath.dropLast()) : entryPath
            let displayPath = if let scopedQuery {
                scopedPathForDisplay(displayBase: scopedQuery.displayBase, relativePath: pathWithoutSlash)
            } else {
                pathWithoutSlash
            }
            let entryName = basename(pathWithoutSlash)
            let completionPath = isDirectory ? "\(displayPath)/" : displayPath
            let value = buildCompletionValue(completionPath, isAtPrefix: true, isQuotedPrefix: isQuotedPrefix)
            return AutocompleteItem(value: value, label: entryName + (isDirectory ? "/" : ""), description: displayPath)
        }
    }
}

private func joinPath(_ base: String, _ component: String) -> String {
    let ns = base as NSString
    return ns.appendingPathComponent(component)
}

private func dirname(_ path: String) -> String {
    return (path as NSString).deletingLastPathComponent
}

private func basename(_ path: String) -> String {
    return (path as NSString).lastPathComponent
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        guard index >= 0 && index < count else { return nil }
        return self[index]
    }
}
