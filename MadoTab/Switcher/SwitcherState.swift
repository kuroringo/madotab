import AppKit

/// What the switcher shows: the windows and which one is selected.
@MainActor
final class SwitcherState: ObservableObject {
    /// The mouse must travel this far before it selects, so that a resting mouse doesn't steal the selection.
    private static let hoverDistance: CGFloat = 12

    @Published private(set) var windows: [WindowInfo] = []
    @Published private(set) var selectedIndex = 0
    @Published var layout = SwitcherLayout(count: 0, previewSize: .zero, limit: 1, availableWidth: 0)

    /// Hovering must not scroll the list: the cards would run away from the mouse.
    private(set) var scrollsToSelection = true
    private var restingMouse: CGPoint?

    var selectedWindow: WindowInfo? {
        windows.indices.contains(selectedIndex) ? windows[selectedIndex] : nil
    }

    func reset(to windows: [WindowInfo], selecting index: Int) {
        self.windows = windows
        select(index)
    }

    /// Selects from the keyboard.
    func select(_ index: Int) {
        restingMouse = NSEvent.mouseLocation
        scrollsToSelection = true
        selectedIndex = index
    }

    func hover(over index: Int) {
        if let restingMouse {
            let mouse = NSEvent.mouseLocation
            guard hypot(mouse.x - restingMouse.x, mouse.y - restingMouse.y) > Self.hoverDistance else { return }
            self.restingMouse = nil
        }
        guard index != selectedIndex else { return }
        scrollsToSelection = false
        selectedIndex = index
    }

    /// Takes in changes while the list is on screen. Windows keep their place; new ones go to the end.
    func merge(_ fresh: [WindowInfo]) {
        let selected = selectedWindow
        windows = Self.merged(windows, with: fresh)
        selectedIndex = windows.firstIndex { $0.isSameWindow(as: selected) } ?? max(0, min(selectedIndex, windows.count - 1))
    }

    static func merged(_ current: [WindowInfo], with fresh: [WindowInfo]) -> [WindowInfo] {
        let kept = current.compactMap { window in fresh.first { $0.isSameWindow(as: window) } }
        return kept + fresh.filter { window in !current.contains { $0.isSameWindow(as: window) } }
    }
}

private extension WindowInfo {
    /// Apps without windows all use the window ID 0, so the process matters too.
    func isSameWindow(as other: WindowInfo?) -> Bool {
        id == other?.id && app.processIdentifier == other?.app.processIdentifier
    }
}
