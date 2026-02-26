import AppKit
import Quartz

final actor CGWindowListService {
    static let shared = CGWindowListService()
    private let iconService = IconService.shared
    
    private var lastKnownZIndex: [CGWindowID: Int] = [:]

    private init() {}

    func getOnScreenWindows() async -> [WindowItem] {
        // 1. Fetch Window Info off the actor's thread to avoid blocking it
        async let allWindowsTask: [[String: Any]]? = Task.detached {
            CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        }.value
        
        async let currentWorkspaceTask: [[String: Any]]? = Task.detached {
            CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        }.value
        
        guard let allWindows = await allWindowsTask else {
            return []
        }

        let regularApps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }

        // 2. Use a Task Group to fetch icons and build items in parallel
        let results = await withTaskGroup(of: WindowItem?.self) { group in
            var seenPIDs = Set<pid_t>()
            var perAppZIndex: [pid_t: Int] = [:]

            // First Pass: Windows
            for entry in allWindows {
                guard let layer = entry[kCGWindowLayer as String] as? Int, layer == 0 else {
                    continue
                }
                
                guard let sharing = entry[kCGWindowSharingState as String] as? Int,
                      sharing != 0 else {
                    continue
                }

                guard let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                      let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                    bounds.width > 50, bounds.height > 50 else {
                    continue
                }

                guard !(bounds.width == bounds.height && bounds.height < 1000) else {
                    continue
                }

                guard let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                      let runningApp = regularApps.first(where: { $0.processIdentifier == pid }) else {
                    continue
                }

                guard let alpha = entry[kCGWindowAlpha as String] as? CGFloat, alpha > 0 else {
                    continue
                }

                guard let owner = entry[kCGWindowOwnerName as String] as? String,
                      owner != "Window Server" else {
                    continue
                }

                guard let windowTitle = entry[kCGWindowName as String] as? String,
                      !windowTitle.isEmpty else {
                    continue
                }

                guard let windowId = entry[kCGWindowNumber as String] as? CGWindowID else {
                    continue
                }

                let currentIndex = perAppZIndex[pid, default: 0]
                perAppZIndex[pid] = currentIndex + 1
                seenPIDs.insert(pid)

                group.addTask {
                    let icon = await self.iconService.icon(for: runningApp)
                    return WindowItem(
                        id: windowId,
                        pid: pid,
                        appName: owner,
                        title: windowTitle,
                        icon: icon,
                        isWindowless: false,
                        sameBoundsIndex: currentIndex
                    )
                }
            }

            // Second Pass: Windowless Apps
            for app in regularApps where !seenPIDs.contains(app.processIdentifier) {
                if app.bundleIdentifier == Bundle.main.bundleIdentifier || app.bundleIdentifier == "com.apple.finder" {
                    continue
                }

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

            // 3. Collect results
            var groupResults = [WindowItem]()
            for await item in group {
                if let item = item {
                    groupResults.append(item)
                }
            }

            return groupResults
        }

        guard let windowsCurrentWorkspace = await currentWorkspaceTask else {
            return results
        }

        let resultIds = Set(results.map { $0.id })

        // Pre-compute sort order
        var finalSortOrder = windowsCurrentWorkspace
            .filter { window in
                guard let windowId = window[kCGWindowNumber as String] as? CGWindowID else {
                    return false
                }
                return resultIds.contains(windowId)
            }
            .enumerated()
            .reduce(into: [CGWindowID: Int]()) { dict, pair in
                if let windowId = pair.element[kCGWindowNumber as String] as? CGWindowID {
                    dict[windowId] = pair.offset
                }
            }

        // Process missing windows sorted by their last known z-index to maintain deterministic order
        let missingWindows = results
            .filter { !$0.title.isEmpty && finalSortOrder[$0.id] == nil }
            .sorted { w1, w2 in
                let idx1 = lastKnownZIndex[w1.id] ?? Int.max
                let idx2 = lastKnownZIndex[w2.id] ?? Int.max
                return idx1 < idx2
            }

        var readjustedWindows = Set<CGWindowID>()

        for window in missingWindows {
            guard let previousIndex = lastKnownZIndex[window.id] else {
                // insert end sort order list
                let maxIndex = finalSortOrder.values.max() ?? 0
                finalSortOrder[window.id] = maxIndex + 1
                readjustedWindows.insert(window.id)
                continue
            }
            
            if previousIndex == 0 {
                // insert window in sortORder at position one (moving all to below it)
                for (id, index) in finalSortOrder {
                    if index >= 1 {
                        finalSortOrder[id] = index + 1
                    }
                }
                finalSortOrder[window.id] = 1
                readjustedWindows.insert(window.id)
                continue
            }

            // find all windows with index lower then the previous index
            let windowsOnTop = finalSortOrder
                .filter { $0.value < previousIndex }
                .map { $0.key }
            
            // get all previous windows on top
            let previousWindowOnTop = lastKnownZIndex
                .filter { $0.value < previousIndex }
                .map { $0.key }
            
            // compare the to lists and find the true net difference in windows on top
            let currentSet = Set(windowsOnTop)
            let previousSet = Set(previousWindowOnTop)
            
            // Windows placed on top that weren't there before (shifts us DOWN, so we add)
            let addedWindowsOnTop = currentSet.subtracting(previousSet).count
            
            // Windows that were on top but are no longer there (shifts us UP, so we subtract)
            let removedWindowsOnTop = previousSet.subtracting(currentSet).count
            
            // The net shift in position
            let differenceWindowsOnTop = addedWindowsOnTop - removedWindowsOnTop
            
            // add to sortOrder in the position previousIndex + diferenceWindowsOnTop (with safe guards for max array lenght)
            let newPosition = max(1, previousIndex + differenceWindowsOnTop)
            
            for (id, index) in finalSortOrder {
                if index >= newPosition {
                    finalSortOrder[id] = index + 1
                }
            }
            finalSortOrder[window.id] = newPosition
            readjustedWindows.insert(window.id)
        }

        lastKnownZIndex = finalSortOrder

        return results.sorted {
            let order1 = finalSortOrder[$0.id] ?? Int.max
            let order2 = finalSortOrder[$1.id] ?? Int.max
            return order1 < order2
        }
    }
    
    func updateSelectedCache(windowId: CGWindowID){
        guard let oldIdx = lastKnownZIndex[windowId] else {
            return;
        }

        for (id, index) in lastKnownZIndex {
            if index < oldIdx {
                lastKnownZIndex[id] = index + 1
            }
        }
        lastKnownZIndex[windowId] = 0
    }
}
