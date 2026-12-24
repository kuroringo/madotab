import Cocoa

/// The known windows of every app. Safe to use from any thread; tells the switcher when something visible changed.
final class SpaceWindowCacheManager {
    private let lock = NSLock()
    private var windows: [pid_t: Set<WindowInfo>] = [:]
    private var isReloadScheduled = false

    func readCache(pid: pid_t) -> Set<WindowInfo> {
        lock.withLock { windows[pid] ?? [] }
    }

    func getAllWindows() -> [WindowInfo] {
        lock.withLock { Array(windows.values.joined()) }
    }

    func cachedPIDs() -> [pid_t] {
        lock.withLock { Array(windows.keys) }
    }

    func writeCache(pid: pid_t, windowSet: Set<WindowInfo>) {
        updateCache(pid: pid) { $0 = windowSet }
    }

    func removeFromCache(pid: pid_t, windowId: CGWindowID) {
        updateCache(pid: pid) { windows in
            windows.first { $0.id == windowId }.map { _ = windows.remove($0) }
        }
    }

    func updateCache(pid: pid_t, update: (inout Set<WindowInfo>) -> Void) {
        lock.withLock {
            let old = windows[pid] ?? []
            var new = old
            update(&new)
            windows[pid] = new.isEmpty ? nil : new
            if Self.look(of: old) != Self.look(of: new) { scheduleReload() }
        }
    }

    private static func look(of windows: Set<WindowInfo>) -> [CGWindowID: WindowInfo.ViewSnapshot] {
        Dictionary(windows.map { ($0.id, $0.viewSnapshot) }) { first, _ in first }
    }

    /// Changes come in bursts, so one reload covers all of them. Called with the lock held.
    private func scheduleReload() {
        guard !isReloadScheduled else { return }
        isReloadScheduled = true
        DispatchQueue.main.async { [self] in
            lock.withLock { isReloadScheduled = false }
            MainActor.assumeIsolated { SwitcherController.current?.reload() }
        }
    }
}
