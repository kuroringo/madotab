import CoreGraphics
import Defaults

extension Defaults.Keys {
    static let previewWidth = Key<CGFloat>("previewWidth", default: PreviewSize.medium.size.width)
    static let previewHeight = Key<CGFloat>("previewHeight", default: PreviewSize.medium.size.height)
    static let showsMenuBarIcon = Key<Bool>("showsMenuBarIcon", default: true)
    /// Nil means automatic.
    static let maxColumns = Key<Int?>("maxColumns")

    static let persistedWindowOrder = Key<[WindowOrderPersistence.PersistedWindowEntry]>("persistedWindowOrder", default: [])
    static let launched = Key<Bool>("launched", default: false)
}
