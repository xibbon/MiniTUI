import Foundation
import Testing
@testable import MiniTui

@Suite("OSC 7577 program resume")
struct ProgramResumeTests {
    private let sender = ProgramResumeSender(token: "dummy-token-replace-me", pid: 74877, time: 1795543200)

    @Test("matches the spec's Neovim example")
    func neovim() {
        #expect(formatProgramResume(.init(argv: ["nvim", "-S", "/home/user/.local/state/nvim/sessions/8f2c1d.vim"]), sender: sender)
            == "\u{1B}]7577;pid=74877:time=1795543200:argv=bnZpbQ==,LVM=,L2hvbWUvdXNlci8ubG9jYWwvc3RhdGUvbnZpbS9zZXNzaW9ucy84ZjJjMWQudmlt:mac=9dbb99bfb856749a87563839d7ce9062818d78cf25909db93f309e0cd3b1909b\u{1B}\\")
    }

    @Test("matches the spec's lazygit example with a cwd")
    func lazygit() {
        #expect(formatProgramResume(.init(argv: ["lazygit"], cwd: "/home/user/src/project"), sender: sender)
            == "\u{1B}]7577;pid=74877:time=1795543200:argv=bGF6eWdpdA==:cwd=L2hvbWUvdXNlci9zcmMvcHJvamVjdA==:mac=35cb909805c380336efd3689a125acc774a9dec8422a1d21492ebec06ca758e1\u{1B}\\")
    }

    @Test("matches the spec's wrapper example")
    func wrapper() {
        let sender = ProgramResumeSender(token: sender.token, pid: 90412, time: sender.time)
        #expect(formatProgramResume(.init(argv: ["resume-wrap", "ssh", "devbox"]), sender: sender)
            == "\u{1B}]7577;pid=90412:time=1795543200:argv=cmVzdW1lLXdyYXA=,c3No,ZGV2Ym94:mac=e76149d0ba54a83570ffab0583867dacdfa23928ba9d18604f0badea88b62b65\u{1B}\\")
    }

    @Test("keeps empty arguments after the program")
    func emptyArgument() {
        #expect(formatProgramResume(.init(argv: ["pi", ""]), sender: sender)?.contains(":argv=cGk=,:mac=") == true)
    }

    @Test("returns undefined for commands the protocol cannot carry")
    func invalidCommands() {
        let invalid: [ProgramResumeCommand] = [
            .init(argv: []), .init(argv: [""]), .init(argv: ["./run.sh"]),
            .init(argv: ["bin/pi"]), .init(argv: ["-pi"]),
            .init(argv: ["pi", "line\nbreak"]), .init(argv: ["pi", "c1\u{009B}control"]),
            .init(argv: ["pi"], cwd: "project"), .init(argv: ["pi"], cwd: "/tmp/\u{1B}"),
            .init(argv: ["pi"] + Array(repeating: "x", count: 64)),
            .init(argv: ["pi", String(repeating: "x", count: 2048)]),
        ]
        for command in invalid { #expect(formatProgramResume(command, sender: sender) == nil) }
        #expect(formatProgramResume(.init(argv: ["/usr/local/bin/pi"], cwd: "/"), sender: sender) != nil)
    }

    @Test("matches the spec's Neovim clear example")
    func clear() {
        #expect(formatProgramResumeClear(sender)
            == "\u{1B}]7577;pid=74877:time=1795543200:clear=1:mac=c30603369f98fef581a4098be889175b0c74f0641e49f8b25f4326cb38f97c93\u{1B}\\")
    }

    @Test("returns the token and removes it from the environment")
    func takeToken() {
        var environment = ["OSC7577_TOKEN": "abc", "PATH": "/bin"]
        #expect(takeProgramResumeToken(environment: &environment) == "abc")
        #expect(environment == ["PATH": "/bin"])
    }

    @Test("treats a missing or empty token as no support")
    func emptyToken() {
        var environment = ["OSC7577_TOKEN": ""]
        #expect(takeProgramResumeToken(environment: &environment) == nil)
        #expect(environment.isEmpty)
        #expect(takeProgramResumeToken(environment: &environment) == nil)
    }
}
