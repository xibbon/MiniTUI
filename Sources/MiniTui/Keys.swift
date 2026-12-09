import Foundation

public typealias KeyId = String

/// SAFETY: the boolean value is accessed only while holding `lock`.
private final class LockedBool: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Bool

    init(_ value: Bool) {
        self.value = value
    }

    func get() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set(_ newValue: Bool) {
        lock.lock()
        value = newValue
        lock.unlock()
    }
}

private let kittyProtocolState = LockedBool(false)

/// Return true when running locally inside Windows Terminal (WT_SESSION set, no SSH session).
/// In this environment, raw 0x08 (BS) means Ctrl+Backspace, not plain Backspace.
private func isWindowsTerminalLocal() -> Bool {
    let env = ProcessInfo.processInfo.environment
    guard env["WT_SESSION"] != nil else { return false }
    if env["SSH_CLIENT"] != nil || env["SSH_TTY"] != nil || env["SSH_CONNECTION"] != nil {
        return false
    }
    return true
}

/// Set whether Kitty keyboard protocol is active.
public func setKittyProtocolActive(_ active: Bool) {
    kittyProtocolState.set(active)
}

/// Return true when Kitty keyboard protocol is active.
public func isKittyProtocolActive() -> Bool {
    return kittyProtocolState.get()
}

/// Helper for building key identifiers with autocomplete.
public enum Key {
    // Special keys
    public static let escape: KeyId = "escape"
    public static let esc: KeyId = "esc"
    public static let enter: KeyId = "enter"
    public static let `return`: KeyId = "return"
    public static let tab: KeyId = "tab"
    public static let space: KeyId = "space"
    public static let backspace: KeyId = "backspace"
    public static let delete: KeyId = "delete"
    public static let home: KeyId = "home"
    public static let end: KeyId = "end"
    public static let pageUp: KeyId = "pageUp"
    public static let pageDown: KeyId = "pageDown"
    public static let up: KeyId = "up"
    public static let down: KeyId = "down"
    public static let left: KeyId = "left"
    public static let right: KeyId = "right"

    // Symbol keys
    public static let backtick: KeyId = "`"
    public static let hyphen: KeyId = "-"
    public static let equals: KeyId = "="
    public static let leftbracket: KeyId = "["
    public static let rightbracket: KeyId = "]"
    public static let backslash: KeyId = "\\"
    public static let semicolon: KeyId = ";"
    public static let quote: KeyId = "'"
    public static let comma: KeyId = ","
    public static let period: KeyId = "."
    public static let slash: KeyId = "/"
    public static let exclamation: KeyId = "!"
    public static let at: KeyId = "@"
    public static let hash: KeyId = "#"
    public static let dollar: KeyId = "$"
    public static let percent: KeyId = "%"
    public static let caret: KeyId = "^"
    public static let ampersand: KeyId = "&"
    public static let asterisk: KeyId = "*"
    public static let leftparen: KeyId = "("
    public static let rightparen: KeyId = ")"
    public static let underscore: KeyId = "_"
    public static let plus: KeyId = "+"
    public static let pipe: KeyId = "|"
    public static let tilde: KeyId = "~"
    public static let leftbrace: KeyId = "{"
    public static let rightbrace: KeyId = "}"
    public static let colon: KeyId = ":"
    public static let lessthan: KeyId = "<"
    public static let greaterthan: KeyId = ">"
    public static let question: KeyId = "?"

    // Single modifiers
    public static func ctrl(_ key: KeyId) -> KeyId { "ctrl+\(key)" }
    public static func shift(_ key: KeyId) -> KeyId { "shift+\(key)" }
    public static func alt(_ key: KeyId) -> KeyId { "alt+\(key)" }

    // Combined modifiers
    public static func ctrlShift(_ key: KeyId) -> KeyId { "ctrl+shift+\(key)" }
    public static func shiftCtrl(_ key: KeyId) -> KeyId { "shift+ctrl+\(key)" }
    public static func ctrlAlt(_ key: KeyId) -> KeyId { "ctrl+alt+\(key)" }
    public static func altCtrl(_ key: KeyId) -> KeyId { "alt+ctrl+\(key)" }
    public static func shiftAlt(_ key: KeyId) -> KeyId { "shift+alt+\(key)" }
    public static func altShift(_ key: KeyId) -> KeyId { "alt+shift+\(key)" }

    // Triple modifiers
    public static func ctrlShiftAlt(_ key: KeyId) -> KeyId { "ctrl+shift+alt+\(key)" }
}

private let symbolKeys: Set<String> = [
    "`",
    "-",
    "=",
    "[",
    "]",
    "\\",
    ";",
    "'",
    ",",
    ".",
    "/",
    "!",
    "@",
    "#",
    "$",
    "%",
    "^",
    "&",
    "*",
    "(",
    ")",
    "_",
    "+",
    "|",
    "~",
    "{",
    "}",
    ":",
    "<",
    ">",
    "?",
]

private let shiftedSymbolKeys = Set("~!@#$%^&*()_+|{}:<>?".map(String.init))

// Legacy key sequences for various terminals
private let legacyKeySequences: [String: [String]] = [
    "up": ["\u{001B}[A", "\u{001B}OA"],
    "down": ["\u{001B}[B", "\u{001B}OB"],
    "right": ["\u{001B}[C", "\u{001B}OC"],
    "left": ["\u{001B}[D", "\u{001B}OD"],
    "home": ["\u{001B}[H", "\u{001B}OH", "\u{001B}[1~", "\u{001B}[7~"],
    "end": ["\u{001B}[F", "\u{001B}OF", "\u{001B}[4~", "\u{001B}[8~"],
    "insert": ["\u{001B}[2~"],
    "delete": ["\u{001B}[3~"],
    "pageUp": ["\u{001B}[5~", "\u{001B}[[5~"],
    "pageDown": ["\u{001B}[6~", "\u{001B}[[6~"],
    "clear": ["\u{001B}[E", "\u{001B}OE"],
    "f1": ["\u{001B}OP", "\u{001B}[11~", "\u{001B}[[A"],
    "f2": ["\u{001B}OQ", "\u{001B}[12~", "\u{001B}[[B"],
    "f3": ["\u{001B}OR", "\u{001B}[13~", "\u{001B}[[C"],
    "f4": ["\u{001B}OS", "\u{001B}[14~", "\u{001B}[[D"],
    "f5": ["\u{001B}[15~", "\u{001B}[[E"],
    "f6": ["\u{001B}[17~"],
    "f7": ["\u{001B}[18~"],
    "f8": ["\u{001B}[19~"],
    "f9": ["\u{001B}[20~"],
    "f10": ["\u{001B}[21~"],
    "f11": ["\u{001B}[23~"],
    "f12": ["\u{001B}[24~"],
]

// rxvt-style shift modifier sequences
private let legacyShiftSequences: [String: [String]] = [
    "up": ["\u{001B}[a"],
    "down": ["\u{001B}[b"],
    "right": ["\u{001B}[c"],
    "left": ["\u{001B}[d"],
    "clear": ["\u{001B}[e"],
    "insert": ["\u{001B}[2$"],
    "delete": ["\u{001B}[3$"],
    "pageUp": ["\u{001B}[5$"],
    "pageDown": ["\u{001B}[6$"],
    "home": ["\u{001B}[7$"],
    "end": ["\u{001B}[8$"],
]

// rxvt-style ctrl modifier sequences
private let legacyCtrlSequences: [String: [String]] = [
    "up": ["\u{001B}Oa"],
    "down": ["\u{001B}Ob"],
    "right": ["\u{001B}Oc"],
    "left": ["\u{001B}Od"],
    "clear": ["\u{001B}Oe"],
    "insert": ["\u{001B}[2^"],
    "delete": ["\u{001B}[3^"],
    "pageUp": ["\u{001B}[5^"],
    "pageDown": ["\u{001B}[6^"],
    "home": ["\u{001B}[7^"],
    "end": ["\u{001B}[8^"],
]

// Lookup table for legacy sequences to key identifiers
private let legacySequenceKeyIds: [String: String] = [
    "\u{001B}OA": "up",
    "\u{001B}OB": "down",
    "\u{001B}OC": "right",
    "\u{001B}OD": "left",
    "\u{001B}OH": "home",
    "\u{001B}OF": "end",
    "\u{001B}[E": "clear",
    "\u{001B}OE": "clear",
    "\u{001B}Oe": "ctrl+clear",
    "\u{001B}[e": "shift+clear",
    "\u{001B}[2~": "insert",
    "\u{001B}[2$": "shift+insert",
    "\u{001B}[2^": "ctrl+insert",
    "\u{001B}[3$": "shift+delete",
    "\u{001B}[3^": "ctrl+delete",
    "\u{001B}[[5~": "pageUp",
    "\u{001B}[[6~": "pageDown",
    "\u{001B}[a": "shift+up",
    "\u{001B}[b": "shift+down",
    "\u{001B}[c": "shift+right",
    "\u{001B}[d": "shift+left",
    "\u{001B}Oa": "ctrl+up",
    "\u{001B}Ob": "ctrl+down",
    "\u{001B}Oc": "ctrl+right",
    "\u{001B}Od": "ctrl+left",
    "\u{001B}[5$": "shift+pageUp",
    "\u{001B}[6$": "shift+pageDown",
    "\u{001B}[7$": "shift+home",
    "\u{001B}[8$": "shift+end",
    "\u{001B}[5^": "ctrl+pageUp",
    "\u{001B}[6^": "ctrl+pageDown",
    "\u{001B}[7^": "ctrl+home",
    "\u{001B}[8^": "ctrl+end",
    "\u{001B}OP": "f1",
    "\u{001B}OQ": "f2",
    "\u{001B}OR": "f3",
    "\u{001B}OS": "f4",
    "\u{001B}[11~": "f1",
    "\u{001B}[12~": "f2",
    "\u{001B}[13~": "f3",
    "\u{001B}[14~": "f4",
    "\u{001B}[[A": "f1",
    "\u{001B}[[B": "f2",
    "\u{001B}[[C": "f3",
    "\u{001B}[[D": "f4",
    "\u{001B}[[E": "f5",
    "\u{001B}[15~": "f5",
    "\u{001B}[17~": "f6",
    "\u{001B}[18~": "f7",
    "\u{001B}[19~": "f8",
    "\u{001B}[20~": "f9",
    "\u{001B}[21~": "f10",
    "\u{001B}[23~": "f11",
    "\u{001B}[24~": "f12",
    "\u{001B}b": "alt+left",
    "\u{001B}f": "alt+right",
    "\u{001B}p": "alt+up",
    "\u{001B}n": "alt+down",
]

private func matchesLegacySequence(_ data: String, _ sequences: [String]) -> Bool {
    return sequences.contains(data)
}

private func matchesLegacyModifierSequence(_ data: String, _ key: String, _ modifier: Int) -> Bool {
    if modifier == Modifiers.shift {
        if let sequences = legacyShiftSequences[key] {
            return matchesLegacySequence(data, sequences)
        }
    }
    if modifier == Modifiers.ctrl {
        if let sequences = legacyCtrlSequences[key] {
            return matchesLegacySequence(data, sequences)
        }
    }
    return false
}

private enum Modifiers {
    static let shift = 1
    static let alt = 2
    static let ctrl = 4
    /// v0.67.2: Kitty CSI-u super modifier bit.
    static let superKey = 8
}

private let lockMask = 64 + 128

private enum Codepoints {
    static let escape = 27
    static let tab = 9
    static let enter = 13
    static let space = 32
    static let backspace = 127
    static let kpEnter = 57414
}

private enum ArrowCodepoints {
    static let up = -1
    static let down = -2
    static let right = -3
    static let left = -4
}

private enum FunctionalCodepoints {
    static let delete = -10
    static let insert = -11
    static let pageUp = -12
    static let pageDown = -13
    static let home = -14
    static let end = -15
    static let f1 = -21
    static let f12 = -32
}

/// v0.70.5: Kitty functional-key codepoints emitted by KP_* (numeric keypad) keys when
/// keypad-mode is engaged. We normalize these to their semantic equivalents (digits, arrows,
/// nav keys) so a binding for `Up` works whether the user pressed the main arrow or KP_8 with
/// num-lock off. Mirror of `KITTY_FUNCTIONAL_KEY_EQUIVALENTS` in upstream `keys.ts`.
private let kittyFunctionalKeyEquivalents: [Int: Int] = [
    57399: 48,   // KP_0 -> 0
    57400: 49,   // KP_1 -> 1
    57401: 50,   // KP_2 -> 2
    57402: 51,   // KP_3 -> 3
    57403: 52,   // KP_4 -> 4
    57404: 53,   // KP_5 -> 5
    57405: 54,   // KP_6 -> 6
    57406: 55,   // KP_7 -> 7
    57407: 56,   // KP_8 -> 8
    57408: 57,   // KP_9 -> 9
    57409: 46,   // KP_DECIMAL -> .
    57410: 47,   // KP_DIVIDE -> /
    57411: 42,   // KP_MULTIPLY -> *
    57412: 45,   // KP_SUBTRACT -> -
    57413: 43,   // KP_ADD -> +
    57415: 61,   // KP_EQUAL -> =
    57416: 44,   // KP_SEPARATOR -> ,
    57417: ArrowCodepoints.left,
    57418: ArrowCodepoints.right,
    57419: ArrowCodepoints.up,
    57420: ArrowCodepoints.down,
    57421: FunctionalCodepoints.pageUp,
    57422: FunctionalCodepoints.pageDown,
    57423: FunctionalCodepoints.home,
    57424: FunctionalCodepoints.end,
    57425: FunctionalCodepoints.insert,
    57426: FunctionalCodepoints.delete,
]

private func normalizeKittyFunctionalCodepoint(_ codepoint: Int) -> Int {
    kittyFunctionalKeyEquivalents[codepoint] ?? codepoint
}

public enum KeyEventType: String, Sendable {
    case press
    case `repeat`
    case release
}

private struct ParsedKittySequence {
    let codepoint: Int
    let shiftedKey: Int?
    let baseLayoutKey: Int?
    let modifier: Int
}

/// Return true when the Kitty key event is a key release.
public func isKeyRelease(_ data: String) -> Bool {
    if data.contains("\u{001B}[200~") {
        return false
    }
    if data.contains(":3u") || data.contains(":3~") || data.contains(":3A") || data.contains(":3B") {
        return true
    }
    if data.contains(":3C") || data.contains(":3D") || data.contains(":3H") || data.contains(":3F")
        || data.contains(":3P") || data.contains(":3Q") || data.contains(":3S") {
        return true
    }
    return false
}

/// Return true when the Kitty key event is a key repeat.
public func isKeyRepeat(_ data: String) -> Bool {
    if data.contains("\u{001B}[200~") {
        return false
    }
    if data.contains(":2u") || data.contains(":2~") || data.contains(":2A") || data.contains(":2B") {
        return true
    }
    if data.contains(":2C") || data.contains(":2D") || data.contains(":2H") || data.contains(":2F")
        || data.contains(":2P") || data.contains(":2Q") || data.contains(":2S") {
        return true
    }
    return false
}

/// Valid Kitty modifier bits: shift(1), alt(2), ctrl(4), super(8), hyper(16), meta(32), capslock(64), numlock(128).
private let validKittyModifierMask = 1 | 2 | 4 | 8 | 16 | 32 | 64 | 128
private let kittyCSIUPattern = #"^\x1B\[([0-9]+)(?::([0-9]*))?(?::([0-9]+))?(?:;([0-9]+))?(?::([0-9]+))?u$"#

private func parseKittySequence(_ data: String) -> ParsedKittySequence? {
    // CSI u format with alternate keys (flag 4):
    // \x1b[<codepoint>u
    // \x1b[<codepoint>;<mod>u
    // \x1b[<codepoint>;<mod>:<event>u
    // \x1b[<codepoint>:<shifted>;<mod>u
    // \x1b[<codepoint>:<shifted>:<base>;<mod>u
    // \x1b[<codepoint>::<base>;<mod>u (no shifted key, only base)
    // \x1b[<codepoint>::<base>;<mod>:<event>u
    if let match = matchRegex(kittyCSIUPattern, in: data) {
        let codepoint = Int(match[1]) ?? 0
        // Validate codepoint is in a valid Unicode range (BMP or supplementary planes, excluding surrogates)
        if codepoint > 0x10FFFF || (codepoint >= 0xD800 && codepoint <= 0xDFFF) {
            return nil
        }
        let shiftedKey: Int? = match.count > 2 && !match[2].isEmpty ? Int(match[2]) : nil
        if let sk = shiftedKey, (sk > 0x10FFFF || (sk >= 0xD800 && sk <= 0xDFFF)) {
            return nil
        }
        let baseLayoutKey: Int? = match.count > 3 && !match[3].isEmpty ? Int(match[3]) : nil
        if let bk = baseLayoutKey, (bk > 0x10FFFF || (bk >= 0xD800 && bk <= 0xDFFF)) {
            return nil
        }
        let modString = match.count > 4 && !match[4].isEmpty ? match[4] : "1"
        let modValue = Int(modString) ?? 1
        let modBits = modValue - 1
        // Reject sequences with unsupported modifier bits to avoid inserting stray characters
        if modBits != 0 && (modBits & ~validKittyModifierMask) != 0 {
            return nil
        }
        return ParsedKittySequence(codepoint: codepoint, shiftedKey: shiftedKey, baseLayoutKey: baseLayoutKey, modifier: modBits)
    }

    // Arrow keys with modifier: \x1b[1;<mod>A/B/C/D or \x1b[1;<mod>:<event>A/B/C/D
    if let match = matchRegex("^\\x1B\\[1;(\\d+)(?::(\\d+))?([ABCD])$", in: data) {
        let modValue = Int(match[1]) ?? 1
        let modBits = modValue - 1
        if modBits != 0 && (modBits & ~validKittyModifierMask) != 0 { return nil }
        let letter = match.last ?? ""
        let arrowCodes: [String: Int] = ["A": -1, "B": -2, "C": -3, "D": -4]
        if let codepoint = arrowCodes[letter] {
            return ParsedKittySequence(codepoint: codepoint, shiftedKey: nil, baseLayoutKey: nil, modifier: modBits)
        }
    }

    // Functional keys: \x1b[<num>~ or \x1b[<num>;<mod>~ or \x1b[<num>;<mod>:<event>~
    if let match = matchRegex("^\\x1B\\[(\\d+)(?:;(\\d+))?(?::(\\d+))?~$", in: data) {
        let keyNum = Int(match[1]) ?? 0
        let modString = match.count > 2 && !match[2].isEmpty ? match[2] : "1"
        let modValue = Int(modString) ?? 1
        let modBits = modValue - 1
        if modBits != 0 && (modBits & ~validKittyModifierMask) != 0 { return nil }
        let funcCodes: [Int: Int] = [
            2: FunctionalCodepoints.insert,
            3: FunctionalCodepoints.delete,
            5: FunctionalCodepoints.pageUp,
            6: FunctionalCodepoints.pageDown,
            7: FunctionalCodepoints.home,
            8: FunctionalCodepoints.end,
            11: -21, 12: -22, 13: -23, 14: -24, 15: -25,
            17: -26, 18: -27, 19: -28, 20: -29, 21: -30,
            23: -31, 24: -32,
        ]
        if let codepoint = funcCodes[keyNum] {
            return ParsedKittySequence(codepoint: codepoint, shiftedKey: nil, baseLayoutKey: nil, modifier: modBits)
        }
    }

    // Home/End with modifier: \x1b[1;<mod>H/F or \x1b[1;<mod>:<event>H/F
    if let match = matchRegex("^\\x1B\\[1;(\\d+)(?::(\\d+))?([HF])$", in: data) {
        let modValue = Int(match[1]) ?? 1
        let modBits = modValue - 1
        if modBits != 0 && (modBits & ~validKittyModifierMask) != 0 { return nil }
        let letter = match.last ?? ""
        let codepoint = letter == "H" ? FunctionalCodepoints.home : FunctionalCodepoints.end
        return ParsedKittySequence(codepoint: codepoint, shiftedKey: nil, baseLayoutKey: nil, modifier: modBits)
    }

    // Legacy Kitty F1/F2/F4. CSI R is a cursor position report, so F3 uses CSI 13~.
    if let match = matchRegex("^\\x1B\\[(?:1;(\\d+)(?::(\\d+))?)?([PQS])$", in: data) {
        let modValue = Int(match[1].isEmpty ? "1" : match[1]) ?? 1
        let modBits = modValue - 1
        if modBits != 0 && (modBits & ~validKittyModifierMask) != 0 { return nil }
        let codes = ["P": -21, "Q": -22, "S": -24]
        guard let codepoint = codes[match[3]] else { return nil }
        return ParsedKittySequence(codepoint: codepoint, shiftedKey: nil, baseLayoutKey: nil, modifier: modBits)
    }

    return nil
}

private func matchesKittySequence(_ data: String, expectedCodepoint: Int, expectedModifier: Int) -> Bool {
    guard let parsed = parseKittySequence(data) else {
        return false
    }

    let actualMod = parsed.modifier & ~lockMask
    let expectedMod = expectedModifier & ~lockMask

    // Keep the physical key and all its modifiers.
    let normalizedActual = normalizeKittyFunctionalCodepoint(parsed.codepoint)
    let normalizedExpected = normalizeKittyFunctionalCodepoint(expectedCodepoint)
    if actualMod == expectedMod && normalizedActual == normalizedExpected { return true }

    // Remove only the implicit Shift from the produced symbol.
    if let logical = logicalShiftedSymbol(parsed.shiftedKey, modifier: actualMod, allowedSymbols: symbolKeys),
       logical.modifier == expectedMod, logical.codepoint == normalizedExpected {
        return true
    }
    if actualMod != expectedMod { return false }

    // Alternate match: use base layout key for non-Latin keyboard layouts
    // This allows Ctrl+С (Cyrillic) to match Ctrl+c (Latin) when terminal reports
    // the base layout key (the key in standard PC-101 layout)
    if let baseLayoutKey = parsed.baseLayoutKey, baseLayoutKey == expectedCodepoint {
        let codepoint = parsed.codepoint
        let isLatinLetter = codepoint >= 97 && codepoint <= 122
        let isKnownSymbol = UnicodeScalar(codepoint).map { symbolKeys.contains(String($0)) } ?? false
        if !isLatinLetter && !isKnownSymbol {
            return true
        }
    }

    return false
}

private func matchesModifyOtherKeys(_ data: String, expectedKeycode: Int, expectedModifier: Int) -> Bool {
    guard let parsed = parseModifyOtherKeysSequence(data) else { return false }
    if parsed.codepoint == expectedKeycode && parsed.modifier == expectedModifier { return true }
    guard let logical = logicalShiftedSymbol(parsed.codepoint, modifier: parsed.modifier, allowedSymbols: shiftedSymbolKeys) else {
        return false
    }
    return logical.codepoint == expectedKeycode && logical.modifier == expectedModifier
}

private func logicalShiftedSymbol(
    _ codepoint: Int?, modifier: Int, allowedSymbols: Set<String>
) -> (codepoint: Int, modifier: Int)? {
    guard let codepoint, modifier & Modifiers.shift != 0 else { return nil }
    let normalized = normalizeKittyFunctionalCodepoint(codepoint)
    guard let scalar = UnicodeScalar(normalized), allowedSymbols.contains(String(scalar)) else { return nil }
    return (normalized, modifier & ~Modifiers.shift)
}

private struct ParsedModifyOtherKeysSequence {
    let codepoint: Int
    let modifier: Int
}

private func parseModifyOtherKeysSequence(_ data: String) -> ParsedModifyOtherKeysSequence? {
    guard let match = matchRegex(#"^\x1B\[27;([0-9]+);([0-9]+)~$"#, in: data),
          let modValue = Int(match[1]), let codepoint = Int(match[2]) else { return nil }
    return ParsedModifyOtherKeysSequence(codepoint: codepoint, modifier: modValue - 1)
}

private func rawCtrlChar(_ key: String) -> String? {
    if key == "]" { return "\u{001D}" }
    if key == "\\" { return "\u{001C}" }
    if key == "-" || key == "_" { return "\u{001F}" }  // Ctrl+- and Ctrl+_ both send 0x1F
    if key == "[" { return "\u{001B}" }
    guard let scalar = key.lowercased().unicodeScalars.first else { return nil }
    let code = Int(scalar.value) - 96
    guard code >= 0, let rawScalar = UnicodeScalar(code) else { return nil }
    return String(rawScalar)
}

private struct ParsedKeyId {
    let key: String
    let ctrl: Bool
    let shift: Bool
    let alt: Bool
    /// v0.67.2: Kitty `super` modifier bit (e.g., Cmd on macOS in Kitty).
    let superKey: Bool
}

private func parseKeyId(_ keyId: String) -> ParsedKeyId? {
    var key = keyId.lowercased()
    var modifiers: Set<String> = []
    let names = ["shift", "alt", "ctrl", "super", "cmd", "meta"]
    while let name = names.first(where: { key.hasPrefix($0 + "+") }) {
        let modifier = (name == "cmd" || name == "meta") ? "super" : name
        guard modifiers.insert(modifier).inserted else { return nil }
        key.removeFirst(name.count + 1)
    }
    guard !key.isEmpty, !key.contains("+") || key == "+" else { return nil }
    return ParsedKeyId(
        key: key,
        ctrl: modifiers.contains("ctrl"),
        shift: modifiers.contains("shift"),
        alt: modifiers.contains("alt"),
        superKey: modifiers.contains("super")
    )
}

/// Return true when input matches a key identifier (legacy or Kitty protocol).
public func matchesKey(_ data: String, _ keyId: KeyId) -> Bool {
    matchesKey(data, keyId, kittyActive: isKittyProtocolActive())
}

// An explicit mode lets tests avoid shared terminal state.
func matchesKey(_ data: String, _ keyId: KeyId, kittyActive: Bool) -> Bool {
    guard let parsed = parseKeyId(keyId) else { return false }

    let key = parsed.key
    let ctrl = parsed.ctrl
    let shift = parsed.shift
    let alt = parsed.alt
    let superKey = parsed.superKey

    var modifier = 0
    if shift { modifier |= Modifiers.shift }
    if alt { modifier |= Modifiers.alt }
    if ctrl { modifier |= Modifiers.ctrl }
    // v0.67.2: super (bit 8) — only honored under Kitty keyboard protocol.
    if superKey { modifier |= 8 }
    // Keep Super bindings limited to Kitty mode. Encoded input can use
    // Kitty sequences or modifyOtherKeys once that mode is active.
    if superKey && !kittyActive {
        return false
    }

    switch key {
    case "escape", "esc":
        if modifier != 0 { return false }
        return data == "\u{001B}"
            || matchesKittySequence(data, expectedCodepoint: Codepoints.escape, expectedModifier: 0)
            || matchesModifyOtherKeys(data, expectedKeycode: Codepoints.escape, expectedModifier: 0)
    case "space":
        if !kittyActive {
            if ctrl && !alt && !shift && data == "\u{0000}" {
                return true
            }
            if alt && !ctrl && !shift && data == "\u{001B} " {
                return true
            }
        }
        if modifier == 0 {
            return data == " "
                || matchesKittySequence(data, expectedCodepoint: Codepoints.space, expectedModifier: 0)
                || matchesModifyOtherKeys(data, expectedKeycode: Codepoints.space, expectedModifier: 0)
        }
        return matchesKittySequence(data, expectedCodepoint: Codepoints.space, expectedModifier: modifier)
            || matchesModifyOtherKeys(data, expectedKeycode: Codepoints.space, expectedModifier: modifier)
    case "tab":
        if shift && !ctrl && !alt {
            return data == "\u{001B}[Z"
                || matchesModifyOtherKeys(data, expectedKeycode: Codepoints.tab, expectedModifier: Modifiers.shift)
                || matchesKittySequence(data, expectedCodepoint: Codepoints.tab, expectedModifier: Modifiers.shift)
        }
        if modifier == 0 {
            return data == "\t"
                || matchesKittySequence(data, expectedCodepoint: Codepoints.tab, expectedModifier: 0)
                || matchesModifyOtherKeys(data, expectedKeycode: Codepoints.tab, expectedModifier: 0)
        }
        return matchesKittySequence(data, expectedCodepoint: Codepoints.tab, expectedModifier: modifier)
            || matchesModifyOtherKeys(data, expectedKeycode: Codepoints.tab, expectedModifier: modifier)
    case "enter", "return":
        if shift && !ctrl && !alt {
            if matchesKittySequence(data, expectedCodepoint: Codepoints.enter, expectedModifier: Modifiers.shift)
                || matchesKittySequence(data, expectedCodepoint: Codepoints.kpEnter, expectedModifier: Modifiers.shift) {
                return true
            }
            if matchesModifyOtherKeys(data, expectedKeycode: Codepoints.enter, expectedModifier: Modifiers.shift) {
                return true
            }
            if kittyActive {
                return data == "\u{001B}\r" || data == "\n"
            }
            return false
        }
        if alt && !ctrl && !shift {
            if matchesKittySequence(data, expectedCodepoint: Codepoints.enter, expectedModifier: Modifiers.alt)
                || matchesKittySequence(data, expectedCodepoint: Codepoints.kpEnter, expectedModifier: Modifiers.alt) {
                return true
            }
            if matchesModifyOtherKeys(data, expectedKeycode: Codepoints.enter, expectedModifier: Modifiers.alt) {
                return true
            }
            if !kittyActive {
                return data == "\u{001B}\r"
            }
            return false
        }
        if modifier == 0 {
            // When kitty is active, \n is shift+enter (handled above), so exclude it here
            if kittyActive && data == "\n" { return false }
            return data == "\r"
                || (!kittyActive && data == "\n")
                || data == "\u{001B}OM"
                || matchesKittySequence(data, expectedCodepoint: Codepoints.enter, expectedModifier: 0)
                || matchesKittySequence(data, expectedCodepoint: Codepoints.kpEnter, expectedModifier: 0)
                || matchesModifyOtherKeys(data, expectedKeycode: Codepoints.enter, expectedModifier: 0)
        }
        return matchesKittySequence(data, expectedCodepoint: Codepoints.enter, expectedModifier: modifier)
            || matchesKittySequence(data, expectedCodepoint: Codepoints.kpEnter, expectedModifier: modifier)
            || matchesModifyOtherKeys(data, expectedKeycode: Codepoints.enter, expectedModifier: modifier)
    case "backspace":
        let wtLocal = isWindowsTerminalLocal()
        if alt && !ctrl && !shift {
            if data == "\u{001B}\u{007F}" { return true }
            // \x1b + 0x08: in WT local this is alt+ctrl+backspace, not alt+backspace
            if !wtLocal && data == "\u{001B}\u{0008}" { return true }
            return matchesKittySequence(data, expectedCodepoint: Codepoints.backspace, expectedModifier: Modifiers.alt)
                || matchesModifyOtherKeys(data, expectedKeycode: Codepoints.backspace, expectedModifier: Modifiers.alt)
        }
        if ctrl && !alt && !shift {
            // In Windows Terminal (local), raw 0x08 means Ctrl+Backspace
            if wtLocal && data == "\u{0008}" { return true }
            return matchesKittySequence(data, expectedCodepoint: Codepoints.backspace, expectedModifier: Modifiers.ctrl)
                || matchesModifyOtherKeys(data, expectedKeycode: Codepoints.backspace, expectedModifier: Modifiers.ctrl)
        }
        if modifier == 0 {
            if data == "\u{007F}" { return true }
            // 0x08: plain Backspace only when NOT in Windows Terminal local session
            if !wtLocal && data == "\u{0008}" { return true }
            return matchesKittySequence(data, expectedCodepoint: Codepoints.backspace, expectedModifier: 0)
                || matchesModifyOtherKeys(data, expectedKeycode: Codepoints.backspace, expectedModifier: 0)
        }
        return matchesKittySequence(data, expectedCodepoint: Codepoints.backspace, expectedModifier: modifier)
            || matchesModifyOtherKeys(data, expectedKeycode: Codepoints.backspace, expectedModifier: modifier)
    case "insert":
        if modifier == 0 {
            if let seqs = legacyKeySequences["insert"], matchesLegacySequence(data, seqs) {
                return true
            }
            return matchesKittySequence(data, expectedCodepoint: FunctionalCodepoints.insert, expectedModifier: 0)
        }
        if matchesLegacyModifierSequence(data, "insert", modifier) {
            return true
        }
        return matchesKittySequence(data, expectedCodepoint: FunctionalCodepoints.insert, expectedModifier: modifier)
    case "delete":
        if modifier == 0 {
            if let seqs = legacyKeySequences["delete"], matchesLegacySequence(data, seqs) {
                return true
            }
            return matchesKittySequence(data, expectedCodepoint: FunctionalCodepoints.delete, expectedModifier: 0)
        }
        if matchesLegacyModifierSequence(data, "delete", modifier) {
            return true
        }
        return matchesKittySequence(data, expectedCodepoint: FunctionalCodepoints.delete, expectedModifier: modifier)
    case "clear":
        if modifier == 0 {
            if let seqs = legacyKeySequences["clear"], matchesLegacySequence(data, seqs) {
                return true
            }
        }
        return matchesLegacyModifierSequence(data, "clear", modifier)
    case "home":
        if modifier == 0 {
            if let seqs = legacyKeySequences["home"], matchesLegacySequence(data, seqs) {
                return true
            }
            return matchesKittySequence(data, expectedCodepoint: FunctionalCodepoints.home, expectedModifier: 0)
        }
        if matchesLegacyModifierSequence(data, "home", modifier) {
            return true
        }
        return matchesKittySequence(data, expectedCodepoint: FunctionalCodepoints.home, expectedModifier: modifier)
    case "end":
        if modifier == 0 {
            if let seqs = legacyKeySequences["end"], matchesLegacySequence(data, seqs) {
                return true
            }
            return matchesKittySequence(data, expectedCodepoint: FunctionalCodepoints.end, expectedModifier: 0)
        }
        if matchesLegacyModifierSequence(data, "end", modifier) {
            return true
        }
        return matchesKittySequence(data, expectedCodepoint: FunctionalCodepoints.end, expectedModifier: modifier)
    case "pageup":
        if modifier == 0 {
            if let seqs = legacyKeySequences["pageUp"], matchesLegacySequence(data, seqs) {
                return true
            }
            return matchesKittySequence(data, expectedCodepoint: FunctionalCodepoints.pageUp, expectedModifier: 0)
        }
        if matchesLegacyModifierSequence(data, "pageUp", modifier) {
            return true
        }
        return matchesKittySequence(data, expectedCodepoint: FunctionalCodepoints.pageUp, expectedModifier: modifier)
    case "pagedown":
        if modifier == 0 {
            if let seqs = legacyKeySequences["pageDown"], matchesLegacySequence(data, seqs) {
                return true
            }
            return matchesKittySequence(data, expectedCodepoint: FunctionalCodepoints.pageDown, expectedModifier: 0)
        }
        if matchesLegacyModifierSequence(data, "pageDown", modifier) {
            return true
        }
        return matchesKittySequence(data, expectedCodepoint: FunctionalCodepoints.pageDown, expectedModifier: modifier)
    case "up":
        if alt && !ctrl && !shift {
            return data == "\u{001B}p" || matchesKittySequence(data, expectedCodepoint: ArrowCodepoints.up, expectedModifier: Modifiers.alt)
        }
        if modifier == 0 {
            if let seqs = legacyKeySequences["up"], matchesLegacySequence(data, seqs) {
                return true
            }
            return matchesKittySequence(data, expectedCodepoint: ArrowCodepoints.up, expectedModifier: 0)
        }
        if matchesLegacyModifierSequence(data, "up", modifier) {
            return true
        }
        return matchesKittySequence(data, expectedCodepoint: ArrowCodepoints.up, expectedModifier: modifier)
    case "down":
        if alt && !ctrl && !shift {
            return data == "\u{001B}n" || matchesKittySequence(data, expectedCodepoint: ArrowCodepoints.down, expectedModifier: Modifiers.alt)
        }
        if modifier == 0 {
            if let seqs = legacyKeySequences["down"], matchesLegacySequence(data, seqs) {
                return true
            }
            return matchesKittySequence(data, expectedCodepoint: ArrowCodepoints.down, expectedModifier: 0)
        }
        if matchesLegacyModifierSequence(data, "down", modifier) {
            return true
        }
        return matchesKittySequence(data, expectedCodepoint: ArrowCodepoints.down, expectedModifier: modifier)
    case "left":
        if alt && !ctrl && !shift {
            return data == "\u{001B}[1;3D"
                || (!kittyActive && (data == "\u{001B}B" || data == "\u{001B}b"))
                || matchesKittySequence(data, expectedCodepoint: ArrowCodepoints.left, expectedModifier: Modifiers.alt)
        }
        if ctrl && !alt && !shift {
            return data == "\u{001B}[1;5D"
                || matchesLegacyModifierSequence(data, "left", Modifiers.ctrl)
                || matchesKittySequence(data, expectedCodepoint: ArrowCodepoints.left, expectedModifier: Modifiers.ctrl)
        }
        if modifier == 0 {
            if let seqs = legacyKeySequences["left"], matchesLegacySequence(data, seqs) {
                return true
            }
            return matchesKittySequence(data, expectedCodepoint: ArrowCodepoints.left, expectedModifier: 0)
        }
        if matchesLegacyModifierSequence(data, "left", modifier) {
            return true
        }
        return matchesKittySequence(data, expectedCodepoint: ArrowCodepoints.left, expectedModifier: modifier)
    case "right":
        if alt && !ctrl && !shift {
            return data == "\u{001B}[1;3C"
                || (!kittyActive && (data == "\u{001B}F" || data == "\u{001B}f"))
                || matchesKittySequence(data, expectedCodepoint: ArrowCodepoints.right, expectedModifier: Modifiers.alt)
        }
        if ctrl && !alt && !shift {
            return data == "\u{001B}[1;5C"
                || matchesLegacyModifierSequence(data, "right", Modifiers.ctrl)
                || matchesKittySequence(data, expectedCodepoint: ArrowCodepoints.right, expectedModifier: Modifiers.ctrl)
        }
        if modifier == 0 {
            if let seqs = legacyKeySequences["right"], matchesLegacySequence(data, seqs) {
                return true
            }
            return matchesKittySequence(data, expectedCodepoint: ArrowCodepoints.right, expectedModifier: 0)
        }
        if matchesLegacyModifierSequence(data, "right", modifier) {
            return true
        }
        return matchesKittySequence(data, expectedCodepoint: ArrowCodepoints.right, expectedModifier: modifier)
    case "f1", "f2", "f3", "f4", "f5", "f6", "f7", "f8", "f9", "f10", "f11", "f12":
        if modifier == 0, let seqs = legacyKeySequences[key], matchesLegacySequence(data, seqs) {
            return true
        }
        guard let number = Int(key.dropFirst()), (1...12).contains(number) else { return false }
        return matchesKittySequence(data, expectedCodepoint: -20 - number, expectedModifier: modifier)
    default:
        break
    }

    if key.count == 1, let scalar = key.unicodeScalars.first {
        let isLetter = key >= "a" && key <= "z"
        let isDigit = key >= "0" && key <= "9"
        let isSymbol = symbolKeys.contains(key)
        if isLetter || isDigit || isSymbol {
            let codepoint = Int(scalar.value)

            if superKey {
                return matchesKittySequence(data, expectedCodepoint: codepoint, expectedModifier: modifier)
                    || matchesModifyOtherKeys(data, expectedKeycode: codepoint, expectedModifier: modifier)
            }

            if ctrl && !shift && !alt {
                if let raw = rawCtrlChar(key) {
                    if data == raw { return true }
                }
                return matchesKittySequence(data, expectedCodepoint: codepoint, expectedModifier: Modifiers.ctrl)
                    || matchesModifyOtherKeys(data, expectedKeycode: codepoint, expectedModifier: Modifiers.ctrl)
            }

            if ctrl && shift && !alt {
                let shiftedCodepoint = Int(key.uppercased().unicodeScalars.first?.value ?? scalar.value)
                return matchesKittySequence(data, expectedCodepoint: codepoint, expectedModifier: Modifiers.shift + Modifiers.ctrl)
                    || matchesModifyOtherKeys(data, expectedKeycode: shiftedCodepoint, expectedModifier: Modifiers.shift + Modifiers.ctrl)
            }

            if shift && !ctrl && !alt {
                if isLetter, data == key.uppercased() { return true }
                let shiftedCodepoint = Int(key.uppercased().unicodeScalars.first?.value ?? scalar.value)
                return matchesKittySequence(data, expectedCodepoint: codepoint, expectedModifier: Modifiers.shift)
                    || matchesModifyOtherKeys(data, expectedKeycode: shiftedCodepoint, expectedModifier: Modifiers.shift)
            }

            if ctrl && alt && !shift {
                if !kittyActive, let raw = rawCtrlChar(key), data == "\u{001B}\(raw)" {
                    return true
                }
                return matchesKittySequence(data, expectedCodepoint: codepoint, expectedModifier: Modifiers.ctrl + Modifiers.alt)
                    || matchesModifyOtherKeys(data, expectedKeycode: codepoint, expectedModifier: Modifiers.ctrl + Modifiers.alt)
            }

            if alt && !ctrl && !shift {
                if !kittyActive && (isLetter || isDigit || isSymbol) && data == "\u{001B}\(key)" { return true }
                return matchesKittySequence(data, expectedCodepoint: codepoint, expectedModifier: Modifiers.alt)
                    || matchesModifyOtherKeys(data, expectedKeycode: codepoint, expectedModifier: Modifiers.alt)
            }

            if modifier != 0 {
                return matchesKittySequence(data, expectedCodepoint: codepoint, expectedModifier: modifier)
                    || matchesModifyOtherKeys(data, expectedKeycode: codepoint, expectedModifier: modifier)
            }

            return data == key
                || matchesKittySequence(data, expectedCodepoint: codepoint, expectedModifier: 0)
                || matchesModifyOtherKeys(data, expectedKeycode: codepoint, expectedModifier: 0)
        }
    }

    return false
}

private func formatParsedKey(codepoint: Int, modifier: Int) -> KeyId? {
    let effectiveMod = modifier & ~lockMask
    var mods: [String] = []
    if (effectiveMod & Modifiers.shift) != 0 { mods.append("shift") }
    if (effectiveMod & Modifiers.ctrl) != 0 { mods.append("ctrl") }
    if (effectiveMod & Modifiers.alt) != 0 { mods.append("alt") }
    if (effectiveMod & Modifiers.superKey) != 0 { mods.append("super") }

    let normalizedCodepoint = normalizeKittyFunctionalCodepoint(codepoint)
    let keyName: String?
    switch normalizedCodepoint {
    case Codepoints.escape:
        keyName = "escape"
    case Codepoints.tab:
        keyName = "tab"
    case Codepoints.enter, Codepoints.kpEnter:
        keyName = "enter"
    case Codepoints.space:
        keyName = "space"
    case Codepoints.backspace:
        keyName = "backspace"
    case FunctionalCodepoints.delete:
        keyName = "delete"
    case FunctionalCodepoints.insert:
        keyName = "insert"
    case FunctionalCodepoints.home:
        keyName = "home"
    case FunctionalCodepoints.end:
        keyName = "end"
    case FunctionalCodepoints.pageUp:
        keyName = "pageUp"
    case FunctionalCodepoints.pageDown:
        keyName = "pageDown"
    case ArrowCodepoints.up:
        keyName = "up"
    case ArrowCodepoints.down:
        keyName = "down"
    case ArrowCodepoints.left:
        keyName = "left"
    case ArrowCodepoints.right:
        keyName = "right"
    default:
        if normalizedCodepoint >= 65 && normalizedCodepoint <= 90,
           let scalar = UnicodeScalar(normalizedCodepoint + 32) {
            keyName = String(scalar)
        } else if normalizedCodepoint >= 97 && normalizedCodepoint <= 122,
                  let scalar = UnicodeScalar(normalizedCodepoint) {
            keyName = String(scalar)
        } else if normalizedCodepoint >= 48 && normalizedCodepoint <= 57,
                  let scalar = UnicodeScalar(normalizedCodepoint) {
            keyName = String(scalar)
        } else if let scalar = UnicodeScalar(normalizedCodepoint) {
            let symbol = String(scalar)
            keyName = symbolKeys.contains(symbol) ? symbol : nil
        } else {
            keyName = nil
        }
    }

    guard let keyName else { return nil }
    return mods.isEmpty ? keyName : mods.joined(separator: "+") + "+" + keyName
}

/// Parse input data into a key identifier, if recognized.
public func parseKey(_ data: String) -> KeyId? {
    let kittyActive = isKittyProtocolActive()

    if let kitty = parseKittySequence(data) {
        if let logical = logicalShiftedSymbol(kitty.shiftedKey, modifier: kitty.modifier, allowedSymbols: symbolKeys) {
            return formatParsedKey(codepoint: logical.codepoint, modifier: logical.modifier)
        }
        let effectiveMod = kitty.modifier & ~lockMask
        var mods: [String] = []
        if (effectiveMod & Modifiers.shift) != 0 { mods.append("shift") }
        if (effectiveMod & Modifiers.ctrl) != 0 { mods.append("ctrl") }
        if (effectiveMod & Modifiers.alt) != 0 { mods.append("alt") }
        if (effectiveMod & Modifiers.superKey) != 0 { mods.append("super") }

        // When shift is held and a shifted codepoint is reported, prefer the shifted
        // character for printable keys (e.g., 'C' instead of shift+'c').
        let shiftOnly = (effectiveMod & Modifiers.shift) != 0
            && (effectiveMod & ~Modifiers.shift) == 0
        if shiftOnly, let shifted = kitty.shiftedKey,
           shifted >= 0x20, shifted <= 0x10FFFF,
           let shiftedScalar = UnicodeScalar(shifted) {
            let ch = String(shiftedScalar)
            // Return the shifted printable character directly (no "shift+" prefix)
            return ch
        }

        let isLatinLetter = kitty.codepoint >= 97 && kitty.codepoint <= 122
        let isKnownSymbol = UnicodeScalar(kitty.codepoint).map { symbolKeys.contains(String($0)) } ?? false
        // Prefer base layout key only when the codepoint is not already a recognized Latin letter or symbol.
        // This avoids remapped layouts (Dvorak/Colemak) from reporting the wrong key.
        let effectiveCodepoint = (isLatinLetter || isKnownSymbol) ? kitty.codepoint : (kitty.baseLayoutKey ?? kitty.codepoint)

        var keyName: String?
        switch effectiveCodepoint {
        case Codepoints.escape:
            keyName = "escape"
        case Codepoints.tab:
            keyName = "tab"
        case Codepoints.enter, Codepoints.kpEnter:
            keyName = "enter"
        case Codepoints.space:
            keyName = "space"
        case Codepoints.backspace:
            keyName = "backspace"
        case FunctionalCodepoints.delete:
            keyName = "delete"
        case FunctionalCodepoints.insert:
            keyName = "insert"
        case FunctionalCodepoints.home:
            keyName = "home"
        case FunctionalCodepoints.end:
            keyName = "end"
        case FunctionalCodepoints.pageUp:
            keyName = "pageUp"
        case FunctionalCodepoints.pageDown:
            keyName = "pageDown"
        case FunctionalCodepoints.f12...FunctionalCodepoints.f1:
            keyName = "f\(-20 - effectiveCodepoint)"
        case ArrowCodepoints.up:
            keyName = "up"
        case ArrowCodepoints.down:
            keyName = "down"
        case ArrowCodepoints.left:
            keyName = "left"
        case ArrowCodepoints.right:
            keyName = "right"
        default:
            if effectiveCodepoint >= 97 && effectiveCodepoint <= 122, let scalar = UnicodeScalar(effectiveCodepoint) {
                keyName = String(scalar)
            } else if effectiveCodepoint >= 48 && effectiveCodepoint <= 57, let scalar = UnicodeScalar(effectiveCodepoint) {
                keyName = String(scalar)
            } else if let scalar = UnicodeScalar(effectiveCodepoint) {
                let symbol = String(scalar)
                if symbolKeys.contains(symbol) {
                    keyName = symbol
                }
            }
        }

        if let keyName {
            return mods.isEmpty ? keyName : mods.joined(separator: "+") + "+" + keyName
        }
    }

    if let modifyOtherKeys = parseModifyOtherKeysSequence(data) {
        if let logical = logicalShiftedSymbol(modifyOtherKeys.codepoint, modifier: modifyOtherKeys.modifier, allowedSymbols: shiftedSymbolKeys) {
            return formatParsedKey(codepoint: logical.codepoint, modifier: logical.modifier)
        }
        return formatParsedKey(codepoint: modifyOtherKeys.codepoint, modifier: modifyOtherKeys.modifier)
    }

    // Mode-aware legacy sequences
    // When Kitty protocol is active, ambiguous sequences are interpreted as custom terminal mappings:
    // - \x1b\r = shift+enter (Kitty mapping), not alt+enter
    // - \n = shift+enter (Ghostty mapping)
    if kittyActive {
        if data == "\u{001B}\r" || data == "\n" { return "shift+enter" }
    }

    // Check legacy sequence lookup table (SS3 sequences, function keys, rxvt modifiers)
    if let keyId = legacySequenceKeyIds[data] {
        return keyId
    }

    if data == "\u{001B}" { return "escape" }
    if data == "\u{001C}" { return "ctrl+\\" }
    if data == "\u{001D}" { return "ctrl+]" }
    if data == "\u{001F}" { return "ctrl+-" }
    if data == "\u{001B}\u{001B}" { return "ctrl+alt+[" }
    if data == "\u{001B}\u{001C}" { return "ctrl+alt+\\" }
    if data == "\u{001B}\u{001D}" { return "ctrl+alt+]" }
    if data == "\u{001B}\u{001F}" { return "ctrl+alt+-" }
    if data == "\t" { return "tab" }
    if data == "\r" || (!kittyActive && data == "\n") || data == "\u{001B}OM" { return "enter" }
    if data == "\u{0000}" { return "ctrl+space" }
    if data == " " { return "space" }
    if data == "\u{007F}" { return "backspace" }
    if data == "\u{0008}" { return isWindowsTerminalLocal() ? "ctrl+backspace" : "backspace" }
    if data == "\u{001B}[Z" || data == "\u{001B}[27;2;9~" { return "shift+tab" }
    if !kittyActive && data == "\u{001B}\r" { return "alt+enter" }
    if !kittyActive && data == "\u{001B} " { return "alt+space" }
    if data == "\u{001B}\u{007F}" { return "alt+backspace" }
    if data == "\u{001B}\u{0008}" { return isWindowsTerminalLocal() ? "ctrl+alt+backspace" : "alt+backspace" }
    if !kittyActive && data == "\u{001B}B" { return "alt+left" }
    if !kittyActive && data == "\u{001B}F" { return "alt+right" }
    if data == "\u{001B}[A" { return "up" }
    if data == "\u{001B}[B" { return "down" }
    if data == "\u{001B}[C" { return "right" }
    if data == "\u{001B}[D" { return "left" }
    if data == "\u{001B}[H" { return "home" }
    if data == "\u{001B}[F" { return "end" }
    if data == "\u{001B}[3~" { return "delete" }
    if data == "\u{001B}[5~" { return "pageUp" }
    if data == "\u{001B}[6~" { return "pageDown" }
    if !kittyActive && data.count == 2, data.first == "\u{001B}" {
        let second = data[data.index(after: data.startIndex)]
        if let scalar = second.unicodeScalars.first {
            let code = Int(scalar.value)
            if code >= 1 && code <= 26 {
                return "ctrl+alt+" + String(UnicodeScalar(code + 96)!)
            }
            let ch = String(UnicodeScalar(code)!)
            if (code >= 97 && code <= 122) || (code >= 48 && code <= 57) || symbolKeys.contains(ch) {
                return "alt+" + ch
            }
        }
    }

    if data.count == 1, let scalar = data.unicodeScalars.first {
        let code = Int(scalar.value)
        if code >= 1 && code <= 26 {
            return "ctrl+" + String(UnicodeScalar(code + 96)!)
        }
        if code >= 32 && code <= 126 {
            return data
        }
    }

    return nil
}

private let printableModifierMask = Modifiers.shift | lockMask

private func printableText(_ codepoint: Int) -> String? {
    guard codepoint >= 32, !(127...159).contains(codepoint),
          let scalar = UnicodeScalar(codepoint) else { return nil }
    return String(scalar)
}

func decodeKittyPrintable(_ data: String) -> String? {
    guard let match = matchRegex(kittyCSIUPattern, in: data),
          let modValue = Int(match[4].isEmpty ? "1" : match[4]) else { return nil }
    let modifier = modValue - 1
    guard modifier & ~printableModifierMask == 0 else { return nil }
    // Event type 3 is a key release: it does not insert text.
    guard match[5] != "3" else { return nil }
    let hasShift = modifier & Modifiers.shift != 0
    let useShifted = hasShift && !match[2].isEmpty
    guard let codepoint = Int(useShifted ? match[2] : match[1]) else { return nil }
    let normalized = normalizeKittyFunctionalCodepoint(codepoint)
    // Kitty reserves U+E000 through U+F8FF for function keys.
    guard !(0xE000...0xF8FF).contains(normalized) else { return nil }
    guard let text = printableText(normalized) else { return nil }
    if hasShift && !useShifted {
        // Without alternate-key reporting the terminal sends only the base key. Shift on a letter
        // gives its uppercase form and Shift+Space gives a space. For other keys the shifted
        // character depends on the keyboard layout, so do not guess.
        guard let scalar = text.unicodeScalars.first else { return nil }
        if scalar.properties.changesWhenUppercased { return text.uppercased() }
        return scalar == " " ? text : nil
    }
    return text
}

/// Decode printable Kitty CSI-u or xterm modifyOtherKeys input.
public func decodePrintableKey(_ data: String) -> String? {
    if data.hasSuffix("u") { return decodeKittyPrintable(data) }
    guard data.hasSuffix("~"), let parsed = parseModifyOtherKeysSequence(data),
          parsed.modifier & ~printableModifierMask == 0 else { return nil }
    return printableText(parsed.codepoint)
}

private func matchRegex(_ pattern: String, in text: String) -> [String]? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
        return nil
    }
    let range = NSRange(text.startIndex..<text.endIndex, in: text)
    guard let match = regex.firstMatch(in: text, options: [], range: range) else {
        return nil
    }
    var results: [String] = []
    for index in 0..<match.numberOfRanges {
        let matchRange = match.range(at: index)
        if let swiftRange = Range(matchRange, in: text) {
            results.append(String(text[swiftRange]))
        } else {
            results.append("")
        }
    }
    return results
}
