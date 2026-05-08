import Foundation
import Cocoa

final actor CGWindowListService {
    static let shared = CGWindowListService()
    private let iconService = IconService.shared
    
    private var lastKnownZIndex: [CGWindowID: Int] = [:]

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
                guard let layer = entry[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
                
                guard let sharing = entry[kCGWindowSharingState as String] as? Int, sharing != 0 else { continue }
                
                guard let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary else { continue }
                
                guard let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { continue }
                
                // Filter out phantom windows spawned by Electron/Chromium-based apps (e.g., Microsoft Teams).
                // These frameworks often lazily initialize hidden or pre-warmed background windows 
                // at exactly origin (0,0) with an 800x600 size before properly mapping or sizing them.
                if bounds.minX == 0 && bounds.minY == 0 && bounds.width == 800 && bounds.height == 600 {
                    continue
                }
                
                if bounds.minX <= -10000 || bounds.minY <= -10000 {
                    continue
                }
                
                guard bounds.width > 50, bounds.height > 50 else { continue }
                
                guard !(bounds.width == bounds.height && bounds.height < 1000) else { continue }
                
                guard let pid = entry[kCGWindowOwnerPID as String] as? pid_t else { continue }
                
                guard let alpha = entry[kCGWindowAlpha as String] as? CGFloat, alpha > 0 else { continue }
                
                guard let owner = entry[kCGWindowOwnerName as String] as? String, owner != "Window Server" else { continue }
                
                guard let windowId = entry[kCGWindowNumber as String] as? CGWindowID else { continue }
                
                let windowTitle = entry[kCGWindowName as String] as? String ?? ""

                if windowTitle == "Window" {
                    continue
                }

                validWindows.append(RawWindow(id: windowId, pid: pid, owner: owner, title: windowTitle, layer: layer, bounds: bounds))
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
        
        guard !parsedWindows.isEmpty, !onScreenIDsArray.isEmpty else { return [] }

        let onScreenWindowIDs = Set(onScreenIDsArray)
        
        let regularApps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }

        let appsByPID = Dictionary(
            regularApps.map { ($0.processIdentifier, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        // Use a Task Group to fetch icons and build items in parallel
        let windowsToReturn = await withTaskGroup(of: WindowItem?.self) { group in
            var seenPIDs = Set<pid_t>()
            var perAppZIndex: [pid_t: Int] = [:]

            // First Pass: Windows
            for window in parsedWindows {
                guard let runningApp = appsByPID[window.pid] else { continue }
                
                guard !window.title.isEmpty ||
                window.owner == "Gemini" || 
                (
                    runningApp.bundleIdentifier == "com.apple.systempreferences" &&
                    onScreenWindowIDs.contains(window.id)
                ) else {
                    continue
                }

                let currentIndex = perAppZIndex[window.pid, default: 0]
                perAppZIndex[window.pid] = currentIndex + 1
                seenPIDs.insert(window.pid)

                group.addTask {
                    let icon = await self.iconService.icon(for: runningApp)
                    return WindowItem(
                        id: window.id,
                        pid: window.pid,
                        appName: window.owner,
                        title: window.title,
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

            // 3. Collect results cleanly
            var groupResults = [WindowItem]()
            for await item in group {
                if let item {
                    groupResults.append(item)
                }
            }
            return groupResults
        }

        // --- Z-Index & Sorting Logic ---
        let windowIds = Set(windowsToReturn.map(\.id))

        // Maintain the OS provided order for the visible windows
        var sortedWindowIds: [CGWindowID] = onScreenIDsArray.filter { windowIds.contains($0) }
        let visibleIds = Set(sortedWindowIds)

        // Resolve unsorted windows natively without rebuilding closures
        let unsortedWindows = windowsToReturn
            .filter { !$0.title.isEmpty && !visibleIds.contains($0.id) }
            .sorted { (lastKnownZIndex[$0.id] ?? .max) < (lastKnownZIndex[$1.id] ?? .max) }

        for window in unsortedWindows {
            if let previousIndex = lastKnownZIndex[window.id] {
                var targetIndex = min(previousIndex, sortedWindowIds.count)
                if targetIndex == 0 && !sortedWindowIds.isEmpty {
                    targetIndex = 1
                }
                sortedWindowIds.insert(window.id, at: targetIndex)
            } else {
                sortedWindowIds.append(window.id)
            }
        }

        lastKnownZIndex.removeAll(keepingCapacity: true)
        for (index, id) in sortedWindowIds.enumerated() {
            lastKnownZIndex[id] = index
        }

        return windowsToReturn.sorted {
            (lastKnownZIndex[$0.id] ?? .max) < (lastKnownZIndex[$1.id] ?? .max)
        }
    }
    
    func updateSelectedCache(windowId: CGWindowID) {
        guard let oldIdx = lastKnownZIndex[windowId] else { return }

        for (id, index) in lastKnownZIndex where index < oldIdx {
            lastKnownZIndex[id] = index + 1
        }
        
        lastKnownZIndex[windowId] = 0
    }
}

private struct RawWindow: Sendable {
    let id: CGWindowID
    let pid: pid_t
    let owner: String
    let title: String
    let layer: Int
    let bounds: CGRect
}
