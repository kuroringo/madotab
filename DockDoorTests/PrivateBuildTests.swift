import AppKit
import Defaults
@testable import DockDoor
import Foundation
import Testing

struct WindowOrderRetentionTests {
    private func entry(_ title: String, age: TimeInterval, now: Date) -> WindowOrderPersistence.PersistedWindowEntry {
        .init(bundleIdentifier: "test", windowTitle: title, lastAccessedTime: now.addingTimeInterval(-age), creationTime: now)
    }

    @Test func dropsTitlesOlderThanRetention() {
        let now = Date()
        let hour: TimeInterval = 3600
        let kept = WindowOrderPersistence.unexpired(
            [entry("recent", age: hour, now: now), entry("edge", age: 23.9 * hour, now: now), entry("old", age: 24.1 * hour, now: now)],
            now: now
        )
        #expect(kept.map(\.windowTitle) == ["recent", "edge"])
    }

    @Test func purgeRemovesExpiredTitlesFromStorage() {
        let original = Defaults[.persistedWindowOrder]
        defer { Defaults[.persistedWindowOrder] = original }
        let now = Date()
        Defaults[.persistedWindowOrder] = [entry("recent", age: 60, now: now), entry("old", age: 25 * 3600, now: now)]
        WindowOrderPersistence.purgeExpired()
        #expect(Defaults[.persistedWindowOrder].map(\.windowTitle) == ["recent"])
    }
}

struct KeyTapGatingTests {
    private let commandTab = UserKeyBind(keyCode: 48, modifierFlags: 1_048_840)
    private let optionTab = UserKeyBind(keyCode: 48, modifierFlags: 524_576)

    @Test func plainAndShiftedTypingIsNotReceived() {
        #expect(!KeybindHelper.holdsShortcutModifiers([], for: [commandTab]))
        #expect(!KeybindHelper.holdsShortcutModifiers([.maskShift, .maskAlphaShift, .maskNonCoalesced], for: [commandTab, optionTab]))
        #expect(!KeybindHelper.holdsShortcutModifiers(.maskAlternate, for: [commandTab]))
    }

    @Test func shortcutModifierIsReceived() {
        #expect(KeybindHelper.holdsShortcutModifiers([.maskCommand, .maskNonCoalesced], for: [commandTab]))
        #expect(KeybindHelper.holdsShortcutModifiers([.maskCommand, .maskShift], for: [commandTab]))
    }

    @Test func modifierlessShortcutNeedsEveryKey() {
        #expect(KeybindHelper.holdsShortcutModifiers([], for: [UserKeyBind(keyCode: 105, modifierFlags: 0)]))
    }
}

struct PreviewImageScalerTests {
    private let target = CGSize(width: 600, height: 375)

    private func image(_ width: Int, _ height: Int) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    @Test func largeWindowIsReducedToThePreview() {
        let result = PreviewImageScaler.downscaled(image(2560, 1440), target: target)
        #expect(result.width == 600)
        #expect(result.height == 338)
    }

    @Test func smallWindowIsNeverEnlarged() {
        let result = PreviewImageScaler.downscaled(image(400, 300), target: target)
        #expect(result.width == 400 && result.height == 300)
    }

    @Test func presetsKeepTheSameProportions() {
        #expect(PreviewSize.allCases.allSatisfy { $0.size.width / $0.size.height == 1.6 })
    }
}

struct SwitcherColumnLimitTests {
    @Test(arguments: [2, 3, 6]) func rowsNeverExceedTheLimit(limit: Int) throws {
        let screen = try #require(NSScreen.screens.first)
        let (columns, rows) = WindowPreviewHoverContainer.calculateEffectiveMaxColumnsAndRows(
            bestGuessMonitor: screen, overallMaxDimensions: CGPoint(x: 200, y: 125), dockPosition: .bottom,
            isWindowSwitcherActive: true, previewMaxColumns: 2, previewMaxRows: 1, switcherMaxRows: limit, totalItems: 20
        )
        #expect(columns == limit)
        let chunks = WindowPreviewHoverContainer.chunkArray(items: Array(0 ..< 20), isHorizontal: true, maxColumns: columns, maxRows: rows, fillToLimit: true)
        #expect(chunks.allSatisfy { $0.count <= limit } && chunks.joined().count == 20)
    }
}
