/// Display names only. The event handlers still use native Mac key codes
/// and modifiers, independent of how the shortcuts are shown.
enum Keys {
    static let openHistory = "Shift + Command + V"
    static let alternateHistory = "Control + Option + V"
    static let copy = "Command + C"
    static let paste = "Command + V"
    static let help = "Command + Slash"
    static let search = "Command + F"
    static let move = "Up Arrow or Down Arrow"
    static let filter = "Tab or Shift + Tab"
    static let use = "Return"
    static let copyOnly = "Command + Return"
    static let pin = "Command + P"
    static let delete = "Command + Delete"
    static let pause = "Shift + Command + P"
    static let settings = "Command + Comma"
    static let toggleSelection = "Shift + Return"
    static let reorder = "Option + Command + Up or Down"
    static let undoSelection = "Shift + Command + Delete"
    static let reverse = "Command + R"
    static let separator = "Command + J"
    static let customSeparator = "Shift + Command + J"
    static let queue = "Option + Return"
    static let next = "Control + Shift + V"
    static let cancelQueue = "Command + Period"
    static let quit = "Command + Q"
    static let escape = "Escape"

    static func advance(available: Bool) -> String {
        available ? next : queue
    }

    static let numbered = result("1–9", selecting: false)
    static let selectNumbered = result("1–9", selecting: true)

    static func result(_ number: String, selecting: Bool) -> String {
        (selecting ? "Option + Command + " : "Command + ") + number
    }
}
