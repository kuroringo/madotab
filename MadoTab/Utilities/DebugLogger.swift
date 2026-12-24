import Foundation
import os

/// Diagnostics for Console.app. Nothing is written to files, and macOS hides the details because they can contain window titles.
enum DebugLogger {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "MadoTab", category: "Windows")

    static func log(_ operation: String, details: String? = nil) {
        logger.debug("\(operation, privacy: .public) \(details ?? "", privacy: .private)")
    }
}

extension DebugLogger {
    static func measure<T>(_ operation: String, details: String? = nil, _ work: () throws -> T) rethrows -> T {
        let start = ContinuousClock.now
        defer { log(operation, details: "\(ContinuousClock.now - start) \(details ?? "")") }
        return try work()
    }

    static func measureAsync<T>(_ operation: String, details: String? = nil, _ work: () async throws -> T) async rethrows -> T {
        let start = ContinuousClock.now
        defer { log(operation, details: "\(ContinuousClock.now - start) \(details ?? "")") }
        return try await work()
    }
}
