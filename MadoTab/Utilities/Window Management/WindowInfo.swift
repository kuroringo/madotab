import ApplicationServices
import Cocoa
import Defaults
import ScreenCaptureKit

struct WindowInfo: Identifiable, Hashable {
    let id: CGWindowID
    let windowProvider: WindowPropertiesProviding
    let app: NSRunningApplication
    let ownerApp: NSRunningApplication
    var windowName: String?
    var frame: CGRect
    var image: CGImage?
    var axElement: AXUIElement
    var appAxElement: AXUIElement
    var closeButton: AXUIElement?
    var spaceID: Int?
    var screenIdentifier: String?
    var lastAccessedTime: Date
    var creationTime: Date
    var imageCapturedTime: Date
    var isMinimized: Bool
    var isHidden: Bool
    private(set) var isWindowlessApp: Bool

    private var _scWindow: SCWindow?

    init(windowProvider: WindowPropertiesProviding, app: NSRunningApplication, ownerApp: NSRunningApplication? = nil, image: CGImage?, axElement: AXUIElement, appAxElement: AXUIElement, closeButton: AXUIElement?, lastAccessedTime: Date, creationTime: Date? = nil, imageCapturedTime: Date? = nil, spaceID: Int? = nil, screenIdentifier: String? = nil, isMinimized: Bool, isHidden: Bool, readsAXTitle: Bool = true) {
        id = windowProvider.windowID
        self.windowProvider = windowProvider
        self.app = app
        self.ownerApp = ownerApp ?? app
        if readsAXTitle, !AXResponsiveness.isUnresponsive(app.processIdentifier) {
            windowName = (try? axElement.title()) ?? windowProvider.title
        } else {
            windowName = windowProvider.title
        }
        frame = windowProvider.frame
        self.image = image
        self.axElement = axElement
        self.appAxElement = appAxElement
        self.closeButton = closeButton
        self.spaceID = spaceID
        self.screenIdentifier = screenIdentifier
        self.lastAccessedTime = lastAccessedTime
        self.creationTime = creationTime ?? lastAccessedTime
        self.imageCapturedTime = imageCapturedTime ?? lastAccessedTime
        self.isMinimized = isMinimized
        self.isHidden = isHidden
        isWindowlessApp = false
        _scWindow = windowProvider as? SCWindow
    }

    var scWindow: SCWindow? { _scWindow }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(app.processIdentifier)
    }

    static func == (lhs: WindowInfo, rhs: WindowInfo) -> Bool {
        lhs.id == rhs.id &&
            lhs.app.processIdentifier == rhs.app.processIdentifier &&
            lhs.axElement == rhs.axElement
    }

    struct ViewSnapshot: Equatable {
        let id: CGWindowID
        let pid: pid_t
        let windowName: String?
        let isMinimized: Bool
        let isHidden: Bool
        let imagePointer: UnsafeRawPointer?
    }

    var viewSnapshot: ViewSnapshot {
        ViewSnapshot(
            id: id,
            pid: app.processIdentifier,
            windowName: windowName,
            isMinimized: isMinimized,
            isHidden: isHidden,
            imagePointer: image.map { Unmanaged.passUnretained($0).toOpaque() }
        )
    }
}

/// Stands in for the window of a running app that has none.
private final class NoWindow: WindowPropertiesProviding {
    var windowID: CGWindowID
    var frame: CGRect
    var title: String?
    var owningApplicationBundleIdentifier: String?
    var owningApplicationProcessID: pid_t?
    var isOnScreen: Bool
    var windowLayer: Int

    init(windowID: CGWindowID, frame: CGRect, title: String?, owningApplicationBundleIdentifier: String?, owningApplicationProcessID: pid_t?, isOnScreen: Bool, windowLayer: Int) {
        self.windowID = windowID
        self.frame = frame
        self.title = title
        self.owningApplicationBundleIdentifier = owningApplicationBundleIdentifier
        self.owningApplicationProcessID = owningApplicationProcessID
        self.isOnScreen = isOnScreen
        self.windowLayer = windowLayer
    }
}

extension WindowInfo {
    static func windowlessEntry(for app: NSRunningApplication) -> WindowInfo {
        let pid = app.processIdentifier
        let appAX = AXUIElementCreateApplication(pid)
        let provider = NoWindow(
            windowID: 0,
            frame: .zero,
            title: app.localizedName,
            owningApplicationBundleIdentifier: app.bundleIdentifier,
            owningApplicationProcessID: pid,
            isOnScreen: false,
            windowLayer: 0
        )
        var info = WindowInfo(
            windowProvider: provider,
            app: app,
            image: nil,
            axElement: appAX,
            appAxElement: appAX,
            closeButton: nil,
            lastAccessedTime: .distantPast,
            isMinimized: false,
            isHidden: false,
            readsAXTitle: false
        )
        info.isWindowlessApp = true
        return info
    }

    // MARK: - Window Positioning

    static func currentWindowFrame(for element: AXUIElement) -> CGRect? {
        guard let currentPosition = try? element.position(),
              let currentSize = try? element.size()
        else {
            return nil
        }

        let primaryScreenMaxY = NSScreen.screens.first?.frame.maxY ?? NSScreen.main?.frame.maxY ?? 0
        return CGRect(
            x: currentPosition.x,
            y: primaryScreenMaxY - currentPosition.y - currentSize.height,
            width: currentSize.width,
            height: currentSize.height
        )
    }

    func currentWindowFrame() -> CGRect? {
        Self.currentWindowFrame(for: axElement)
    }

    private static let axRaiseQueue = DispatchQueue(label: "io.github.kuroringo.madotab.axRaise", qos: .userInteractive)

    func bringToFront() {
        guard !isWindowlessApp else {
            app.activate(options: [.activateIgnoringOtherApps])
            return
        }

        let wasOwnerActive = ownerApp.isActive

        var psn = ProcessSerialNumber()
        _ = GetProcessForPID(ownerApp.processIdentifier, &psn)
        _ = _SLPSSetFrontProcessWithOptions(&psn, UInt32(id), SLPSMode.userGenerated.rawValue)
        WindowUtil.makeKeyWindow(&psn, windowID: id)

        let window = self
        WindowInfo.axRaiseQueue.async {
            let maxRetries = 3
            var retryCount = 0

            func attemptActivation() -> Bool {
                do {
                    if retryCount > 0 {
                        var psn = ProcessSerialNumber()
                        _ = GetProcessForPID(window.ownerApp.processIdentifier, &psn)
                        _ = _SLPSSetFrontProcessWithOptions(&psn, UInt32(window.id), SLPSMode.userGenerated.rawValue)
                        WindowUtil.makeKeyWindow(&psn, windowID: window.id)
                    }

                    try window.axElement.performAction(kAXRaiseAction)
                    try window.axElement.setAttribute(kAXMainWindowAttribute, true)

                    return true
                } catch {
                    print("Attempt \(retryCount + 1) failed to bring window to front: \(error)")
                    if error is AxError {
                        WindowUtil.removeWindowFromDesktopSpaceCache(with: window.id, in: window.app.processIdentifier)
                    }
                    return false
                }
            }

            while retryCount < maxRetries {
                if attemptActivation() {
                    WindowUtil.updateTimestampOptimistically(for: window)
                    if window.isMinimized {
                        WindowUtil.updateCachedWindowState(window, isMinimized: false)
                    }
                    // An already active app posts no activation notification, so tiling window managers (AeroSpace, yabai) miss the switch.
                    // Re-activate it after the raise, once the target is main and key, so only that window comes forward.
                    if wasOwnerActive {
                        DispatchQueue.main.async {
                            NSApp.activate(ignoringOtherApps: true)
                            window.ownerApp.activate(options: [.activateIgnoringOtherApps])
                        }
                    }
                    return
                }
                retryCount += 1
                if retryCount < maxRetries {
                    usleep(50000)
                }
            }

            print("Failed to bring window to front after \(maxRetries) attempts")
        }
    }
}
