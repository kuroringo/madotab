import Carbon.HIToolbox
@testable import MadoTab
import Testing

struct KeyInterpreterTests {
    @Test func plainTypingIsLeftAlone() {
        var keys = KeyInterpreter()
        #expect(keys.keyDown(kVK_ANSI_A, []) == (nil, false))
        #expect(keys.keyDown(kVK_Tab, []) == (nil, false))
        #expect(keys.modifiersChanged([]) == nil)
    }

    @Test func otherCommandShortcutsAreLeftAlone() {
        var keys = KeyInterpreter()
        #expect(keys.keyDown(kVK_ANSI_C, .maskCommand) == (nil, false))
        #expect(keys.keyDown(kVK_Tab, [.maskCommand, .maskControl]) == (nil, false))
        #expect(keys.keyDown(kVK_Tab, [.maskCommand, .maskAlternate]) == (nil, false))
        #expect(!keys.isSwitching)
    }

    @Test func lettingGoOfCommandCommitsOnce() {
        var keys = KeyInterpreter()
        #expect(keys.keyDown(kVK_Tab, .maskCommand) == (.tab(backward: false), true))
        #expect(keys.modifiersChanged([.maskCommand, .maskShift]) == nil)
        #expect(keys.keyDown(kVK_Tab, [.maskCommand, .maskShift]) == (.tab(backward: true), true))
        #expect(keys.modifiersChanged([]) == .commit)
        #expect(keys.modifiersChanged([]) == nil)
    }

    @Test func arrowsMoveWhileSwitching() {
        var keys = KeyInterpreter()
        #expect(keys.keyDown(kVK_LeftArrow, .maskCommand) == (nil, false))
        _ = keys.keyDown(kVK_Tab, .maskCommand)
        #expect(keys.keyDown(kVK_LeftArrow, .maskCommand) == (.move(.left), true))
        #expect(keys.keyDown(kVK_DownArrow, .maskCommand) == (.move(.down), true))
    }

    @Test func quitDoesNotReachTheAppBehind() {
        var keys = KeyInterpreter()
        _ = keys.keyDown(kVK_Tab, .maskCommand)
        #expect(keys.keyDown(kVK_ANSI_Q, .maskCommand) == (nil, true))
    }

    @Test func escapeCancelsAndNothingIsCommitted() {
        var keys = KeyInterpreter()
        _ = keys.keyDown(kVK_Tab, .maskCommand)
        #expect(keys.keyDown(kVK_Escape, .maskCommand) == (.cancel, true))
        #expect(keys.modifiersChanged([]) == nil)
    }
}

private func == (lhs: (command: KeyInterpreter.Command?, isConsumed: Bool), rhs: (KeyInterpreter.Command?, Bool)) -> Bool {
    lhs.command == rhs.0 && lhs.isConsumed == rhs.1
}

struct SwitcherLayoutTests {
    private func layout(_ count: Int, limit: Int = 5, width: CGFloat = 2560) -> SwitcherLayout {
        SwitcherLayout(count: count, previewSize: CGSize(width: 300, height: 187.5), limit: limit, availableWidth: width)
    }

    @Test func rowsRespectTheLimitAndTheScreen() {
        #expect(layout(12, limit: 5).rows.map(\.count) == [5, 5, 2])
        #expect(layout(12, limit: 8, width: 1440).columns == 4)
        #expect(layout(1, width: 100).columns == 1)
    }

    @Test func panelIsOnlyAsWideAsItsCards() {
        #expect(layout(7).panelSize == CGSize(width: 1680, height: 561))
        #expect(layout(1).panelSize.width == 384)
    }

    @Test func leftAndRightRunThroughAllWindows() {
        let layout = layout(7)
        #expect(layout.index(from: 4, moving: .right) == 5)
        #expect(layout.index(from: 6, moving: .right) == 0)
        #expect(layout.index(from: 0, moving: .left) == 6)
    }

    @Test func upAndDownKeepTheColumn() {
        let layout = layout(7)
        #expect(layout.index(from: 1, moving: .down) == 6)
        #expect(layout.index(from: 6, moving: .up) == 1)
        #expect(layout.index(from: 4, moving: .down) == 6)
        #expect(layout.index(from: 1, moving: .up) == 6)
    }

    @Test func previewsShrinkOnlyWhenTheyDoNotFit() {
        let screen = CGSize(width: 2560, height: 1410), size = CGSize(width: 300, height: 187.5)
        #expect(SwitcherLayout.fitting(count: 25, previewSize: size, limit: 5, screen: screen).previewSize == size)
        let many = SwitcherLayout.fitting(count: 40, previewSize: size, limit: 5, screen: screen)
        #expect(many.previewSize.width < 300 && many.panelSize.height <= screen.height)
        let tooMany = SwitcherLayout.fitting(count: 200, previewSize: size, limit: 5, screen: screen)
        #expect(tooMany.previewSize.width >= SwitcherLayout.minimumPreviewWidth && tooMany.panelSize.height > screen.height)
    }

    @Test func automaticUsesTheWholeWidthOnlyWhenItHasTo() {
        let screen = CGSize(width: 2560, height: 1410), small = CGSize(width: 200, height: 125)
        #expect(SwitcherLayout.fitting(count: 30, previewSize: small, limit: nil, screen: screen).columns == 8)
        let many = SwitcherLayout.fitting(count: 80, previewSize: CGSize(width: 300, height: 187.5), limit: nil, screen: screen)
        #expect(many.columns > 8 && many.panelSize.height <= screen.height)
    }
}
