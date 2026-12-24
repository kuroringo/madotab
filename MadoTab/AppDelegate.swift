import Cocoa
import Defaults
import LaunchAtLogin

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let settings = SettingsManager()
    private var switcher: SwitcherController?
    private var keyMonitor: KeyMonitor?
    private var windowObservers: WindowManipulationObservers?
    private var permissionMonitor: InputPermissionMonitor?
    private var statusItem: NSStatusItem?
    private var iconObservation: Task<Void, Never>?
    private var titleExpiryTimer: Timer?
    private var recoveryTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_: Notification) {
        #if DEBUG
            // Unit tests are hosted in the app; don't show windows or install event taps for them.
            if ProcessInfo.processInfo.environment.keys.contains(where: { $0.hasPrefix("XCTest") }) { return }
        #endif

        // An app that hangs must not hang the switcher.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1.0)
        setUpMenuBar()
        setUpKeyboardShortcuts()

        let switcher = SwitcherController()
        self.switcher = switcher
        keyMonitor = KeyMonitor { switcher.handle($0) }
        windowObservers = WindowManipulationObservers()
        permissionMonitor = InputPermissionMonitor(
            onGrant: { [weak self] in self?.restart() },
            onChange: { [weak self] in self?.recoverObserversAndTaps() }
        )
        // Without the menu bar icon, opening the app is the only way to its settings. Not at login, though.
        let isOpenedForSettings = !Defaults[.showsMenuBarIcon] && !LaunchAtLogin.wasLaunchedAtLogin
        if isOpenedForSettings || !AXIsProcessTrusted() || !CGPreflightScreenCaptureAccess() {
            openSettings()
        }

        WindowOrderPersistence.purgeExpired()
        // This app runs for weeks, so titles saved at the last quit must also expire while it is running.
        titleExpiryTimer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { _ in
            WindowOrderPersistence.purgeExpired()
        }

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(recoverSoon), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(recoverSoon), name: NSApplication.didChangeScreenParametersNotification, object: nil)

        Task {
            await WindowUtil.updateAllWindowsInCurrentSpace()
            // Nothing has been used yet, so put the current window first.
            if let app = NSWorkspace.shared.frontmostApplication,
               let window = try? AXUIElementCreateApplication(app.processIdentifier).focusedWindow()
            {
                WindowUtil.updateWindowDateTime(element: window, app: app)
            }
        }
    }

    func applicationWillTerminate(_: Notification) {
        WindowUtil.saveWindowOrderFromCache()
    }

    /// Opening the app again is the way to reach its settings.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        if !reopenEventIsFromSystemContextDaemon() { openSettings() }
        return false
    }

    private func reopenEventIsFromSystemContextDaemon() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              let pid = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value,
              pid > 0
        else { return false }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
        return String(cString: buffer).hasSuffix("/intelligencecontextd")
    }

    // MARK: - Recovery

    /// Event taps and observers can die during sleep or when displays change.
    @objc private func recoverSoon() {
        WindowOrderPersistence.purgeExpired()
        recoveryTask?.cancel()
        recoveryTask = Task { @MainActor [weak self] in
            // Accessibility needs a moment after waking up.
            for seconds in [2.0, 2, 4, 7] {
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled else { return }
                if isAccessibilityReady() { break }
            }
            self?.recoverObserversAndTaps()
        }
    }

    private func recoverObserversAndTaps() {
        keyMonitor?.restart()
        windowObservers?.reset()
    }

    // MARK: - Menu bar

    /// An arched window on a sill.
    private static let menuBarIcon: NSImage? = {
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="0 0 18 18" fill="none" stroke="#000" \
        stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round">\
        <path d="M4 15.6V7.4a5 5 0 0 1 10 0v8.2M9 2.6v13M4 9.2h10M2 15.8H16"/></svg>
        """
        let image = NSImage(data: Data(svg.utf8))
        image?.isTemplate = true
        image?.accessibilityDescription = "MadoTab"
        return image
    }()

    private func setUpMenuBar() {
        let sizes = NSMenu()
        for (index, size) in PreviewSize.allCases.enumerated() {
            let item = NSMenuItem(title: size.localizedName, action: #selector(selectPreviewSize(_:)), keyEquivalent: "")
            item.tag = index
            sizes.addItem(item)
        }
        let sizeItem = NSMenuItem(title: String(localized: "Preview Size"), action: nil, keyEquivalent: "")
        sizeItem.submenu = sizes

        let menu = NSMenu()
        menu.addItem(withTitle: String(localized: "Open Settings"), action: #selector(openSettings), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(sizeItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Restart MadoTab"), action: #selector(restart), keyEquivalent: "")
        menu.addItem(withTitle: String(localized: "Quit MadoTab"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem?.button?.image = Self.menuBarIcon
        statusItem?.menu = menu
        iconObservation = Task { @MainActor [weak self] in
            for await isShown in Defaults.updates(.showsMenuBarIcon) {
                self?.statusItem?.isVisible = isShown
            }
        }
    }

    /// Never seen, because the app lives in the menu bar, but it makes Cmd+W and Cmd+Q work in the settings window.
    private func setUpKeyboardShortcuts() {
        let menu = NSMenu()
        menu.addItem(withTitle: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        menu.addItem(withTitle: String(localized: "Quit MadoTab"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let item = NSMenuItem()
        item.submenu = menu
        NSApp.mainMenu = NSMenu()
        NSApp.mainMenu?.addItem(item)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(selectPreviewSize(_:)) {
            item.state = PreviewSize.allCases[item.tag] == PreviewSize.current ? .on : .off
        }
        return true
    }

    @MainActor @objc private func selectPreviewSize(_ item: NSMenuItem) {
        PreviewSize.allCases[item.tag].apply()
    }

    @objc private func openSettings() {
        NSApp.setActivationPolicy(.regular)
        settings.showSettings()
    }

    @objc private func restart() {
        Process.launchedProcess(launchPath: "/usr/bin/open", arguments: ["-n", Bundle.main.bundlePath])
        NSApp.terminate(nil)
    }
}
