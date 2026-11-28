import Foundation
import Testing
@testable import MiniTui

@MainActor
@Test("reports the width error when the crash dump cannot be written")
func crashDumpWriteFailureStatus() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("mt1-crash-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let blockedDirectory = root.appendingPathComponent("not-a-directory")
    try Data().write(to: blockedDirectory)
    let renderer = MainScreenRenderer(terminal: VirtualTerminal(columns: 40, rows: 10),
        logDirectory: blockedDirectory.path)
    let frame = TuiRenderFrame(lines: [String(repeating: "x", count: 60)], cursor: nil,
        width: 40, height: 10, clearOnShrink: false, hasOverlayEntries: false,
        hasVisibleOverlay: false, useSystemCursor: false)
    let result = renderer.writeCrashDumpResult(frame.lines[0], index: 0, lines: frame.lines, frame: frame)
    #expect(result.status.hasPrefix("Could not write debug log to \(result.url.path): "))
    #expect(!result.status.contains("Debug log written to:"))
}

@Test("crash-log write failure restores the terminal before the fatal width error")
func crashDumpFailureRestoresTerminal() async throws {
    let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let executable = package.appendingPathComponent(".build/debug/MiniTuiExitRestoreFixture")
    try #require(FileManager.default.isExecutableFile(atPath: executable.path))
    let process = Process()
    let output = Pipe()
    let errors = Pipe()
    process.executableURL = executable
    process.arguments = ["crash-write"]
    process.standardOutput = output
    process.standardError = errors
    try process.run()
    defer { if process.isRunning { process.terminate() } }
    let deadline = Date().addingTimeInterval(10)
    while process.isRunning && Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
    try #require(!process.isRunning)
    let stdout = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    let stderr = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    #expect(process.terminationStatus != 0)
    #expect(stdout.contains("MT1-STOPPED"))
    #expect(stderr.contains("Rendered line 0 exceeds terminal width"))
    #expect(stderr.contains("Could not write debug log to "))
    #expect(!stderr.contains("Debug log written to:"))
}
