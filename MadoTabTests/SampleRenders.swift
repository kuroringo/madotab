import AppKit
@testable import MadoTab
import SwiftUI
import Testing

/// Draws the switcher with made-up windows into the folder named by MADOTAB_RENDER, for the README and for looking at
/// layouts with many windows. Skipped otherwise.
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["MADOTAB_RENDER"] != nil))
struct SampleRenders {
    private static let samples = [
        SampleApp("Safari", "/System/Cryptexes/App/System/Applications/Safari.app", title: "京都の紅葉 見頃カレンダー"),
        SampleApp("メモ", "/System/Applications/Notes.app", title: "レシピ集"),
        SampleApp("テキストエディット", "/System/Applications/TextEdit.app", title: "議事録 12月.rtf"),
        SampleApp("プレビュー", "/System/Applications/Preview.app", title: "取扱説明書.pdf"),
        SampleApp("Finder", "/System/Library/CoreServices/Finder.app", title: "書類"),
        SampleApp("メール", "/System/Applications/Mail.app", title: "受信"),
        SampleApp("Safari", "/System/Cryptexes/App/System/Applications/Safari.app", title: "天気予報"),
        SampleApp("リマインダー", "/System/Applications/Reminders.app", title: "買い物"),
    ]

    @Test(arguments: [8, 40, 80]) func draw(count: Int) throws {
        let folder = try #require(ProcessInfo.processInfo.environment["MADOTAB_RENDER"])
        let windows = (0 ..< count).map { window($0, app: Self.samples[$0 % Self.samples.count]) }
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

    /// Stands in for a running app, so that the picture doesn't depend on what is open.
    private final class SampleApp: NSRunningApplication, @unchecked Sendable {
        private let name: String, path: String
        let title: String

        init(_ name: String, _ path: String, title: String) {
            (self.name, self.path, self.title) = (name, path, title)
            super.init()
        }

        override var localizedName: String? { name }
        override var icon: NSImage? { NSWorkspace.shared.icon(forFile: path) }
        override var bundleIdentifier: String? { nil }
        override var processIdentifier: pid_t { -1 }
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

    private func window(_ index: Int, app: SampleApp) -> WindowInfo {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        return WindowInfo(
            windowProvider: MadeUpWindow(windowID: CGWindowID(index + 1), title: app.title),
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
