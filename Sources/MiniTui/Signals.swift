#if os(Linux)
import Glibc
#else
import Darwin
#endif

func sendSuspendSignal() {
    _ = kill(getpid(), SIGTSTP)
}

/// True when the input is the fixed suspend key (Ctrl+Z) and the user did not bind Ctrl+Z to undo.
func isSuspendKey(_ input: String, keybindings: TUIKeybindingsManager) -> Bool {
    return matchesKey(input, Key.ctrl("z")) && !keybindings.matches(input, TUIKeybinding.editorUndo)
}
