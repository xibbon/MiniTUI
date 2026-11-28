import Foundation
import CryptoKit
import Darwin

/// A command that a terminal can run to resume this program (OSC 7577).
public struct ProgramResumeCommand: Sendable, Equatable {
    public var argv: [String]
    public var cwd: String?

    public init(argv: [String], cwd: String? = nil) {
        self.argv = argv
        self.cwd = cwd
    }
}

/// The sender of an OSC 7577 report. `time` is in Unix seconds.
public struct ProgramResumeSender: Sendable, Equatable {
    public var token: String
    public var pid: Int
    public var time: Int

    public init(token: String, pid: Int = Int(getpid()), time: Int = Int(Date().timeIntervalSince1970)) {
        self.token = token
        self.pid = pid
        self.time = time
    }
}

/// Remove the terminal token from a test environment and return a nonempty value.
public func takeProgramResumeToken(environment: inout [String: String]) -> String? {
    let token = environment.removeValue(forKey: "OSC7577_TOKEN")
    return token?.isEmpty == false ? token : nil
}

/// Remove the terminal token from this process before it starts child processes.
public func takeProgramResumeToken() -> String? {
    let token = getenv("OSC7577_TOKEN").map { String(cString: $0) }
    unsetenv("OSC7577_TOKEN")
    return token?.isEmpty == false ? token : nil
}

/// Encode a resume report, or return nil when the command exceeds protocol limits.
public func formatProgramResume(_ command: ProgramResumeCommand, sender: ProgramResumeSender) -> String? {
    guard let program = command.argv.first, command.argv.count <= 64,
          isReportableText(program), command.argv.allSatisfy(isReportableText) else { return nil }
    let bareName = !program.isEmpty && !program.hasPrefix("-")
        && !program.contains("/") && !program.contains("\\")
    guard bareName || isAbsolutePath(program) else { return nil }
    if let cwd = command.cwd {
        guard isAbsolutePath(cwd), isReportableText(cwd) else { return nil }
    }
    var pairs = ["argv=" + command.argv.map { Data($0.utf8).base64EncodedString() }.joined(separator: ",")]
    if let cwd = command.cwd { pairs.append("cwd=" + Data(cwd.utf8).base64EncodedString()) }
    let sequence = formatResumeReport(pairs, sender: sender)
    return sequence.utf8.count <= 2048 ? sequence : nil
}

/// Encode a report that removes the sender's resume command.
public func formatProgramResumeClear(_ sender: ProgramResumeSender) -> String {
    formatResumeReport(["clear=1"], sender: sender)
}

private func formatResumeReport(_ pairs: [String], sender: ProgramResumeSender) -> String {
    let body = (["pid=\(sender.pid)", "time=\(sender.time)"] + pairs).joined(separator: ":")
    let digest = SHA256.hash(data: Data("\(body):\(sender.token)".utf8))
    let mac = digest.map { String(format: "%02x", $0) }.joined()
    return "\u{001B}]7577;\(body):mac=\(mac)\u{001B}\\"
}

private func isAbsolutePath(_ path: String) -> Bool { path.hasPrefix("/") }

private func isReportableText(_ text: String) -> Bool {
    !text.unicodeScalars.contains { scalar in
        let value = scalar.value
        return value <= 0x1f || (0x7f...0x9f).contains(value)
    }
}
