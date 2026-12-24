import Carbon.HIToolbox
import CoreGraphics

/// Decides what a key press means for the switcher. Knows nothing about event taps, so it can be tested.
struct KeyInterpreter {
    enum Command: Equatable {
        case tab(backward: Bool)
        case move(ArrowDirection)
        case commit
        case cancel
    }

    private(set) var isSwitching = false

    /// Letting go of Command picks the selected window.
    mutating func modifiersChanged(_ flags: CGEventFlags) -> Command? {
        guard isSwitching, !flags.contains(.maskCommand) else { return nil }
        isSwitching = false
        return .commit
    }

    mutating func keyDown(_ keyCode: Int, _ flags: CGEventFlags) -> (command: Command?, isConsumed: Bool) {
        guard flags.contains(.maskCommand) else { return (nil, false) }
        if keyCode == kVK_Tab, flags.isDisjoint(with: [.maskControl, .maskAlternate]) {
            isSwitching = true
            return (.tab(backward: flags.contains(.maskShift)), true)
        }
        guard isSwitching else { return (nil, false) }

        switch keyCode {
        case kVK_LeftArrow: return (.move(.left), true)
        case kVK_RightArrow: return (.move(.right), true)
        case kVK_UpArrow: return (.move(.up), true)
        case kVK_DownArrow: return (.move(.down), true)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            isSwitching = false
            return (.commit, true)
        case kVK_Escape:
            isSwitching = false
            return (.cancel, true)
        default:
            // Must not reach the app behind the switcher: Cmd+Q would quit it.
            return (nil, true)
        }
    }
}
