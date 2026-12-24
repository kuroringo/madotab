import AppKit
import Defaults
import os

/// Preview sizes offered in the menu bar menu.
enum PreviewSize: CaseIterable {
    case small, medium, large

    var size: CGSize {
        switch self {
        case .small: CGSize(width: 200, height: 125)
        case .medium: CGSize(width: 300, height: 187.5)
        case .large: CGSize(width: 450, height: 281.25)
        }
    }

    var localizedName: String {
        switch self {
        case .small: String(localized: "Small")
        case .medium: String(localized: "Medium")
        case .large: String(localized: "Large")
        }
    }

    /// Nil when a custom size was set in Settings.
    static var current: PreviewSize? {
        allCases.first { $0.size == getWindowSize() }
    }

    private static let changedAt = OSAllocatedUnfairLock(initialState: Date.distantPast)

    /// Images captured before the last size change have the wrong resolution.
    static func isCurrentResolution(capturedAt: Date) -> Bool {
        capturedAt >= changedAt.withLock { $0 }
    }

    @MainActor
    func apply() {
        Defaults[.previewWidth] = size.width
        Defaults[.previewHeight] = size.height
        Self.changedAt.withLock { $0 = Date() }
        SharedPreviewWindowCoordinator.activeInstance?.windowSize = getWindowSize()
        Task(priority: .utility) { await WindowUtil.updateAllWindowsInCurrentSpace() }
    }
}

/// Keeps window images only as large as they are drawn.
enum PreviewImageScaler {
    /// Nil when images are also shown at full size, so they must keep their resolution.
    static var targetPixelSize: CGSize? {
        guard Defaults[.previewHoverAction] == .none else { return nil }
        let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        let size = getWindowSize()
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    /// How much an image must be scaled to fill the preview while keeping its proportions.
    static func fitScale(for image: CGSize, target: CGSize) -> CGFloat {
        min(target.width / max(image.width, 1), target.height / max(image.height, 1))
    }

    static func downscaled(_ image: CGImage, target: CGSize) -> CGImage {
        let scale = fitScale(for: CGSize(width: image.width, height: image.height), target: target)
        guard scale < 1 else { return image }
        let width = Int((CGFloat(image.width) * scale).rounded(.up))
        let height = Int((CGFloat(image.height) * scale).rounded(.up))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }
}
