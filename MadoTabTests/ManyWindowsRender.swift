import AppKit
@testable import MadoTab
import SwiftUI
import Testing

/// Draws the switcher with many windows into the folder named by MADOTAB_RENDER. Skipped otherwise.
@MainActor struct ManyWindowsRender {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MADOTAB_RENDER"] != nil), arguments: [12, 40, 80])
    func draw(count: Int) throws {
        let folder = try #require(ProcessInfo.processInfo.environment["MADOTAB_RENDER"])
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let state = SwitcherState()
        state.reset(to: (0 ..< count).map { .windowlessEntry(for: apps[$0 % apps.count]) }, selecting: 1)
        let screen = CGSize(width: 2560, height: 1410)
        state.layout = .fitting(count: count, previewSize: PreviewSize.medium.size, limit: 5, screen: screen)
        let size = CGSize(width: state.layout.panelSize.width, height: min(state.layout.panelSize.height, screen.height))
        let view = NSHostingView(rootView: SwitcherView(state: state) { _ in }.background(.gray))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: folder + "/many-\(count).png"))
        print("RENDER", count, state.layout.columns, state.layout.previewSize, size)
    }
}
