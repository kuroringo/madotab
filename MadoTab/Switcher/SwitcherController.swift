import AppKit
import Defaults
import SwiftUI

/// Opens, moves through, and closes the switcher.
@MainActor
final class SwitcherController {
    private(set) weak static var current: SwitcherController?

    private static let refreshInterval: TimeInterval = 5

    private let state = SwitcherState()
    private let panel = SwitcherPanel()
    private var screen: NSScreen?
    /// The window that was in front when the switcher opened.
    private var previousWindow: WindowInfo?
    private var clickMonitor: Any?
    private var lastRefresh = Date.distantPast

    private var isOpen: Bool { screen != nil }

    init() {
        Self.current = self
    }

    func handle(_ command: KeyInterpreter.Command) {
        switch command {
        case let .tab(backward):
            if isOpen {
                move(backward ? .left : .right)
            } else {
                open(backward: backward)
            }
        case let .move(direction):
            if isOpen { move(direction) }
        case .commit:
            commit()
        case .cancel:
            close()
        }
    }

    func close() {
        guard isOpen else { return }
        screen = nil
        panel.orderOut(nil)
        panel.contentView = nil
        clickMonitor.map(NSEvent.removeMonitor)
        clickMonitor = nil
    }

    /// Shows windows that appeared, changed or closed while the switcher is open.
    func reload() {
        guard isOpen else { return }
        state.merge(Self.switchableWindows())
        updateLayout()
    }

    private func open(backward: Bool) {
        let windows = Self.switchableWindows()
        guard !windows.isEmpty else { return }

        let mouse = NSEvent.mouseLocation
        screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        // A quick Cmd+Tab goes to the window used before the current one, which comes first in the list.
        // An app without windows, such as Finder with only the desktop, isn't there.
        let startsWithCurrent = windows[0].app == NSWorkspace.shared.frontmostApplication
        previousWindow = startsWithCurrent ? windows[0] : nil
        state.reset(to: windows, selecting: backward ? windows.count - 1 : min(startsWithCurrent ? 1 : 0, windows.count - 1))
        updateLayout()
        panel.show(SwitcherView(state: state) { [weak self] index in
            self?.state.select(index)
            self?.commit()
        })
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.close()
        }
        refreshInBackground()
    }

    private func move(_ direction: ArrowDirection) {
        state.select(state.layout.index(from: state.selectedIndex, moving: direction))
    }

    private func commit() {
        guard isOpen else { return }
        let window = state.selectedWindow
        close()
        guard let window else { return }
        // Record both right away, so that the next Cmd+Tab leads back even before macOS reports the change.
        previousWindow.map(WindowUtil.updateTimestampOptimistically)
        WindowUtil.updateTimestampOptimistically(for: window)
        window.bringToFront()
    }

    private func updateLayout() {
        guard let screen else { return }
        state.layout = .fitting(
            count: state.windows.count,
            previewSize: getWindowSize(),
            limit: Defaults[.maxColumns],
            screen: screen.visibleFrame.size
        )
        panel.center(state.layout.panelSize, on: screen)
    }

    private func refreshInBackground() {
        guard Date().timeIntervalSince(lastRefresh) > Self.refreshInterval else { return }
        lastRefresh = Date()
        Task(priority: .utility) {
            await WindowUtil.updateAllWindowsInCurrentSpace()
            reload()
        }
    }

    /// Recently used windows first, then running apps without windows.
    private static func switchableWindows() -> [WindowInfo] {
        var windows = WindowUtil.getAllWindowsOfAllApps()
        // The record of use can lag behind, for example when an app restores many windows at once.
        if let current = currentWindowIndex(in: windows) {
            windows.insert(windows.remove(at: current), at: 0)
        }
        return windows + WindowUtil.getWindowlessRunningApps(existingWindows: windows)
    }
}

private extension SwitcherController {
    /// The frontmost window of the active app, as it is on the screen right now.
    static func currentWindowIndex(in windows: [WindowInfo]) -> Int? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let onScreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        let candidates = Dictionary(windows.enumerated().filter { $1.app == app }.map { ($1.id, $0) }) { first, _ in first }
        return onScreen.lazy.compactMap { ($0[kCGWindowNumber as String] as? CGWindowID).flatMap { candidates[$0] } }.first
    }
}

/// A panel in the middle of the screen that never takes the focus away from the current app.
private final class SwitcherPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless], backing: .buffered, defer: false)
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        animationBehavior = .none
    }

    func show(_ view: some View) {
        let hostingView = NSHostingView(rootView: view)
        hostingView.sizingOptions = []
        contentView = hostingView
        orderFrontRegardless()
    }

    func center(_ size: CGSize, on screen: NSScreen) {
        let size = CGSize(width: min(size.width, screen.visibleFrame.width), height: min(size.height, screen.visibleFrame.height))
        setFrame(CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.midY - size.height / 2, width: size.width, height: size.height), display: false)
    }
}
