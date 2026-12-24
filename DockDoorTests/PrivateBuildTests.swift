import CoreGraphics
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
