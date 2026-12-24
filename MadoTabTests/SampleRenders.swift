import AppKit
@testable import MadoTab
import SwiftUI
import Testing

/// Draws the switcher with made-up windows into the folder named by MADOTAB_RENDER, for the README and for looking at
/// layouts with many windows. Skipped otherwise.
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["MADOTAB_RENDER"] != nil))
struct SampleRenders {
    private static let titles = ["旅行の計画", "議事録 12月", "写真の整理", "予算 2027", "レシピ集", "読書メモ", "企画書の下書き", "予定表"]

    @Test(arguments: [8, 40, 80]) func draw(count: Int) throws {
        let folder = try #require(ProcessInfo.processInfo.environment["MADOTAB_RENDER"])
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let windows = (0 ..< count).map { window($0, app: apps[$0 % apps.count]) }
        let screen = CGSize(width: 2560, height: 1410)
        let state = SwitcherState()
        state.reset(to: windows, selecting: 1)
        state.layout = .fitting(count: count, previewSize: PreviewSize.medium.size, limit: count == 8 ? 4 : nil, screen: screen)
        let size = CGSize(width: state.layout.panelSize.width, height: min(state.layout.panelSize.height, screen.height))

        let sky = LinearGradient(colors: [Color(red: 0.36, green: 0.42, blue: 0.68), Color(red: 0.62, green: 0.66, blue: 0.85)], startPoint: .top, endPoint: .bottom)
        let view = NSHostingView(rootView: SwitcherView(state: state) { _ in }.background(sky))
        let host = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        host.contentView = view
        view.layoutSubtreeIfNeeded()
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: folder + "/sample-\(count).png"))
    }

    private struct MadeUpWindow: WindowPropertiesProviding {
        let windowID: CGWindowID
        let frame = CGRect(x: 0, y: 0, width: 960, height: 600)
        let title: String?
        let owningApplicationBundleIdentifier: String? = nil
        let owningApplicationProcessID: pid_t? = nil
        let isOnScreen = true
        let windowLayer = 0
    }

    private func window(_ index: Int, app: NSRunningApplication) -> WindowInfo {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        return WindowInfo(
            windowProvider: MadeUpWindow(windowID: CGWindowID(index + 1), title: Self.titles[index % Self.titles.count]),
            app: app, image: page(index), axElement: element, appAxElement: element, closeButton: nil,
            lastAccessedTime: .now, isMinimized: false, isHidden: false, readsAXTitle: false
        )
    }

    /// A window with a title bar, a sidebar and some lines of text.
    private func page(_ index: Int) -> CGImage? {
        let tint = Color(hue: Double(index % 8) / 8, saturation: 0.45, brightness: 0.85)
        return ImageRenderer(content: VStack(spacing: 0) {
            HStack(spacing: 7) {
                ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0.opacity(0.8)).frame(width: 11) }
                Spacer()
            }
            .padding(12).background(Color(white: 0.93))
            HStack(spacing: 0) {
                tint.opacity(0.35).frame(width: 150)
                VStack(alignment: .leading, spacing: 13) {
                    RoundedRectangle(cornerRadius: 4).fill(tint).frame(width: 230, height: 24)
                    ForEach(0 ..< 9, id: \.self) { line in
                        RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.8)).frame(width: 400 - CGFloat((line * 67 + index * 41) % 150), height: 10)
                    }
                    Spacer()
                }
                .padding(26).frame(maxWidth: .infinity, alignment: .leading).background(.white)
            }
        }
        .frame(width: 640, height: 400)).cgImage
    }
}
