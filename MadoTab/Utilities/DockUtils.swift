import Cocoa

class DockUtils {
    static var runningDock: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
    }

}
