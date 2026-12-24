import Foundation
import os

/// Diagnostics for Console.app. Nothing is written to files, and macOS hides the details because they can contain window titles.
/// Costs nothing unless debug messages are being recorded.
enum DebugLogger {
    private static let log = OSLog(subsystem: Bundle.main.bundleIdentifier ?? "MadoTab", category: "Windows")
    private static var isRecording: Bool { log.isEnabled(type: .debug) }

    static func log(_ operation: String, details: @autoclosure () -> String = "") {
        guard isRecording else { return }
        let details = details()
        Logger(log).debug("\(operation, privacy: .public) \(details, privacy: .private)")
    }

    static func measure<T>(_ operation: String, details: @autoclosure () -> String = "", _ work: () throws -> T) rethrows -> T {
        guard isRecording else { return try work() }
        let start = ContinuousClock.now
        defer { log(operation, details: "\(ContinuousClock.now - start) \(details())") }
        return try work()
    }

    static func measureAsync<T>(_ operation: String, details: @autoclosure () -> String = "", _ work: () async throws -> T) async rethrows -> T {
        guard isRecording else { return try await work() }
        let start = ContinuousClock.now
        defer { log(operation, details: "\(ContinuousClock.now - start) \(details())") }
        return try await work()
    }
}
