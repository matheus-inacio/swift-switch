import Foundation
import Cocoa
import ApplicationServices

final actor CGWindowListService {
    static let shared = CGWindowListService()
    private let iconService = IconService.shared
    private let axWindowService = AXWindowService.shared
    private let windowCache = WindowCache.shared

    private init() {}

    func getOnScreenWindows() async -> [WindowItem] {
        // 1. Fetch and parse Window Info fully off the actor's executor
        async let allWindowsTask: [RawWindow] = Task.detached {
            guard let windows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
                return []
            }
            
            var validWindows = [RawWindow]()
            validWindows.reserveCapacity(windows.count)
            
            for entry in windows {
                // Level 0 = normal application windows. Menu bar, dock, tooltips, etc. sit at other levels.
                // This is alt-tab-macos's first-pass cheap gate (WsWindowState.isApplicationWindowLevel).
                guard let layer = entry[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
                
                guard let pid = entry[kCGWindowOwnerPID as String] as? pid_t else { continue }
                
                guard let windowId = entry[kCGWindowNumber as String] as? CGWindowID else { continue }
                
                guard let alpha = entry[kCGWindowAlpha as String] as? CGFloat, alpha > 0 else { continue }
                
                guard let owner = entry[kCGWindowOwnerName as String] as? String, owner != "Window Server" else { continue }
                
                guard let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                      let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { continue }
                
                // Off-screen windows (parked at extreme negative coords)
                if bounds.minX <= -10000 || bounds.minY <= -10000 {
                    continue
                }
                
                // CG title — used as fallback only; AX title is preferred (populated below)
                let cgTitle = entry[kCGWindowName as String] as? String ?? ""
                
                validWindows.append(RawWindow(id: windowId, pid: pid, owner: owner, cgTitle: cgTitle, layer: layer, bounds: bounds))
            }
            return validWindows
        }.value
        
        // Return an array to maintain physical OS z-index order
        async let onScreenIDsTask: [CGWindowID] = Task.detached {
            guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
                return []
            }
            return windows.compactMap { $0[kCGWindowNumber as String] as? CGWindowID }
        }.value
        
        let (parsedWindows, onScreenIDsArray) = await (allWindowsTask, onScreenIDsTask)
        
        guard !parsedWindows.isEmpty else { return [] }
        
        // Load cached data for title fallback and MRU ordering across Space switches
        let cachedTitles = await windowCache.getMRUOrder().isEmpty
            ? [CGWindowID: String]()
            : await { () async -> [CGWindowID: String] in
                var dict = [CGWindowID: String]()
                for w in parsedWindows {
                    if let t = await windowCache.cachedTitle(for: w.id) {
                        dict[w.id] = t
                    }
                }
                return dict
            }()
        let cachedMRU = Set(await windowCache.getMRUOrder())

        let onScreenWindowIDs = Set(onScreenIDsArray)
        
        let regularApps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }

        let appsByPID = Dictionary(
            regularApps.map { ($0.processIdentifier, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        
        // 2. Query AX attributes (subrole, role, title) for all candidate windows.
        // This is the KEY improvement from alt-tab-macos: using AX subrole as the primary
        // discriminator instead of fragile CG-level heuristics.
        let windowsForAXQuery = parsedWindows
            .filter { appsByPID[$0.pid] != nil }
            .map { (id: $0.id, pid: $0.pid) }
        
        let axAttributes = axWindowService.queryWindowAttributes(for: windowsForAXQuery)

        // 3. Filter and build WindowItems using AX-based discrimination
        let windowsToReturn = await withTaskGroup(of: WindowItem?.self) { group in
            var seenPIDs = Set<pid_t>()
            var perAppZIndex: [pid_t: Int] = [:]

            for window in parsedWindows {
                guard let runningApp = appsByPID[window.pid] else { continue }
                
                let bundleId = runningApp.bundleIdentifier
                
                // Try to get AX attributes for this window
                let ax = axAttributes[window.id]
                
                // --- Window Discrimination (inspired by alt-tab-macos WindowDiscriminator) ---
                
                // Determine the title: AX title → CG title → cached title (survives Space switches)
                // This cascade mirrors alt-tab-macos's `bestEffortTitle` — when a window moves
                // off-Space, AX and CG both return empty, but the cache preserves the last known title.
                let title: String
                if let axTitle = ax?.title, !axTitle.isEmpty {
                    title = axTitle
                } else if !window.cgTitle.isEmpty {
                    title = window.cgTitle
                } else if let cached = cachedTitles[window.id] {
                    title = cached
                } else {
                    title = ""
                }
                
                // Size gate — alt-tab-macos uses width > 100 && height > 50
                if window.bounds.width <= 100 || window.bounds.height <= 50 {
                    continue
                }
                
                // If we have AX attributes, use subrole as the primary discriminator
                // (this is alt-tab-macos's core insight)
                if let ax = ax {
                    let subrole = ax.subrole
                    let role = ax.role
                    
                    let isStandardSubrole = (subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole)
                    
                    if !isStandardSubrole {
                        // Check per-app exceptions (matching alt-tab-macos WindowDiscriminator)
                        let isException = WindowDiscriminator.isAppSpecificException(
                            bundleId: bundleId,
                            appName: window.owner,
                            title: title,
                            subrole: subrole,
                            role: role,
                            size: window.bounds.size
                        )
                        
                        if !isException {
                            continue
                        }
                    }
                    
                    // Per-app rejection rules for standard-subrole windows
                    if !WindowDiscriminator.passesAppSpecificChecks(
                        bundleId: bundleId,
                        title: title,
                        subrole: subrole,
                        role: role,
                        size: window.bounds.size
                    ) {
                        continue
                    }
                } else {
                    // No AX attributes available — the window is on another Space (most common
                    // after a Space switch), or the app is unresponsive.
                    //
                    // Previously this gate rejected all titleless windows, which killed off-Space
                    // windows whose titles couldn't be read. Now we also accept windows that are
                    // known to the MRU cache (i.e., we've seen them before with valid titles).
                    let isKnownWindow = cachedMRU.contains(window.id)
                    guard !title.isEmpty || isKnownWindow else {
                        continue
                    }
                }

                let currentIndex = perAppZIndex[window.pid, default: 0]
                perAppZIndex[window.pid] = currentIndex + 1
                seenPIDs.insert(window.pid)

                let finalTitle = title
                group.addTask {
                    let icon = await self.iconService.icon(for: runningApp)
                    return WindowItem(
                        id: window.id,
                        pid: window.pid,
                        appName: window.owner,
                        title: finalTitle,
                        icon: icon,
                        isWindowless: false,
                        sameBoundsIndex: currentIndex
                    )
                }
            }

            // Second Pass: Windowless Apps
            let mainBundleID = Bundle.main.bundleIdentifier
            for app in regularApps {
                guard !seenPIDs.contains(app.processIdentifier) else { continue }
                
                let bundleID = app.bundleIdentifier
                guard bundleID != mainBundleID, bundleID != "com.apple.finder" else { continue }

                group.addTask {
                    let icon = await self.iconService.icon(for: app)
                    return WindowItem(
                        id: 0,
                        pid: app.processIdentifier,
                        appName: app.localizedName ?? "Unknown",
                        title: "",
                        icon: icon,
                        isWindowless: true,
                        sameBoundsIndex: 0
                    )
                }
            }

            // 4. Collect results
            var groupResults = [WindowItem]()
            for await item in group {
                if let item {
                    groupResults.append(item)
                }
            }
            return groupResults
        }

        // --- MRU-Based Sorting ---
        // Replace the fragile z-index approach with MRU ordering that survives Space switches.
        // On-screen z-order seeds new windows; the MRU cache provides stable ordering for
        // off-screen windows. This mirrors alt-tab-macos's `lastFocusOrder` approach.
        
        let windowIds = Set(windowsToReturn.map(\.id))
        let previousMRU = await windowCache.getMRUOrder()
        
        // Build a position map from the previous MRU order
        var mruPosition = [CGWindowID: Int]()
        for (index, id) in previousMRU.enumerated() {
            mruPosition[id] = index
        }
        
        // On-screen windows get their OS z-order; off-screen windows get their MRU position.
        // New windows (not in MRU) go to the front (position -1).
        let onScreenSet = Set(onScreenIDsArray)
        
        // Start with on-screen windows in their OS z-order
        var sortedWindowIds: [CGWindowID] = onScreenIDsArray.filter { windowIds.contains($0) }
        let visibleIds = Set(sortedWindowIds)
        
        // Append off-screen windows sorted by their MRU position (most recent first)
        let offScreenWindows = windowsToReturn
            .filter { $0.id != 0 && !visibleIds.contains($0.id) }
            .sorted { (mruPosition[$0.id] ?? -1) < (mruPosition[$1.id] ?? -1) }
        
        for window in offScreenWindows {
            sortedWindowIds.append(window.id)
        }
        
        // Windowless apps go to the end
        let windowlessIds = windowsToReturn.filter { $0.id == 0 }.map { $0.id }
        sortedWindowIds.append(contentsOf: windowlessIds)
        
        // Build final position map for sorting
        var finalPosition = [CGWindowID: Int]()
        for (index, id) in sortedWindowIds.enumerated() {
            finalPosition[id] = index
        }
        
        let sorted = windowsToReturn.sorted {
            (finalPosition[$0.id] ?? .max) < (finalPosition[$1.id] ?? .max)
        }
        
        // 5. Update the persistent caches for next invocation
        let realWindowIds = sorted.filter { $0.id != 0 }.map { $0.id }
        await windowCache.recordMRU(order: realWindowIds)
        
        // Cache all resolved titles
        let titleEntries = sorted.compactMap { item -> (id: CGWindowID, title: String)? in
            guard item.id != 0, !item.title.isEmpty else { return nil }
            return (id: item.id, title: item.title)
        }
        await windowCache.updateTitles(from: titleEntries)
        
        // Prune stale cache entries for windows that no longer exist
        let allValidIds = Set(parsedWindows.map { $0.id })
        await windowCache.cleanup(validIds: allValidIds)
        
        return sorted
    }
    
    func updateSelectedCache(windowId: CGWindowID) async {
        await windowCache.bumpToFront(windowId: windowId)
    }
}

private struct RawWindow: Sendable {
    let id: CGWindowID
    let pid: pid_t
    let owner: String
    let cgTitle: String  // CG-level title (fallback only; AX title is preferred)
    let layer: Int
    let bounds: CGRect
}

// MARK: - Window Discriminator

/// Port of alt-tab-macos's WindowDiscriminator — uses AX subrole/role as the primary
/// signal to distinguish real application windows from phantoms, tooltips, overlays, etc.
/// Per-app exception handling covers the known edge cases that don't use standard subroles.
enum WindowDiscriminator {
    
    /// Check if a non-standard-subrole window should be accepted based on app-specific rules.
    /// These are apps that use AXUnknown, AXFloatingWindow, or other non-standard subroles
    /// for their main windows.
    nonisolated static func isAppSpecificException(
        bundleId: String?,
        appName: String,
        title: String,
        subrole: String?,
        role: String?,
        size: CGSize
    ) -> Bool {
        // Steam: all windows have subrole AXUnknown, accept if has title and role
        if bundleId == "com.valvesoftware.steam" {
            return !title.isEmpty && role != nil
        }
        
        // Firefox fullscreen video: subrole AXUnknown, accept if role is AXWindow and tall enough
        if bundleId?.hasPrefix("org.mozilla.firefox") == true {
            return role == kAXWindowRole && size.height > 400
        }
        
        // VLC fullscreen: subrole AXUnknown
        if bundleId?.hasPrefix("org.videolan.vlc") == true {
            return role == kAXWindowRole
        }
        
        // Battle.net bootstrapper: subrole AXUnknown
        if bundleId == "net.battle.bootstrapper" {
            return role == kAXWindowRole
        }
        
        // World of Warcraft: subrole AXUnknown
        if bundleId == "com.blizzard.worldofwarcraft" {
            return role == kAXWindowRole
        }
        
        // Adobe apps: AXFloatingWindow subrole
        if bundleId?.hasPrefix("com.adobe.Audition") == true ||
           bundleId?.hasPrefix("com.adobe.AfterEffects") == true ||
           bundleId?.hasPrefix("com.adobe.PremierePro") == true {
            return subrole == kAXFloatingWindowSubrole
        }
        
        // OpenBoard: ported app, non-standard windows
        if bundleId == "org.oe-f.OpenBoard" { return true }
        
        // Books.app: animations create AXUnknown during window creation
        if bundleId == "com.apple.iBooksX" { return true }
        
        // Keynote: fake fullscreen with AXUnknown
        if bundleId == "com.apple.iWork.Keynote" { return true }
        
        // IINA: floating video windows
        if bundleId == "com.colliderli.iina" { return true }
        
        // Preview: one window may have non-standard level
        if bundleId == "com.apple.Preview" {
            return subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole
        }
        
        // FL Studio: ported app
        if bundleId == "com.image-line.flstudio" {
            return !title.isEmpty
        }
        
        // AutoCAD: undocumented AXDocumentWindow subrole
        if bundleId?.hasPrefix("com.autodesk.AutoCAD") == true {
            return subrole == "AXDocumentWindow"
        }
        
        // DVDFab, DrBetotte, SanGuoShaAirWD: known non-standard apps
        if bundleId == "com.goland.dvdfab.macos" || bundleId == "com.ssworks.drbetotte" || bundleId == "SanGuoShaAirWD" {
            return true
        }
        
        // CrossOver Wine: no bundleId, role is AXWindow, subrole AXUnknown
        if bundleId == nil && role == kAXWindowRole && subrole == kAXUnknownSubrole {
            if appName == "wine64-preloader" { return true }
        }
        
        return false
    }
    
    /// Additional checks for windows that passed the subrole gate.
    /// These are "must have" conditions for specific apps — even with a standard subrole,
    /// some apps generate non-window UI that slips through.
    nonisolated static func passesAppSpecificChecks(
        bundleId: String?,
        title: String,
        subrole: String?,
        role: String?,
        size: CGSize
    ) -> Bool {
        // JetBrains IDEs: sometimes generate non-windows with standard subrole but no title
        if let bid = bundleId,
           bid.range(of: #"^com\.(jetbrains\.|google\.android\.studio).*?$"#, options: .regularExpression) != nil {
            return (subrole == kAXStandardWindowSubrole || !title.isEmpty) && size.width > 100 && size.height > 100
        }
        
        // Steam: even with standard subrole, dropdown menus slip through with empty title
        if bundleId == "com.valvesoftware.steam" {
            return !title.isEmpty && role != nil
        }
        
        // Autodesk Fusion 360: side panels "Browser" and "Comments" have subrole AXDialog but no title
        if bundleId == "com.autodesk.fusion360" {
            return !title.isEmpty
        }
        
        // ColorSlurp: only accept AXStandardWindow
        if bundleId == "com.IdeaPunch.ColorSlurp" {
            return subrole == kAXStandardWindowSubrole
        }
        
        return true
    }
}
