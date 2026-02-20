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
        
        var perAppZIndex: [pid_t: Int] = [:]

        return windows.compactMap { entry -> WindowItem? in
            guard let layer = entry[kCGWindowLayer as String] as? Int, layer == 0 else {
                return nil
            }
            
            guard let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width > 50, bounds.height > 50 else {
                return nil
            }
            
            guard !(bounds.width == bounds.height && bounds.height < 1000) else {
                return nil
            }
            
            guard let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                  let runningApp = regularApps.first(where: { $0.processIdentifier == pid }) else {
                return nil
            }
            
            guard let alpha = entry[kCGWindowAlpha as String] as? CGFloat,
                  alpha > 0 else {
                return nil
            }
            
            guard let owner = entry[kCGWindowOwnerName as String] as? String,
                  owner != "Window Server" else {
                return nil
            }
            
            guard let windowTitle = entry[kCGWindowName as String] as? String,
                  !windowTitle.isEmpty else {
                return nil
            }
            
            guard let windowId = entry[kCGWindowNumber as String] as? CGWindowID else {
                return nil
            }

            let currentIndex = perAppZIndex[pid, default: 0]
            perAppZIndex[pid] = currentIndex + 1

            return WindowItem(
                id: windowId,
                pid: pid,
                appName: owner,
                title: windowTitle,
                icon: iconShared.icon(for: runningApp),
                isWindowless: false,
                sameBoundsIndex: currentIndex
            )
        }.sorted { windowA, windowB in
            let rankA = sortOrder[windowA.id] ?? Int.max
            let rankB = sortOrder[windowB.id] ?? Int.max
            return rankA < rankB
        }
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
