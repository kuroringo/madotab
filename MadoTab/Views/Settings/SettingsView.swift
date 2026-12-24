import Defaults
import LaunchAtLogin
import SwiftUI

final class SettingsManager: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    func showSettings() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            window.styleMask = [.titled, .closable]
            window.title = "MadoTab"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        WindowUtil.purgeAppCache(with: ProcessInfo.processInfo.processIdentifier)
        NSApp.setActivationPolicy(.accessory)
    }
}

struct SettingsView: View {
    @StateObject private var permissions = PermissionsChecker()
    @Default(.previewWidth) private var previewWidth
    @Default(.maxColumns) private var maxColumns
    @Default(.showsMenuBarIcon) private var showsMenuBarIcon

    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
    private static let repository = URL(string: "https://github.com/ejbills/DockDoor")!

    var body: some View {
        Form {
            Section {
                LaunchAtLogin.Toggle(String(localized: "Launch MadoTab at login"))
                Toggle(isOn: $showsMenuBarIcon) {
                    Text("Show menu bar icon")
                    if !showsMenuBarIcon {
                        Text("To see these settings again, open MadoTab from the Applications folder.")
                    }
                }
                Picker("Preview Size", selection: Binding(
                    get: { PreviewSize.allCases.first { $0.size.width == previewWidth } },
                    set: { $0?.apply() }
                )) {
                    ForEach(PreviewSize.allCases, id: \.self) { Text($0.localizedName).tag(Optional($0)) }
                }
                .pickerStyle(.segmented)
                Picker("Max Columns", selection: $maxColumns) {
                    Text("Automatic").tag(Defaults.Keys.maxColumns.defaultValue)
                    ForEach(2 ... 6, id: \.self) { Text(verbatim: "\($0)").tag($0) }
                }
            }

            Section("Permissions") {
                permissionRow(
                    SystemPreferencesHelper.accessibilityName,
                    isGranted: permissions.accessibilityPermission,
                    grant: SystemPreferencesHelper.openAccessibilityPreferences
                )
                permissionRow(
                    SystemPreferencesHelper.screenRecordingName,
                    isGranted: permissions.screenRecordingPermission,
                    grant: SystemPreferencesHelper.openScreenRecordingPreferences
                )
            }

            Section {
                LabeledContent {
                    Link("View Source Code", destination: Self.repository)
                } label: {
                    Text("Version \(Self.version)")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize()
    }

    private func permissionRow(_ name: String, isGranted: Bool, grant: @escaping () -> Void) -> some View {
        LabeledContent(name) {
            if isGranted {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Grant", action: grant)
            }
        }
    }
}
