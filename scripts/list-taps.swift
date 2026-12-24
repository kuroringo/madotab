// Shows, from outside the app, which input MadoTab is receiving right now.
// Usage: swift scripts/list-taps.swift [seconds]
import AppKit

let seconds = CommandLine.arguments.count > 1 ? Double(CommandLine.arguments[1]) ?? 0 : 0
let names: [(CGEventType, String)] = [(.keyDown, "keyDown"), (.keyUp, "keyUp"), (.flagsChanged, "modifiers"), (.leftMouseDown, "click"), (.scrollWheel, "scroll"), (.mouseMoved, "move")]

func snapshot() -> String {
    guard let pid = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "io.github.kuroringo.madotab" })?.processIdentifier else { return "MadoTab is not running" }
    var count: UInt32 = 0
    CGGetEventTapList(0, nil, &count)
    var taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
    CGGetEventTapList(count, &taps, &count)
    let mine = taps.prefix(Int(count)).filter { $0.tappingProcess == pid }
    if mine.isEmpty { return "no taps" }
    return mine.map { tap in
        let events = names.filter { tap.eventsOfInterest & (1 << $0.0.rawValue) != 0 }.map(\.1).joined(separator: "+")
        return "\(tap.enabled ? "ON " : "off") \(events)"
    }.sorted().joined(separator: " | ")
}

var last = ""
let end = Date().addingTimeInterval(seconds)
repeat {
    let now = snapshot()
    if now != last { print(String(format: "%.2f", ProcessInfo.processInfo.systemUptime), now); fflush(stdout); last = now }
    usleep(10000)
} while Date() < end
