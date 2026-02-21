import Foundation
import AppKit
import CoreGraphics

struct CGWindowEntry {
    let windowItem: WindowItem
    let bounds: CGRect
}

final class CGWindowListService {
    static let shared = CGWindowListService()

    private let iconShared = IconService.shared

    private init() {}

    func getOnScreenWindows() -> [WindowItem] {
        guard let windows = CGWindowListCopyWindowInfo(
            [.optionAll, .excludeDesktopElements],
            kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        guard let sortedWindows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        let sortOrder = sortedWindows.enumerated().reduce(into: [CGWindowID: Int]()) { dict, pair in
            if let windowId = pair.element[kCGWindowNumber as String] as? CGWindowID {
                dict[windowId] = pair.offset
            }
        }

        let regularApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular
        }

        // Single result array — pre-allocated to the upper bound (raw CG list covers all windows + windowless apps).
        var result = [WindowItem]()
        result.reserveCapacity(windows.count)

        var seenPIDs = Set<pid_t>()
        var perAppZIndex: [pid_t: Int] = [:]

        for entry in windows {
            guard let layer = entry[kCGWindowLayer as String] as? Int, layer == 0 else {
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

            result.append(WindowItem(
                id: windowId,
                pid: pid,
                appName: owner,
                title: windowTitle,
                icon: iconShared.icon(for: runningApp),
                isWindowless: false,
                sameBoundsIndex: currentIndex
            ))
        }

        result.sort { sortOrder[$0.id] ?? Int.max < sortOrder[$1.id] ?? Int.max }

        for app in regularApps {
            guard !seenPIDs.contains(app.processIdentifier),
                  app.bundleIdentifier != Bundle.main.bundleIdentifier,
                  app.bundleIdentifier != "com.apple.finder" else {
                continue
            }

            result.append(WindowItem(
                id: 0,
                pid: app.processIdentifier,
                appName: app.localizedName ?? "Unknown",
                title: "",
                icon: iconShared.icon(for: app),
                isWindowless: true,
                sameBoundsIndex: 0
            ))
        }

        return result
    }

    func bounds(forWindowID windowID: CGWindowID) -> CGRect? {
        guard let windowList = CGWindowListCopyWindowInfo(.optionIncludingWindow, windowID) as? [[String: Any]] else {
            return nil
        }

        guard let windowDict = windowList.first(where: { ($0[kCGWindowNumber as String] as? CGWindowID) == windowID }),
              let boundsDict = windowDict[kCGWindowBounds as String] as? [String: Any],
              let x = boundsDict["X"] as? CGFloat,
              let y = boundsDict["Y"] as? CGFloat,
              let width = boundsDict["Width"] as? CGFloat,
              let height = boundsDict["Height"] as? CGFloat else {
            return nil
        }

        return CGRect(x: x, y: y, width: width, height: height)
    }
}
