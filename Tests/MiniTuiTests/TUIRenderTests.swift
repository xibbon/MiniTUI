import Foundation
import Testing
@testable import MiniTui

final class TestComponent: Component {
    var lines: [String] = []

    func render(width: Int) -> [String] {
        return lines
    }
}

final class InputRecordingComponent: Component {
    var inputs: [String] = []

    func render(width: Int) -> [String] {
        return []
    }

    func handleInput(_ data: String) {
        inputs.append(data)
    }
}

@MainActor
private func renderAndFlush(_ tui: TUI, _ terminal: VirtualTerminal, force: Bool = true) async {
    tui.requestRender(force: force)
    await terminal.waitForRender(tui)
}

@MainActor
@Test("cell-size query does not swallow bare Escape input")
func tuiCellSizeQueryDoesNotSwallowBareEscape() async {
    setCapabilities(TerminalCapabilities(images: .kitty, trueColor: true, hyperlinks: false))
    defer { setCapabilities(nil) }

    let terminal = VirtualTerminal(columns: 40, rows: 10)
    let tui = TUI(terminal: terminal)
    let component = InputRecordingComponent()
    tui.addChild(component)
    tui.setFocus(component)

    tui.start()
    terminal.sendInput("\u{001B}")
    await terminal.waitForRender(tui)

    #expect(component.inputs == ["\u{001B}"])
    tui.stop()
}

@MainActor
@Test("tracks cursor correctly when content shrinks with unchanged remaining lines")
func tuiRenderShrinkingContent() async {
    let terminal = VirtualTerminal(columns: 40, rows: 10)
    let tui = TUI(terminal: terminal)
    let component = TestComponent()
    tui.addChild(component)

    component.lines = ["Line 0", "Line 1", "Line 2", "Line 3", "Line 4"]
    tui.start()
    await renderAndFlush(tui, terminal, force: true)

    component.lines = ["Line 0", "Line 1", "Line 2"]
    await renderAndFlush(tui, terminal)

    component.lines = ["Line 0", "CHANGED", "Line 2"]
    await renderAndFlush(tui, terminal)

    let viewport = terminal.getViewport()
    #expect(viewport[1].contains("CHANGED"))
    tui.stop()
}

@MainActor
@Test("renders correctly when only a middle line changes")
func tuiRenderSpinner() async {
    let terminal = VirtualTerminal(columns: 40, rows: 10)
    let tui = TUI(terminal: terminal)
    let component = TestComponent()
    tui.addChild(component)

    component.lines = ["Header", "Working...", "Footer"]
    tui.start()
    await renderAndFlush(tui, terminal, force: true)

    let spinnerFrames = ["|", "/", "-", "\\"]
    for frame in spinnerFrames {
        component.lines = ["Header", "Working \(frame)", "Footer"]
        await renderAndFlush(tui, terminal)

        let viewport = terminal.getViewport()
        #expect(viewport[0].contains("Header"))
        #expect(viewport[1].contains("Working \(frame)"))
        #expect(viewport[2].contains("Footer"))
    }

    tui.stop()
}

@MainActor
@Test("resets styles after each rendered line")
func tuiRenderLineResets() async {
    let terminal = VirtualTerminal(columns: 20, rows: 6)
    let tui = TUI(terminal: terminal)
    let component = TestComponent()
    tui.addChild(component)

    component.lines = ["\u{001B}[3mItalic", "Plain"]
    tui.start()
    await renderAndFlush(tui, terminal, force: true)

    #expect(!terminal.isItalic(row: 1, col: 0))
    tui.stop()
}

@MainActor
@Test("renders correctly when first line changes but rest stays same")
func tuiRenderFirstLineChange() async {
    let terminal = VirtualTerminal(columns: 40, rows: 10)
    let tui = TUI(terminal: terminal)
    let component = TestComponent()
    tui.addChild(component)

    component.lines = ["Line 0", "Line 1", "Line 2", "Line 3"]
    tui.start()
    await renderAndFlush(tui, terminal, force: true)

    component.lines = ["CHANGED", "Line 1", "Line 2", "Line 3"]
    await renderAndFlush(tui, terminal)

    let viewport = terminal.getViewport()
    #expect(viewport[0].contains("CHANGED"))
    #expect(viewport[1].contains("Line 1"))
    #expect(viewport[2].contains("Line 2"))
    #expect(viewport[3].contains("Line 3"))

    tui.stop()
}

@MainActor
@Test("renders correctly when last line changes but rest stays same")
func tuiRenderLastLineChange() async {
    let terminal = VirtualTerminal(columns: 40, rows: 10)
    let tui = TUI(terminal: terminal)
    let component = TestComponent()
    tui.addChild(component)

    component.lines = ["Line 0", "Line 1", "Line 2", "Line 3"]
    tui.start()
    await renderAndFlush(tui, terminal, force: true)

    component.lines = ["Line 0", "Line 1", "Line 2", "CHANGED"]
    await renderAndFlush(tui, terminal)

    let viewport = terminal.getViewport()
    #expect(viewport[0].contains("Line 0"))
    #expect(viewport[1].contains("Line 1"))
    #expect(viewport[2].contains("Line 2"))
    #expect(viewport[3].contains("CHANGED"))

    tui.stop()
}

@MainActor
@Test("renders correctly when multiple non-adjacent lines change")
func tuiRenderNonAdjacentChanges() async {
    let terminal = VirtualTerminal(columns: 40, rows: 10)
    let tui = TUI(terminal: terminal)
    let component = TestComponent()
    tui.addChild(component)

    component.lines = ["Line 0", "Line 1", "Line 2", "Line 3", "Line 4"]
    tui.start()
    await renderAndFlush(tui, terminal, force: true)

    component.lines = ["Line 0", "CHANGED 1", "Line 2", "CHANGED 3", "Line 4"]
    await renderAndFlush(tui, terminal)

    let viewport = terminal.getViewport()
    #expect(viewport[0].contains("Line 0"))
    #expect(viewport[1].contains("CHANGED 1"))
    #expect(viewport[2].contains("Line 2"))
    #expect(viewport[3].contains("CHANGED 3"))
    #expect(viewport[4].contains("Line 4"))

    tui.stop()
}

@MainActor
@Test("handles transition from content to empty and back to content")
func tuiRenderContentToEmptyToContent() async {
    let terminal = VirtualTerminal(columns: 40, rows: 10)
    let tui = TUI(terminal: terminal)
    let component = TestComponent()
    tui.addChild(component)

    component.lines = ["Line 0", "Line 1", "Line 2"]
    tui.start()
    await renderAndFlush(tui, terminal, force: true)

    var viewport = terminal.getViewport()
    #expect(viewport[0].contains("Line 0"))

    component.lines = []
    await renderAndFlush(tui, terminal)

    component.lines = ["New Line 0", "New Line 1"]
    await renderAndFlush(tui, terminal)

    viewport = terminal.getViewport()
    #expect(viewport[0].contains("New Line 0"))
    #expect(viewport[1].contains("New Line 1"))

    tui.stop()
}

@MainActor
@Test("prepares only changed rows and the bottom screen")
func tuiReusesRowsAboveScreen() async {
    let terminal = VirtualTerminal(columns: 20, rows: 5)
    let tui = TUI(terminal: terminal)
    let renderer = MainScreenRenderer(terminal: terminal)
    tui.registerRenderer(renderer)
    tui.switchRenderer(to: .mainScreen)
    let component = TestComponent()
    component.lines = (0..<30).map { "Line \($0)" }
    tui.addChild(component)
    tui.start()
    defer { tui.stop() }
    await terminal.waitForRender(tui)
    #expect(terminal.getViewport() == ["Line 25", "Line 26", "Line 27", "Line 28", "Line 29"])

    terminal.writes.removeAll()
    component.lines[29] = "Status"
    await renderAndFlush(tui, terminal, force: false)
    #expect(renderer.preparedRowCount == 5)
    #expect(terminal.writes.joined() == "\u{1B}[?2026h\r\u{1B}[2KStatus\u{1B}[0m\u{1B}]8;;\u{07}\u{1B}[?2026l")

    terminal.writes.removeAll()
    component.lines[0] = "Changed 0"
    await renderAndFlush(tui, terminal, force: false)
    #expect(renderer.preparedRowCount == 6)
    #expect(terminal.writes.joined().contains("Changed 0"))
}

@MainActor
@Test("clears a removed trailing empty line and appends after it")
func tuiClearsRemovedEmptyRow() async {
    let terminal = VirtualTerminal(columns: 20, rows: 5)
    let tui = TUI(terminal: terminal)
    let component = TestComponent()
    component.lines = ["top", "a", ""]
    tui.addChild(component)
    tui.start()
    defer { tui.stop() }
    await terminal.waitForRender(tui)
    #expect(terminal.getViewport() == ["top", "a", "", "", ""])

    terminal.writes.removeAll()
    component.lines = ["top", "a"]
    await renderAndFlush(tui, terminal, force: false)
    #expect(terminal.writes.joined().contains("\u{1B}[2K"))
    terminal.writes.removeAll()
    component.lines.append("b")
    await renderAndFlush(tui, terminal, force: false)
    #expect(terminal.writes.joined() == "\u{1B}[?2026h\r\n\u{1B}[2Kb\u{1B}[0m\u{1B}]8;;\u{07}\u{1B}[?2026l")
}

@MainActor
@Test("resolves fake cursors above the screen again when the hardware cursor setting changes")
func tuiInvalidatesAboveScreenFakeCursor() async {
    let terminal = VirtualTerminal(columns: 20, rows: 5)
    let tui = TUI(terminal: terminal)
    let input = Input()
    input.setValue("abc")
    input.handleInput("\u{01}")
    let filler = TestComponent()
    filler.lines = (0..<10).map { "Line \($0)" }
    tui.addChild(input)
    tui.addChild(filler)
    tui.setFocus(input)
    tui.start()
    defer { tui.stop() }
    await terminal.waitForRender(tui)
    #expect(terminal.writes.joined().contains("\u{1B}[7m"))

    terminal.writes.removeAll()
    tui.useSystemCursor = true
    await renderAndFlush(tui, terminal, force: false)
    let output = terminal.writes.joined()
    #expect(output.contains("> abc"))
    #expect(!output.contains("\u{1B}[7m"))
}

@MainActor
@Test("restores the rows an overlay covered once it closes")
func tuiRestoresOverlayTextRows() async {
    let terminal = VirtualTerminal(columns: 20, rows: 5)
    let tui = TUI(terminal: terminal)
    let component = TestComponent()
    component.lines = (0..<30).map { "Line \($0)" }
    tui.addChild(component)
    tui.start()
    defer { tui.stop() }
    await terminal.waitForRender(tui)
    #expect(terminal.getViewport() == ["Line 25", "Line 26", "Line 27", "Line 28", "Line 29"])

    let overlay = TestComponent()
    overlay.lines = ["OVERLAY"]
    let handle = tui.showOverlay(overlay, options: .init(width: .absolute(10), anchor: .topLeft))
    await terminal.waitForRender(tui)
    #expect(terminal.writes.joined().contains("OVERLAY"))

    terminal.writes.removeAll()
    handle.hide()
    await terminal.waitForRender(tui)
    #expect(terminal.writes.joined() == "\u{1B}[?2026h\r\u{1B}[2KLine 25\u{1B}[0m\u{1B}]8;;\u{07}\u{1B}[?2026l")
}

@MainActor
@Test("redraws canonically equivalent terminal text when its UTF-8 bytes change")
func tuiComparesRowsExactly() async {
    let terminal = VirtualTerminal(columns: 20, rows: 5)
    let tui = TUI(terminal: terminal)
    let component = TestComponent()
    component.lines = ["café"] + (0..<10).map { "Line \($0)" }
    tui.addChild(component)
    tui.start()
    defer { tui.stop() }
    await terminal.waitForRender(tui)

    terminal.writes.removeAll()
    component.lines[0] = "cafe\u{0301}"
    await renderAndFlush(tui, terminal, force: false)
    #expect(terminal.writes.joined().range(of: component.lines[0] + "\u{1B}[0m", options: .literal) != nil)
}
