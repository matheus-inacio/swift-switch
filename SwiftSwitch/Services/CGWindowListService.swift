import AppKit
import Quartz

final actor CGWindowListService {
    static let shared = CGWindowListService()
    private let iconService = IconService.shared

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

        // Pre-compute sort order
        let sortOrder = windowsCurrentWorkspace.enumerated().reduce(into: [CGWindowID: Int]()) { dict, pair in
            if let windowId = pair.element[kCGWindowNumber as String] as? CGWindowID {
                dict[windowId] = pair.offset
            }
        }

        return results.sorted {
            let order1 = sortOrder[$0.id] ?? Int.max
            let order2 = sortOrder[$1.id] ?? Int.max
            return order1 < order2
        }
    }
}

struct CGWindowEntry {
    let windowItem: WindowItem
    let bounds: CGRect
}
