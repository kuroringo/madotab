import Cocoa
import Defaults

extension NSScreen {
    static func screenFromQuartzPoint(_ point: CGPoint) -> NSScreen {
        let pointInScreenCoordinates = CGPoint(x: point.x, y: NSScreen.screens.first!.frame.maxY - point.y)

        // NSMouseInRect(_, _, false) is inclusive at a frame's top edge, so a window
        // flush with the top of a screen still matches; NSPointInRect would exclude it.
        return NSScreen.screens.first { NSMouseInRect(pointInScreenCoordinates, $0.frame, false) }
            ?? pointInScreenCoordinates.screen()
            ?? NSScreen.main!
    }

    static func screen(containing frame: CGRect) -> NSScreen? {
        func overlap(_ screen: NSScreen) -> CGFloat {
            let intersection = screen.frame.intersection(frame)
            return intersection.isNull ? 0 : intersection.width * intersection.height
        }
        guard let best = screens.max(by: { overlap($0) < overlap($1) }), overlap(best) > 0 else { return main }
        return best
    }

    /// Returns the screen frame in CG global coordinate space (origin top-left, Y increases downward).
    var cgFrame: CGRect {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return frame }
        return CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }
}

extension NSScreen {

    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    static var systemMain: NSScreen? {
        screens.first
    }

    /// A user-facing display name including resolution and "(Main)" suffix if applicable.
    var displayName: String {
        let isMain = self == NSScreen.systemMain
        var name = localizedName
        if name.isEmpty {
            if let displayID {
                name = String(format: NSLocalizedString("Display %u", comment: "Generic display name with CGDirectDisplayID"), displayID)
            } else {
                name = String(localized: "Unknown Display")
            }
        }
        return name + (isMain ? " (Main)" : "")
    }

    /// Persistent identifier backed by the display's hardware UUID; CGDirectDisplayID is reassigned across reboots.
    func uniqueIdentifier() -> String {
        if let displayID, let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() {
            return CFUUIDCreateString(nil, uuid) as String
        }
        return legacyIdentifier()
    }

    func legacyIdentifier() -> String {
        let components = [
            deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber as Any,
            frame.width,
            frame.height,
            deviceDescription[NSDeviceDescriptionKey("NSDeviceBitsPerSample")] as? NSNumber as Any,
            deviceDescription[NSDeviceDescriptionKey("NSDeviceColorSpaceName")] as? String as Any,
        ].compactMap { String(describing: $0) }

        return components.joined(separator: "-")
    }

}
