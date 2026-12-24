import ApplicationServices
import Cocoa
import Defaults
import ScreenCaptureKit

let filteredBundleIdentifiers: [String] = ["com.apple.notificationcenterui"] // filters desktop widgets

protocol WindowPropertiesProviding {
    var windowID: CGWindowID { get }
    var frame: CGRect { get }
    var title: String? { get }
    var owningApplicationBundleIdentifier: String? { get }
    var owningApplicationProcessID: pid_t? { get }
    var isOnScreen: Bool { get }
    var windowLayer: Int { get }
}

extension SCWindow: WindowPropertiesProviding {
    var owningApplicationBundleIdentifier: String? {
        owningApplication?.bundleIdentifier
    }

    var owningApplicationProcessID: pid_t? {
        owningApplication?.processID
    }
}

enum WindowUtil {
    private static let desktopSpaceWindowCacheManager = SpaceWindowCacheManager()
    private static let operationTimeout: UInt64 = 10_000_000_000

    /// Runs an async operation with a timeout, returning nil if it exceeds the limit
    private static func withTimeout<T>(_ operation: @escaping () async -> T) async -> T? {
        let result = await withTaskGroup(of: T?.self) { group in
            group.addTask { await operation() }
            group.addTask {
                try? await Task.sleep(nanoseconds: operationTimeout)
                return nil
            }
            let result = await group.next() ?? nil
            group.cancelAll()
            return result
        }
        if result == nil {
            DebugLogger.log("WindowUtil", details: "Operation timed out after 10 seconds")
        }
        return result
    }

    /// Fetches SCShareableContent with built-in timeout protection
    static func getShareableContent(onScreenWindowsOnly: Bool) async -> SCShareableContent? {
        await withTimeout { try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: onScreenWindowsOnly) }.flatMap { $0 }
    }

    static func hasScreenRecordingPermission() -> Bool {
        PermissionsChecker.hasScreenRecordingPermission()
    }

    static func shouldCaptureWindowImages() -> Bool {
        hasScreenRecordingPermission()
    }

    private static let imageLifespan: TimeInterval = 30

    /// Returns window IDs that are cached with fresh images
    static func freshCachedWindowIDs(for pid: pid_t, from cachedWindows: Set<WindowInfo>? = nil) -> Set<CGWindowID> {
        let windows = cachedWindows ?? desktopSpaceWindowCacheManager.readCache(pid: pid)
        return Set(windows.compactMap { window -> CGWindowID? in
            guard window.image != nil,
                  Date().timeIntervalSince(window.imageCapturedTime) <= imageLifespan,
                  PreviewSize.isCurrentResolution(capturedAt: window.imageCapturedTime)
            else { return nil }
            return window.id
        })
    }

    // Track windows explicitly updated by bringWindowToFront to prevent observer duplication
    private static var timestampUpdates: [AXUIElement: Date] = [:]
    private static let updateTimestampLock = NSLock()
    private static let windowUpdateTimeWindow: TimeInterval = 1.5

    private static let captureError = NSError(
        domain: "WindowCaptureError",
        code: 1,
        userInfo: [NSLocalizedDescriptionKey: "Error encountered during image capture"]
    )
}

// MARK: - Cache Management

extension WindowUtil {
    /// Reads cached windows for an app without triggering any SCK/AX fetches.
    /// Returns immediately with whatever is in cache.
    static func readCachedWindows(for pid: pid_t) -> Set<WindowInfo> {
        deduplicatedByWindowID(desktopSpaceWindowCacheManager.readCache(pid: pid).filter {
            WindowOwnerResolver.ownerBelongsToDisplayApp($0.ownerApp, displayApp: $0.app)
        })
    }

    static func saveWindowOrderFromCache() {
        let allWindows = desktopSpaceWindowCacheManager.getAllWindows()
        WindowOrderPersistence.saveOrder(from: allWindows)
    }

    static func updateWindowCache(for app: NSRunningApplication, update: @escaping (inout Set<WindowInfo>) -> Void) {
        desktopSpaceWindowCacheManager.updateCache(pid: app.processIdentifier, update: update)
    }

    static func updateWindowDateTime(element: AXUIElement, app: NSRunningApplication) {
        updateTimestampLock.lock()
        defer { updateTimestampLock.unlock() }

        // Check if this window was recently updated
        let now = Date()
        if let lastUpdate = timestampUpdates[element],
           now.timeIntervalSince(lastUpdate) < windowUpdateTimeWindow
        {
            // Clean up expired timestamp entries
            cleanupExpiredUpdates(currentTime: now)
            return // Skip update
        }

        let windowID = try? element.cgWindowId()
        desktopSpaceWindowCacheManager.updateCache(pid: app.processIdentifier) { windowSet in
            if let index = windowSet.firstIndex(where: { cachedWindow in
                if cachedWindow.axElement == element {
                    return true
                }
                guard let windowID else { return false }
                return cachedWindow.id == windowID
            }) {
                var updatedWindow = windowSet[index]
                updatedWindow.lastAccessedTime = now
                windowSet.remove(at: index)
                windowSet.insert(updatedWindow)
            }
        }

        timestampUpdates[element] = now
    }

    /// Updates window timestamp optimistically and records breadcrumb for observer deduplication
    static func updateTimestampOptimistically(for windowInfo: WindowInfo) {
        let now = Date()
        desktopSpaceWindowCacheManager.updateCache(pid: windowInfo.app.processIdentifier) { windowSet in
            if let index = windowSet.firstIndex(where: { $0.axElement == windowInfo.axElement || $0.id == windowInfo.id }) {
                var updatedWindow = windowSet[index]
                updatedWindow.lastAccessedTime = now
                windowSet.remove(at: index)
                windowSet.insert(updatedWindow)
            }
        }
    }

    /// Removes expired entries from timestamp tracking (must be called with lock held)
    static func cleanupExpiredUpdates(currentTime: Date) {
        timestampUpdates = timestampUpdates.filter { _, date in
            currentTime.timeIntervalSince(date) < windowUpdateTimeWindow
        }
    }

    static func updateCachedWindowState(_ windowInfo: WindowInfo, isMinimized: Bool? = nil, isHidden: Bool? = nil, spaceID: Int?? = nil, screenIdentifier: String?? = nil) {
        desktopSpaceWindowCacheManager.updateCache(pid: windowInfo.app.processIdentifier) { windowSet in
            if let existingIndex = windowSet.firstIndex(where: { $0.id == windowInfo.id || $0.axElement == windowInfo.axElement }) {
                var updatedWindow = windowSet[existingIndex]
                if let isMinimized {
                    updatedWindow.isMinimized = isMinimized
                }
                if let isHidden {
                    updatedWindow.isHidden = isHidden
                }
                if let spaceID {
                    updatedWindow.spaceID = spaceID
                }
                if let screenIdentifier {
                    updatedWindow.screenIdentifier = screenIdentifier
                }
                windowSet.remove(at: existingIndex)
                windowSet.insert(updatedWindow)
            }
        }
    }

}

// MARK: - Window Capture

extension WindowUtil {
    static func captureWindowImage(window: SCWindow, forceRefresh: Bool = false) async throws -> CGImage {
        guard let pid = window.owningApplication?.processID else {
            throw captureError
        }

        return try await captureWindowImage(
            windowID: window.windowID,
            pid: pid,
            windowTitle: window.title,
            forceRefresh: forceRefresh
        )
    }

    static func captureWindowImage(windowID: CGWindowID, pid: pid_t, windowTitle: String? = nil, forceRefresh: Bool = false) async throws -> CGImage {
        // CGSHWCaptureWindowList requires screen recording permission
        guard shouldCaptureWindowImages() else {
            throw captureError
        }

        // Check cache first if not forcing refresh
        if !forceRefresh {
            if let cachedWindow = desktopSpaceWindowCacheManager.readCache(pid: pid)
                .first(where: { $0.id == windowID && (windowTitle == nil || $0.windowName == windowTitle) }),
                let cachedImage = cachedWindow.image
            {
                if Date().timeIntervalSince(cachedWindow.imageCapturedTime) <= imageLifespan,
                   PreviewSize.isCurrentResolution(capturedAt: cachedWindow.imageCapturedTime)
                {
                    return cachedImage
                }
            }
        }

        let connectionID = CGSMainConnectionID()
        var windowIDUInt32 = UInt32(windowID)
        let entry = (CGWindowListCopyWindowInfo(.optionIncludingWindow, windowID) as? [[String: AnyObject]])?.first
        let bounds = (entry?[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
        // One pixel per point is plenty for windows larger than the preview; smaller ones need every pixel to stay sharp.
        let targetPixelSize = PreviewImageScaler.targetPixelSize
        let needsEveryPixel = bounds.map { PreviewImageScaler.fitScale(for: $0.size, target: targetPixelSize) > 1 } ?? false
        let qualityOption: CGSWindowCaptureOptions = needsEveryPixel ? .bestResolution : .nominalResolution
        let capturedWindows = CGSHWCaptureWindowList(
            connectionID,
            &windowIDUInt32,
            1,
            [.ignoreGlobalClipShape, .fullSize, qualityOption]
        ) as? [CGImage]
        let capturedImage = capturedWindows?.first
        let clipped = capturedImage.map { isClippedBySpaceTransition($0, bounds: bounds, windowID: windowID) } ?? false
        guard let capturedImage, !clipped else {
            throw captureError
        }
        let image = PreviewImageScaler.downscaled(capturedImage, target: targetPixelSize)
        guard !isBlank(image) else { throw captureError }
        return image
    }

    private static func isClippedBySpaceTransition(_ image: CGImage, bounds: CGRect?, windowID: CGWindowID) -> Bool {
        guard let bounds, bounds.width > 0, bounds.height > 0, image.height > 0 else { return false }
        let imageAspect = CGFloat(image.width) / CGFloat(image.height)
        let boundsAspect = bounds.width / bounds.height
        guard abs(imageAspect - boundsAspect) / boundsAspect > 0.02 else { return false }
        let spaces = Set(windowID.cgsSpaces().map { Int($0) })
        return !spaces.isEmpty && spaces.isDisjoint(with: currentActiveSpaceIDs())
    }

    /// Background tabs that were never drawn come out transparent or in a single color. Samples a grid of pixels.
    private static func isBlank(_ image: CGImage) -> Bool {
        guard image.bitsPerPixel == 32,
              let data = image.dataProvider?.data,
              let bytes = CFDataGetBytePtr(data),
              CFDataGetLength(data) >= image.height * image.bytesPerRow
        else { return false }
        var counts: [UInt32: Int] = [:]
        var total = 0
        // Leaves out the title and tab bar, which are there even when the content isn't.
        for y in stride(from: image.height / 8, to: image.height, by: max(image.height / 32, 1)) {
            for x in stride(from: 0, to: image.width, by: max(image.width / 32, 1)) {
                let pixel = UnsafeRawPointer(bytes).loadUnaligned(fromByteOffset: y * image.bytesPerRow + x * 4, as: UInt32.self)
                counts[pixel, default: 0] += 1
                total += 1
            }
        }
        // Rounded corners leave a few odd pixels.
        return Double(counts.values.max() ?? 0) > Double(total) * 0.99
    }

    static func cachedWindowElements(for pid: pid_t) -> [AXUIElement] {
        desktopSpaceWindowCacheManager.readCache(pid: pid).map(\.axElement)
    }

    static func isValidElement(_ element: AXUIElement) -> Bool {
        DebugLogger.measure("isValidElement") {
            var pid = pid_t(0)
            if AXUIElementGetPid(element, &pid) == .success, AXResponsiveness.isUnresponsive(pid) {
                return true
            }

            // Fast path: check geometry
            do {
                let position = try element.position()
                let size = try element.size()
                if position != nil, size != nil {
                    return true
                }
            } catch AxError.runtimeError {
                return true
            } catch {
                // Geometry check failed, fall through to AX windows list validation
            }

            // Slow path: enumerate windows
            do {
                if let pid = try element.pid() {
                    let appElement = AXUIElementCreateApplication(pid)
                    if let windows = try? appElement.windows() {
                        if let elementWindowId = try? element.cgWindowId() {
                            for window in windows {
                                if let windowId = try? window.cgWindowId(), windowId == elementWindowId {
                                    return true
                                }
                            }
                        }
                        for window in windows {
                            if CFEqual(element, window) {
                                return true
                            }
                        }
                    }
                }
            } catch {
                // Both checks failed
            }

            return false
        }
    }

    static func findWindow(matchingWindow window: SCWindow, in axWindows: [AXUIElement]) -> AXUIElement? {
        if let matchedWindow = axWindows.first(where: { axWindow in
            (try? axWindow.cgWindowId()) == window.windowID
        }) {
            return matchedWindow
        }

        let windowTitle = window.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        for axWindow in axWindows {
            if !windowTitle.isEmpty, let axTitle = try? axWindow.title(), isFuzzyMatch(windowTitle: windowTitle, axTitleString: axTitle) {
                return axWindow
            }

            if let axPosition = try? axWindow.position(), let axSize = try? axWindow.size(), axPosition != .zero, axSize != .zero {
                let positionThreshold: CGFloat = 10
                let sizeThreshold: CGFloat = 10

                let positionMatch = abs(axPosition.x - window.frame.origin.x) <= positionThreshold &&
                    abs(axPosition.y - window.frame.origin.y) <= positionThreshold

                let sizeMatch = abs(axSize.width - window.frame.size.width) <= sizeThreshold &&
                    abs(axSize.height - window.frame.size.height) <= sizeThreshold

                if positionMatch, sizeMatch {
                    return axWindow
                }
            }
        }

        return nil
    }

    static func isFuzzyMatch(windowTitle: String, axTitleString: String) -> Bool {
        let axTitleWords = axTitleString.lowercased().split(separator: " ")
        let windowTitleWords = windowTitle.lowercased().split(separator: " ")
        guard !windowTitleWords.isEmpty else { return false }

        let matchingWords = axTitleWords.filter { windowTitleWords.contains($0) }
        let matchPercentage = Double(matchingWords.count) / Double(windowTitleWords.count)

        return matchPercentage >= 0.90 || axTitleString.lowercased().contains(windowTitle.lowercased())
    }

}

// MARK: - Window Discovery

extension WindowUtil {
    static func isProcessAlive(_ pid: pid_t) -> Bool {
        pid > 0 && (kill(pid, 0) == 0 || errno == EPERM)
    }

    static func evictTerminatedApps() {
        let dead = desktopSpaceWindowCacheManager.cachedPIDs().filter { !isProcessAlive($0) }
        guard !dead.isEmpty else { return }
        for pid in dead {
            DebugLogger.log("evictTerminatedApp", details: "PID: \(pid)")
            purgeAppCache(with: pid)
        }
        Task { @MainActor in WindowManipulationObservers.didEvictTerminatedApps(dead) }
    }

    /// Every known window, the most recently used first.
    static func getAllWindowsOfAllApps() -> [WindowInfo] {
        evictTerminatedApps()
        return desktopSpaceWindowCacheManager.getAllWindows().sorted {
            $0.lastAccessedTime != $1.lastAccessedTime ? $0.lastAccessedTime > $1.lastAccessedTime : $0.id > $1.id
        }
    }

    static func getWindowlessRunningApps(existingWindows: [WindowInfo]) -> [WindowInfo] {
        let pidsWithWindows = Set(existingWindows.map(\.app.processIdentifier))
        let ownBundleId = Bundle.main.bundleIdentifier

        return LauncherShortcutResolver.resolvingInPlaceReexecs(NSWorkspace.shared.runningApplications)
            .filter { app in
                app.activationPolicy == .regular &&
                    !pidsWithWindows.contains(app.processIdentifier) &&
                    !WindowOwnerResolver.isAuxiliaryOwner(app) &&
                    !filteredBundleIdentifiers.contains(app.bundleIdentifier ?? "") &&
                    app.bundleIdentifier != ownBundleId
            }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
            .map { WindowInfo.windowlessEntry(for: $0) }
    }

    static func windowInfo(for axWindow: AXUIElement, app: NSRunningApplication, windowID: CGWindowID? = nil) -> WindowInfo? {
        guard let windowID = windowID ?? (try? axWindow.cgWindowId()) else { return nil }
        if let cached = readCachedWindows(for: app.processIdentifier).first(where: { $0.id == windowID }) {
            return cached
        }
        return WindowInfo(
            windowProvider: AXFallbackProvider(cgID: windowID),
            app: app,
            image: nil,
            axElement: axWindow,
            appAxElement: AXUIElementCreateApplication(app.processIdentifier),
            closeButton: try? axWindow.closeButton(),
            lastAccessedTime: Date(),
            isMinimized: (try? axWindow.isMinimized()) ?? false,
            isHidden: app.isHidden,
            readsAXTitle: false
        )
    }

    static func screenIdentifier(forWindowAt cgPosition: CGPoint) -> String? {
        NSScreen.screenFromQuartzPoint(cgPosition).uniqueIdentifier()
    }

    static func discoverWindowsViaAX(
        app: NSRunningApplication,
        excludeWindowIDs: Set<CGWindowID> = [],
        restorePersistedOrder: Bool = true
    ) async -> Int {
        let pid = app.processIdentifier

        if let bundleId = app.bundleIdentifier, filteredBundleIdentifiers.contains(bundleId) {
            purgeAppCache(with: pid)
            return 0
        }

        if AXResponsiveness.isUnresponsive(pid) {
            return 0
        }

        let appAX = AXUIElementCreateApplication(pid)
        let cgCandidates = getCGWindowCandidates(for: pid)
        let axWindows = AXUIElement.allWindows(pid, appElement: appAX, app: app, cgCandidates: cgCandidates)
        guard !axWindows.isEmpty else { return 0 }

        // Read cache once and compute sets to skip redundant processing
        let cachedWindows = desktopSpaceWindowCacheManager.readCache(pid: pid)
        let allCachedIDs = Set(cachedWindows.map(\.id))
        let freshCachedIDs = freshCachedWindowIDs(for: pid, from: cachedWindows)

        var axWindowsByID: [CGWindowID: AXUIElement]?
        let backgroundTabIDs = backgroundNativeTabIDs(in: cgCandidates) { id in
            if axWindowsByID == nil {
                axWindowsByID = Dictionary(axWindows.compactMap { window in
                    (try? window.cgWindowId()).map { ($0, window) }
                }, uniquingKeysWith: { first, _ in first })
            }
            return axWindowsByID?[id]
        }

        // Process AX windows with limited concurrency
        await LimitedConcurrency.forEachNonThrowing(axWindows, maxConcurrent: 4, timeout: 10) { axWin in
            try await captureAndCacheAXWindowInfo(
                axWindow: axWin,
                appAxElement: appAX,
                app: app,
                excludeWindowIDs: excludeWindowIDs,
                skipWindowIDs: freshCachedIDs,
                existingCachedIDs: allCachedIDs,
                cgCandidates: cgCandidates,
                backgroundNativeTabIDs: backgroundTabIDs,
                restorePersistedOrder: restorePersistedOrder
            )
        }

        return axWindows.count
    }

    static func updateNewWindowsForApp(_ app: NSRunningApplication, restorePersistedOrder: Bool = true) async {
        WindowManipulationObservers.ensureObserver(for: app)
        if shouldCaptureWindowImages() {
            if let content = await getShareableContent(onScreenWindowsOnly: false) {
                let appWindows = content.windows.filter { window in
                    WindowOwnerResolver.windowBelongsToDisplayApp(window, displayApp: app)
                }

                // Pre-compute fresh cached IDs to avoid repeated cache reads
                let freshCachedIDs = freshCachedWindowIDs(for: app.processIdentifier)

                await LimitedConcurrency.forEachNonThrowing(appWindows, maxConcurrent: 4, timeout: 10) { window in
                    try await captureAndCacheWindowInfo(window: window, displayApp: app, skipWindowIDs: freshCachedIDs, restorePersistedOrder: restorePersistedOrder)
                }
            }
        }

        // AX fallback
        _ = await discoverWindowsViaAX(app: app, restorePersistedOrder: restorePersistedOrder)
        await refreshAXFallbackWindowImages(for: app.processIdentifier)
    }

    // MARK: - AX Fallback Discovery

    /// Discovers and caches windows via AX + CGS when SCK misses them (e.g., certain Adobe apps)
    private static func discoverNewWindowsViaAXFallback(app: NSRunningApplication) async {
        _ = await discoverWindowsViaAX(app: app)
    }

    static func updateAllWindowsInCurrentSpace() async {
        var processedPIDs = Set<pid_t>()

        if shouldCaptureWindowImages() {
            if let content = await getShareableContent(onScreenWindowsOnly: false) {
                var displayAppsByOwner: [pid_t: NSRunningApplication] = [:]
                let windowAppPairs: [(window: SCWindow, displayApp: NSRunningApplication, ownerApp: NSRunningApplication)] = content.windows.compactMap { window in
                    guard let scApp = window.owningApplication,
                          !filteredBundleIdentifiers.contains(scApp.bundleIdentifier),
                          let ownerApp = LauncherShortcutResolver.application(forProcessIdentifier: scApp.processID)
                    else { return nil }
                    let displayApp = displayAppsByOwner[ownerApp.processIdentifier] ?? WindowOwnerResolver.displayApp(forOwner: ownerApp)
                    displayAppsByOwner[ownerApp.processIdentifier] = displayApp
                    return (window, displayApp, ownerApp)
                }

                for pair in windowAppPairs {
                    processedPIDs.insert(pair.displayApp.processIdentifier)
                }

                // Pre-compute fresh cached IDs per app to avoid repeated cache reads
                let freshCachedIDsByPID: [pid_t: Set<CGWindowID>] = {
                    var result: [pid_t: Set<CGWindowID>] = [:]
                    for pid in processedPIDs {
                        result[pid] = freshCachedWindowIDs(for: pid)
                    }
                    return result
                }()

                await LimitedConcurrency.forEachNonThrowing(windowAppPairs, maxConcurrent: 4, timeout: 10) { pair in
                    let skipIDs = freshCachedIDsByPID[pair.displayApp.processIdentifier] ?? []
                    try await captureAndCacheWindowInfo(
                        window: pair.window,
                        displayApp: pair.displayApp,
                        ownerApp: pair.ownerApp,
                        skipWindowIDs: skipIDs
                    )
                }
            }
        }

        // AX fallback
        let runningApps = LauncherShortcutResolver.resolvingInPlaceReexecs(NSWorkspace.shared.runningApplications).filter {
            $0.activationPolicy == .regular &&
                !WindowOwnerResolver.isAuxiliaryOwner($0) &&
                !filteredBundleIdentifiers.contains($0.bundleIdentifier ?? "")
        }

        for app in runningApps {
            let pid = app.processIdentifier
            WindowManipulationObservers.ensureObserver(for: app)
            await discoverNewWindowsViaAXFallback(app: app)
            processedPIDs.insert(pid)
        }

        // Purify cache and refresh images
        for pid in processedPIDs {
            _ = await purifyAppCache(with: pid, removeAll: false)
            await refreshAXFallbackWindowImages(for: pid)
        }
    }

    /// Refresh images for windows discovered via AX fallback (no SCWindow available)
    private static func refreshAXFallbackWindowImages(for pid: pid_t) async {
        let windows = desktopSpaceWindowCacheManager.readCache(pid: pid)
        guard !windows.isEmpty else { return }
        guard shouldCaptureWindowImages() else { return }

        // Pre-compute fresh cached IDs to skip - use already-fetched windows
        let freshCachedIDs = freshCachedWindowIDs(for: pid, from: windows)

        // Filter to AX-only windows with valid elements, removing invalid ones from cache
        let axOnlyWindows = windows.filter { $0.scWindow == nil }
        var validWindows: [WindowInfo] = []
        for window in axOnlyWindows {
            // Skip windows with fresh cache
            if freshCachedIDs.contains(window.id) { continue }
            if !isValidElement(window.axElement) {
                desktopSpaceWindowCacheManager.removeFromCache(pid: pid, windowId: window.id)
            } else {
                validWindows.append(window)
            }
        }

        // Process valid windows with limited concurrency
        await LimitedConcurrency.forEachNonThrowing(validWindows, maxConcurrent: 4, timeout: 10) { window in
            let image = try await captureWindowImage(windowID: window.id, pid: pid, windowTitle: window.windowName, forceRefresh: true)
            var updated = window
            updated.image = image
            updated.spaceID = window.id.cgsSpaces().first.map { Int($0) }
            updateDesktopSpaceWindowCache(with: updated)
        }
    }

    static func captureAndCacheWindowInfo(
        window: SCWindow,
        displayApp: NSRunningApplication,
        ownerApp: NSRunningApplication? = nil,
        skipWindowIDs: Set<CGWindowID> = [],
        restorePersistedOrder: Bool = true
    ) async throws {
        let windowID = window.windowID
        guard let ownerApp = ownerApp ?? WindowOwnerResolver.ownerApp(for: window) else {
            return
        }
        let displayPid = displayApp.processIdentifier
        let ownerPid = ownerApp.processIdentifier

        // Fast path: skip if pre-computed by caller as fresh cached
        if skipWindowIDs.contains(windowID) {
            return
        }

        guard window.owningApplication != nil else {
            return
        }
        guard window.isOnScreen else {
            return
        }
        guard window.windowLayer == 0 else {
            return
        }
        guard window.frame.size.width >= AXMinWindowSize.width, window.frame.size.height >= AXMinWindowSize.height else {
            return
        }

        let bundleId = displayApp.bundleIdentifier
        if let bundleId, filteredBundleIdentifiers.contains(bundleId) {
            purgeAppCache(with: displayPid)
            return
        }

        guard ownerApp.activationPolicy != .prohibited, !AXResponsiveness.isUnresponsive(ownerPid) else {
            return
        }

        let ownerAppElement = AXUIElementCreateApplication(ownerPid)

        let windowRef: AXUIElement
        if let cached = desktopSpaceWindowCacheManager.readCache(pid: displayPid).first(where: { $0.id == windowID }),
           isValidElement(cached.axElement)
        {
            windowRef = cached.axElement
        } else {
            let axWindows = AXUIElement.allWindows(ownerPid, appElement: ownerAppElement, app: displayApp)
            guard let matched = findWindow(matchingWindow: window, in: axWindows) else {
                return
            }
            windowRef = matched
        }

        let closeButton = try? windowRef.closeButton()
        let minimizeButton = try? windowRef.minimizeButton()
        let minimizedState = (try? windowRef.isMinimized()) ?? false
        let hiddenState = displayApp.isHidden
        let attributes = WindowCandidateAttributes(axWindow: windowRef)
        let shouldWindowBeCaptured = (closeButton != nil) ||
            (minimizeButton != nil) ||
            WindowCandidateDiscriminator.isActualWindow(
                app: displayApp,
                windowID: windowID,
                level: windowID.cgsLevel(),
                attributes: attributes
            )

        if shouldWindowBeCaptured {
            let persistedData = restorePersistedOrder ? bundleId.flatMap {
                WindowOrderPersistence.getPersistedTimestamp(
                    bundleIdentifier: $0,
                    windowTitle: window.title
                )
            } : nil
            let lastAccessedTime = persistedData?.lastAccessedTime ?? Date.now
            let creationTime = persistedData?.creationTime

            var windowInfo = WindowInfo(
                windowProvider: window,
                app: displayApp,
                ownerApp: ownerApp,
                image: nil,
                axElement: windowRef,
                appAxElement: ownerAppElement,
                closeButton: closeButton,
                lastAccessedTime: lastAccessedTime,
                creationTime: creationTime,
                spaceID: window.windowID.cgsSpaces().first.map { Int($0) },
                screenIdentifier: screenIdentifier(forWindowAt: window.frame.origin),
                isMinimized: minimizedState,
                isHidden: hiddenState
            )

            if let image = try? await captureWindowImage(window: window) {
                windowInfo.image = image
                windowInfo.imageCapturedTime = Date()
            }
            updateDesktopSpaceWindowCache(with: windowInfo)
        }
    }

    static func captureAndCacheAXWindowInfo(
        axWindow: AXUIElement,
        appAxElement: AXUIElement,
        app: NSRunningApplication,
        excludeWindowIDs: Set<CGWindowID>,
        skipWindowIDs: Set<CGWindowID> = [],
        existingCachedIDs: Set<CGWindowID> = [],
        cgCandidates: [[String: AnyObject]]? = nil,
        backgroundNativeTabIDs: Set<CGWindowID> = [],
        restorePersistedOrder: Bool = true
    ) async throws {
        guard var info = buildAXWindowInfo(
            axWindow: axWindow,
            appAxElement: appAxElement,
            app: app,
            excludeWindowIDs: excludeWindowIDs,
            skipWindowIDs: skipWindowIDs,
            existingCachedIDs: existingCachedIDs,
            cgCandidates: cgCandidates,
            backgroundNativeTabIDs: backgroundNativeTabIDs,
            restorePersistedOrder: restorePersistedOrder
        ) else { return }

        if let image = try? await captureWindowImage(windowID: info.id, pid: app.processIdentifier, windowTitle: info.windowName) {
            info.image = image
            info.imageCapturedTime = Date()
        }

        updateDesktopSpaceWindowCache(with: info)
    }

    private static let createdWindowRetryDelays: [UInt64] = [0, 100_000_000, 250_000_000, 500_000_000, 1_000_000_000]
    private static let createdWindowsInFlightLock = NSLock()
    private static var createdWindowsInFlight = Set<AXUIElement>()

    static func cacheCreatedWindow(axWindow: AXUIElement, app: NSRunningApplication) async {
        let pid = app.processIdentifier
        guard app.activationPolicy != .prohibited, !AXResponsiveness.isUnresponsive(pid) else { return }
        if let bundleId = app.bundleIdentifier, filteredBundleIdentifiers.contains(bundleId) { return }

        var cgID: CGWindowID = 0
        guard _AXUIElementGetWindow(axWindow, &cgID) == .success, cgID != 0 else { return }

        let alreadyInFlight = createdWindowsInFlightLock.withLock {
            !createdWindowsInFlight.insert(axWindow).inserted
        }
        guard !alreadyInFlight else { return }
        defer {
            _ = createdWindowsInFlightLock.withLock {
                createdWindowsInFlight.remove(axWindow)
            }
        }

        let appAxElement = AXUIElementCreateApplication(pid)
        for delay in createdWindowRetryDelays {
            if delay > 0 {
                try? await Task.sleep(nanoseconds: delay)
            }
            if desktopSpaceWindowCacheManager.readCache(pid: pid).contains(where: { $0.id == cgID }) { return }
            let cgCandidates = getCGWindowCandidates(for: pid)
            guard isValidCGWindowCandidate(cgID, in: cgCandidates) else { continue }
            try? await captureAndCacheAXWindowInfo(
                axWindow: axWindow,
                appAxElement: appAxElement,
                app: app,
                excludeWindowIDs: [],
                cgCandidates: cgCandidates,
                restorePersistedOrder: false
            )
        }
    }

    private static func buildAXWindowInfo(
        axWindow: AXUIElement,
        appAxElement: AXUIElement,
        app: NSRunningApplication,
        excludeWindowIDs: Set<CGWindowID>,
        skipWindowIDs: Set<CGWindowID> = [],
        existingCachedIDs: Set<CGWindowID> = [],
        cgCandidates: [[String: AnyObject]]? = nil,
        backgroundNativeTabIDs: Set<CGWindowID> = [],
        restorePersistedOrder: Bool = true
    ) -> WindowInfo? {
        let pid = app.processIdentifier

        // Quick window ID check first (fast path)
        var cgID: CGWindowID = 0
        if _AXUIElementGetWindow(axWindow, &cgID) == .success, cgID != 0 {
            // Skip if already cached with fresh image (pre-computed by caller)
            if skipWindowIDs.contains(cgID) {
                return nil
            }
            guard !excludeWindowIDs.contains(cgID) else {
                return nil
            }
        }

        let attributes = WindowCandidateAttributes(axWindow: axWindow)

        let cgCandidates = cgCandidates ?? getCGWindowCandidates(for: pid)
        // Use pre-computed cached IDs if provided, otherwise read from cache
        let usedIDs = existingCachedIDs.isEmpty
            ? Set<CGWindowID>(desktopSpaceWindowCacheManager.readCache(pid: pid).map(\.id))
            : existingCachedIDs

        if cgID == 0 {
            if let mapped = mapAXToCG(attributes: attributes, candidates: cgCandidates, excluding: usedIDs) {
                cgID = mapped
            } else {
                return nil
            }
        }

        guard !excludeWindowIDs.contains(cgID) else {
            return nil
        }
        guard !usedIDs.contains(cgID) else {
            return nil
        }
        guard WindowCandidateDiscriminator.isActualWindow(
            app: app,
            windowID: cgID,
            level: cgID.cgsLevel(),
            attributes: attributes
        ) else {
            return nil
        }

        guard isValidCGWindowCandidate(cgID, in: cgCandidates) else {
            return nil
        }
        guard let cgEntry = findCGEntry(for: cgID, in: cgCandidates) else {
            return nil
        }

        let activeSpaceIDs = currentActiveSpaceIDs()
        guard shouldAcceptWindow(
            axWindow: axWindow,
            windowID: cgID,
            cgEntry: cgEntry,
            app: app,
            activeSpaceIDs: activeSpaceIDs,
            scBacked: false,
            backgroundNativeTabIDs: backgroundNativeTabIDs
        ) else {
            return nil
        }

        let windowTitle = attributes.title ?? cgID.cgsTitle()
        let minimizedState = (try? axWindow.isMinimized()) ?? false
        let hiddenState = app.isHidden

        let persistedData: WindowOrderPersistence.PersistedWindowEntry? = if restorePersistedOrder, let bundleId = app.bundleIdentifier {
            WindowOrderPersistence.getPersistedTimestamp(bundleIdentifier: bundleId, windowTitle: windowTitle)
        } else {
            nil
        }

        var info = WindowInfo(
            windowProvider: AXFallbackProvider(cgID: cgID),
            app: app,
            image: nil,
            axElement: axWindow,
            appAxElement: appAxElement,
            closeButton: try? axWindow.closeButton(),
            lastAccessedTime: persistedData?.lastAccessedTime ?? Date(),
            creationTime: persistedData?.creationTime,
            spaceID: cgID.cgsSpaces().first.map { Int($0) },
            screenIdentifier: attributes.position.flatMap { screenIdentifier(forWindowAt: $0) },
            isMinimized: minimizedState,
            isHidden: hiddenState
        )
        info.windowName = windowTitle
        if let position = attributes.position, let size = attributes.size {
            info.frame = CGRect(origin: position, size: size)
        }
        return info
    }

    private static let minUsableImageDimension = 10

    private static func preferredCachedWindow(_ first: WindowInfo, _ second: WindowInfo) -> WindowInfo {
        if first.scWindow == nil, second.scWindow != nil { return second }
        if first.scWindow != nil, second.scWindow == nil { return first }
        if first.image == nil, second.image != nil { return second }
        if first.image != nil, second.image == nil { return first }
        return first.lastAccessedTime >= second.lastAccessedTime ? first : second
    }

    private static func deduplicatedByWindowID(_ windows: Set<WindowInfo>) -> Set<WindowInfo> {
        var windowsByID: [CGWindowID: WindowInfo] = [:]
        for window in windows {
            if let existing = windowsByID[window.id] {
                windowsByID[window.id] = preferredCachedWindow(existing, window)
            } else {
                windowsByID[window.id] = window
            }
        }
        return Set(windowsByID.values)
    }

    static func updateDesktopSpaceWindowCache(with windowInfo: WindowInfo) {
        desktopSpaceWindowCacheManager.updateCache(pid: windowInfo.app.processIdentifier) { windowSet in
            let matchingWindows = windowSet.filter { $0.id == windowInfo.id || $0.axElement == windowInfo.axElement }
            let bestMatch = matchingWindows.reduce(nil as WindowInfo?) { best, window in
                guard let best else { return window }
                return preferredCachedWindow(best, window)
            }
            if let matchingWindow = bestMatch {
                var matchingWindowCopy = matchingWindow
                matchingWindowCopy.windowName = windowInfo.windowName
                if let newSpaceID = windowInfo.spaceID {
                    matchingWindowCopy.spaceID = newSpaceID
                }
                if let newScreen = windowInfo.screenIdentifier {
                    matchingWindowCopy.screenIdentifier = newScreen
                }
                matchingWindowCopy.isMinimized = windowInfo.isMinimized
                matchingWindowCopy.isHidden = windowInfo.isHidden

                let newImageIsTiny: Bool = if let img = windowInfo.image {
                    img.width < minUsableImageDimension || img.height < minUsableImageDimension
                } else {
                    true
                }

                if newImageIsTiny, matchingWindow.image != nil {
                    // Keep the existing cached image instead of replacing with a degenerate one
                } else {
                    matchingWindowCopy.image = windowInfo.image
                    matchingWindowCopy.imageCapturedTime = windowInfo.imageCapturedTime
                }

                for duplicate in matchingWindows {
                    windowSet.remove(duplicate)
                }
                windowSet.insert(matchingWindowCopy)
            } else {
                windowSet.insert(windowInfo)
            }
        }
    }

    static func removeWindowFromDesktopSpaceCache(with windowId: CGWindowID, in pid: pid_t) {
        desktopSpaceWindowCacheManager.removeFromCache(pid: pid, windowId: windowId)
    }

    static func purifyAppCache(with pid: pid_t, removeAll: Bool) async -> Set<WindowInfo>? {
        if removeAll {
            desktopSpaceWindowCacheManager.writeCache(pid: pid, windowSet: [])
            return nil
        } else {
            let existingWindowsSet = desktopSpaceWindowCacheManager.readCache(pid: pid)
            if existingWindowsSet.isEmpty {
                return nil
            }

            if !isProcessAlive(pid) {
                evictTerminatedApps()
                return nil
            }

            if AXResponsiveness.isUnresponsive(pid) {
                return existingWindowsSet
            }

            var purifiedSet = existingWindowsSet
            let cgCandidates = getCGWindowCandidates(for: pid)
            let activeSpaceIDs = currentActiveSpaceIDs()
            let backgroundTabIDs = backgroundNativeTabIDs(in: cgCandidates) { id in
                existingWindowsSet.first { $0.id == id }?.axElement
            }
            for window in existingWindowsSet {
                var shouldRemove = !isValidElement(window.axElement) ||
                    !WindowOwnerResolver.ownerBelongsToDisplayApp(window.ownerApp, displayApp: window.app)

                if !shouldRemove {
                    if let cgEntry = findCGEntry(for: window.id, in: cgCandidates) {
                        let hasValidCGWindow = isValidCGWindowCandidate(window.id, in: cgCandidates)
                        if !hasValidCGWindow, !window.isMinimized, !window.isHidden {
                            shouldRemove = true
                        } else if hasValidCGWindow {
                            shouldRemove = !shouldAcceptWindow(
                                axWindow: window.axElement,
                                windowID: window.id,
                                cgEntry: cgEntry,
                                app: window.app,
                                activeSpaceIDs: activeSpaceIDs,
                                scBacked: window.scWindow != nil,
                                backgroundNativeTabIDs: backgroundTabIDs
                            )
                        }
                    } else if !window.isMinimized, !window.isHidden {
                        shouldRemove = true
                    }
                }

                if shouldRemove {
                    purifiedSet.remove(window)
                    desktopSpaceWindowCacheManager.removeFromCache(pid: pid, windowId: window.id)
                }
            }

            let deduplicatedSet = deduplicatedByWindowID(purifiedSet)
            if deduplicatedSet.count != purifiedSet.count {
                desktopSpaceWindowCacheManager.writeCache(pid: pid, windowSet: deduplicatedSet)
            }
            return deduplicatedSet
        }
    }

    static func purgeAppCache(with pid: pid_t) {
        desktopSpaceWindowCacheManager.writeCache(pid: pid, windowSet: [])
    }

}

// MARK: - Private Helper Methods

extension WindowUtil {
    /// Makes a window key by posting a synthetic left-click (down then up) to the Window Server.
    /// Ported from https://github.com/Hammerspoon/hammerspoon/issues/370#issuecomment-545545468
    static func makeKeyWindow(_ psn: inout ProcessSerialNumber, windowID: CGWindowID) {
        var bytes = [UInt8](repeating: 0, count: 0x100)
        bytes[0x04] = 0xF8
        bytes[0x3A] = 0x10
        var wid = UInt32(windowID)
        memcpy(&bytes[0x3C], &wid, MemoryLayout<UInt32>.size)
        // Click just outside the frame: makes the window key without hit-testing content (top-left would close Chrome PWA shims).
        var point = CGPoint(x: -1, y: -1)
        memcpy(&bytes[0x20], &point, MemoryLayout<CGPoint>.size)
        bytes[0x08] = 0x01
        _ = SLPSPostEventRecordTo(&psn, &bytes)
        bytes[0x08] = 0x02
        _ = SLPSPostEventRecordTo(&psn, &bytes)
    }
}
