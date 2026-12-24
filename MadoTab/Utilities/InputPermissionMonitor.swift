import Cocoa

/// Notices when the Accessibility permission is granted, and when macOS starts or stops letting the app handle input.
final class InputPermissionMonitor {
    private static let postingCanarySubtype: Int16 = 0x0D0D
    private(set) static var canPostEvents = true

    private var healthCheckTimer: Timer?
    private var postingCanaryMonitor: Any?
    private var postingCanaryPending = false
    private var postingCanaryMisses = 0
    private var lastPostingCanaryUptime: TimeInterval = 0
    private var awaitingAccessibilityGrant = !AXIsProcessTrusted()
    private let onGrant: () -> Void
    private let onChange: () -> Void

    init(onGrant: @escaping () -> Void, onChange: @escaping () -> Void) {
        self.onGrant = onGrant
        self.onChange = onChange
        postingCanaryMonitor = NSEvent.addLocalMonitorForEvents(matching: .applicationDefined) { [weak self] event in
            guard event.subtype.rawValue == Self.postingCanarySubtype else { return event }
            self?.postingCanaryArrived()
            return nil
        }
        healthCheckTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            self?.performHealthCheck()
        }
    }

    deinit {
        postingCanaryMonitor.map(NSEvent.removeMonitor)
        healthCheckTimer?.invalidate()
    }

    private func performHealthCheck() {
        if awaitingAccessibilityGrant, AXIsProcessTrusted() {
            awaitingAccessibilityGrant = false
            onGrant()
            return
        }

        if hasInputSinceLastPostingCanary {
            sendPostingCanary()
        }
    }

    private var hasInputSinceLastPostingCanary: Bool {
        guard let idle = InputPermissionMonitor.hidIdleSeconds else { return true }
        return idle + 0.5 < ProcessInfo.processInfo.systemUptime - lastPostingCanaryUptime
    }

    private static var hidIdleSeconds: TimeInterval? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        let idle = IORegistryEntryCreateCFProperty(service, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber
        return idle.map { $0.doubleValue / 1_000_000_000 }
    }

    private func sendPostingCanary() {
        if postingCanaryPending {
            postingCanaryMisses += 1
            if postingCanaryMisses >= 2, InputPermissionMonitor.canPostEvents {
                updateCanPostEvents(false)
            }
        }
        postingCanaryPending = true
        NSEvent.otherEvent(
            with: .applicationDefined,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: InputPermissionMonitor.postingCanarySubtype,
            data1: 0,
            data2: 0
        )?.cgEvent?.postToPid(getpid())
        lastPostingCanaryUptime = ProcessInfo.processInfo.systemUptime
    }

    private func postingCanaryArrived() {
        postingCanaryPending = false
        postingCanaryMisses = 0
        if !InputPermissionMonitor.canPostEvents {
            updateCanPostEvents(true)
        }
    }

    private func updateCanPostEvents(_ canPostEvents: Bool) {
        InputPermissionMonitor.canPostEvents = canPostEvents
        DebugLogger.log("InputPermissionMonitor", details: "Event posting \(canPostEvents ? "allowed" : "refused"), rebuilding event taps")
        onChange()
    }
}
