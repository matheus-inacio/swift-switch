import Foundation
import AppKit
import CoreGraphics

/// Raw window info from the CGWindow API (no AX, no icons).
struct CGWindowEntry {
    let pid: pid_t
    let windowID: CGWindowID
    let appName: String
    let bounds: CGRect
    /// Title when provided by CG; often empty for some apps.
    let titleFromCG: String
}

final class CGWindowListService {
    static let shared = CGWindowListService()

    private init() {}

    /// Returns on-screen, user-relevant windows (layer 0, min size 50×50).
    /// Titles may be empty; caller can use AX to fill them.
    func getOnScreenWindows() -> [CGWindowEntry] {
        let listOptions: CGWindowListOption = [.excludeDesktopElements, .optionAll]
        guard let list = CGWindowListCopyWindowInfo(listOptions, kCGNullWindowID) as? [[String: Any]] else { return [] }

        // Build a set of PIDs for "regular" apps (appearence in Dock/Cmd+Tab) to filter out daemons/agents.
        let regularPIDs = Set(  
            NSWorkspace.shared.runningApplications
                .filter { $0.activationPolicy == .regular }
                .map { $0.processIdentifier }
        )

        return list.compactMap { entry -> CGWindowEntry? in
            guard let layer = entry[kCGWindowLayer as String] as? Int, layer == 0,
                  let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width > 50, bounds.height > 50 else { return nil }

            let pid = entry[kCGWindowOwnerPID as String] as? pid_t ?? 0
            
            // 1. Filter by activation policy (must be a regular app)
            guard regularPIDs.contains(pid) else { return nil }

            // 2. Filter by alpha (must be visible). 
            // Some apps keep hidden windows with alpha=0 around.
            let alpha = entry[kCGWindowAlpha as String] as? CGFloat ?? 0
            guard alpha > 0 else { return nil }

            let windowID = entry[kCGWindowNumber as String] as? CGWindowID ?? 0
            let appName = entry[kCGWindowOwnerName as String] as? String ?? ""
            let titleFromCG = entry[kCGWindowName as String] as? String ?? ""

            return CGWindowEntry(pid: pid, windowID: windowID, appName: appName, bounds: bounds, titleFromCG: titleFromCG)
        }
    }

    /// Bounds for a specific window (e.g. for AX matching). Returns nil if window not found.
    /// We must find the entry whose kCGWindowNumber matches; the list from optionIncludingWindow can include multiple windows.
    func bounds(forWindowID windowID: CGWindowID) -> CGRect? {
        guard let windowList = CGWindowListCopyWindowInfo(.optionIncludingWindow, windowID) as? [[String: Any]] else { return nil }
        guard let windowDict = windowList.first(where: { ($0[kCGWindowNumber as String] as? CGWindowID) == windowID }),
              let boundsDict = windowDict[kCGWindowBounds as String] as? [String: Any],
              let x = boundsDict["X"] as? CGFloat,
              let y = boundsDict["Y"] as? CGFloat,
              let width = boundsDict["Width"] as? CGFloat,
              let height = boundsDict["Height"] as? CGFloat else { return nil }
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
