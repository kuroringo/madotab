import Defaults
import Foundation

enum WindowOrderPersistence {
    struct PersistedWindowEntry: Codable, Defaults.Serializable {
        let bundleIdentifier: String
        let windowTitle: String
        let lastAccessedTime: Date
        let creationTime: Date

        var key: String {
            "\(bundleIdentifier)|\(windowTitle)"
        }
    }

    /// Window titles can contain personal information, so entries not used within this period are never kept on disk.
    static let retention: TimeInterval = 24 * 60 * 60

    private static let lock = NSLock()
    private static var cache: [String: PersistedWindowEntry]?

    static func unexpired(_ entries: [PersistedWindowEntry], now: Date = .now) -> [PersistedWindowEntry] {
        let cutoff = now.addingTimeInterval(-retention)
        return entries.filter { $0.lastAccessedTime >= cutoff }
    }

    /// Drops expired titles from disk at launch, independently of whether window order is ever restored.
    static func purgeExpired() {
        let entries = Defaults[.persistedWindowOrder]
        let kept = unexpired(entries)
        if kept.count != entries.count {
            Defaults[.persistedWindowOrder] = kept
        }
    }

    static func getPersistedTimestamp(bundleIdentifier: String, windowTitle: String?) -> PersistedWindowEntry? {
        lock.lock()
        defer { lock.unlock() }

        if cache == nil {
            let entries = unexpired(Defaults[.persistedWindowOrder])
            cache = Dictionary(entries.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
            DebugLogger.log("WindowOrderPersistence", details: "Loaded \(entries.count) persisted entries")
        }
        let targetKey = "\(bundleIdentifier)|\(windowTitle ?? "")"
        return cache?[targetKey]
    }

    static func saveOrder(from allWindows: [WindowInfo]) {
        var entries: [PersistedWindowEntry] = []

        for window in allWindows {
            guard let bundleId = window.app.bundleIdentifier else { continue }

            let entry = PersistedWindowEntry(
                bundleIdentifier: bundleId,
                windowTitle: window.windowName ?? "",
                lastAccessedTime: window.lastAccessedTime,
                creationTime: window.creationTime
            )
            entries.append(entry)
        }

        var seenKeys = Set<String>()
        var dedupedEntries: [PersistedWindowEntry] = []
        let sortedByRecent = unexpired(entries).sorted { $0.lastAccessedTime > $1.lastAccessedTime }

        for entry in sortedByRecent {
            if !seenKeys.contains(entry.key) {
                seenKeys.insert(entry.key)
                dedupedEntries.append(entry)
            }
        }

        let finalEntries = Array(dedupedEntries.prefix(500))
        Defaults[.persistedWindowOrder] = finalEntries
        DebugLogger.log("WindowOrderPersistence", details: "Saved \(finalEntries.count) entries on quit")
    }
}
