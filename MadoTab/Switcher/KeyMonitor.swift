import CoreGraphics
import Foundation

/// Receives keys from macOS and passes what they mean to the switcher.
///
/// Uses two event taps. One is always on but only hears modifier keys. The other hears letters and is
/// switched off unless Command is held, so ordinary typing is never delivered to this process.
final class KeyMonitor {
    private let onCommand: @MainActor (KeyInterpreter.Command) -> Void
    private var healthTimer: Timer?

    // Everything below is only touched on the event tap thread.
    private var modifierTap: Tap?
    private var keyTap: Tap?
    private var interpreter = KeyInterpreter()
    private var isKeyTapWanted = false

    init(onCommand: @escaping @MainActor (KeyInterpreter.Command) -> Void) {
        self.onCommand = onCommand
        restart()
        healthTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            EventTapThread.shared.perform {
                guard let self, self.modifierTap?.isEnabled != true else { return }
                self.createTaps()
            }
        }
    }

    deinit {
        healthTimer?.invalidate()
    }

    func restart() {
        EventTapThread.shared.perform { [weak self] in self?.createTaps() }
    }

    private func createTaps() {
        modifierTap = nil
        keyTap = nil
        // The new taps can't know about a switch in progress.
        if interpreter.isSwitching { send(.cancel) }
        interpreter = KeyInterpreter()
        isKeyTapWanted = false
        guard InputPermissionMonitor.canPostEvents else { return }

        // Created first and switched off, so it is ready when Command goes down.
        keyTap = Tap(events: [.keyDown], isEnabled: false) { [weak self] type, event in
            self?.keyTapReceived(type, event) ?? false
        }
        modifierTap = Tap(events: [.flagsChanged], isEnabled: true) { [weak self] type, event in
            self?.modifierTapReceived(type, event)
            return false
        }
    }

    private func modifierTapReceived(_ type: CGEventType, _ event: CGEvent) {
        var flags = event.flags
        if type != .flagsChanged {
            // macOS switched the tap off, so Command may have been let go unnoticed.
            modifierTap?.isEnabled = true
            flags = CGEventSource.flagsState(.combinedSessionState)
        }
        // Command is held back until this returns, so the next key already finds the key tap switched on.
        setKeyTapWanted(flags.contains(.maskCommand))
        send(interpreter.modifiersChanged(flags))
    }

    /// Returns whether the key is kept from the current app.
    private func keyTapReceived(_ type: CGEventType, _ event: CGEvent) -> Bool {
        guard type == .keyDown else {
            // Also arrives after switching the tap off ourselves.
            if isKeyTapWanted { keyTap?.isEnabled = true }
            return false
        }
        let (command, isConsumed) = interpreter.keyDown(Int(event.getIntegerValueField(.keyboardEventKeycode)), event.flags)
        send(command)
        return isConsumed
    }

    private func setKeyTapWanted(_ isWanted: Bool) {
        guard isWanted != isKeyTapWanted else { return }
        isKeyTapWanted = isWanted
        keyTap?.isEnabled = isWanted
    }

    private func send(_ command: KeyInterpreter.Command?) {
        guard let command else { return }
        let onCommand = onCommand
        // One queue for everything, so letting go of Command can't overtake the Tab before it.
        DispatchQueue.main.async {
            MainActor.assumeIsolated { onCommand(command) }
        }
    }
}

/// An event tap on the event tap thread. Removed when released.
private final class Tap {
    private final class Handler {
        let handle: (CGEventType, CGEvent) -> Bool
        init(_ handle: @escaping (CGEventType, CGEvent) -> Bool) { self.handle = handle }
    }

    private let port: CFMachPort
    private let source: CFRunLoopSource
    private let handler: Unmanaged<Handler>

    /// The handler returns whether to swallow the event.
    init?(events: [CGEventType], isEnabled: Bool, handle: @escaping (CGEventType, CGEvent) -> Bool) {
        let handler = Unmanaged.passRetained(Handler(handle))
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: events.reduce(0) { $0 | 1 << $1.rawValue },
            callback: { _, type, event, context in
                let isSwallowed = context.map { Unmanaged<Handler>.fromOpaque($0).takeUnretainedValue().handle(type, event) } ?? false
                return isSwallowed ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: handler.toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            handler.release()
            return nil
        }
        self.port = port
        self.source = source
        self.handler = handler
        self.isEnabled = isEnabled
        EventTapThread.shared.add(source)
    }

    deinit {
        let handler = handler
        EventTapThread.shared.remove(port, source: source) { handler.release() }
    }

    var isEnabled: Bool {
        get { CGEvent.tapIsEnabled(tap: port) }
        set { CGEvent.tapEnable(tap: port, enable: newValue) }
    }
}
