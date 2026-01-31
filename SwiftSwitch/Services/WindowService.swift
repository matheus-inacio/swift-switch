import Foundation
import AppKit
import CoreGraphics

final class WindowService {
    static let shared = WindowService()

    private let cgWindowList = CGWindowListService.shared
    private let axWindow = AXWindowService.shared
    private let runningApps = RunningApplicationService.shared
    private let appActivation = AppActivationService.shared

    private init() {}

    func enumerateWindowsAndApps() -> [WindowItem] {
        let rawEntries = cgWindowList.getOnScreenWindows()

        if rawEntries.isEmpty {
            #if DEBUG
            print("⚠️ getOnScreenWindows returned empty - possible permission issue")
            #endif
            return []
        }

        let pidsWithWindows = Set(rawEntries.map { $0.pid })
        let pidsNeedingTitles = Set(rawEntries.filter { $0.titleFromCG.isEmpty }.map { $0.pid })
        let axCache = axWindow.fetchSnapshots(for: pidsNeedingTitles)

        let windowItems: [WindowItem] = rawEntries.map { entry in
            var title = entry.titleFromCG
            if title.isEmpty, let snapshots = axCache[entry.pid] {
                if let match = snapshots.first(where: {
                    $0.frame.intersects(entry.bounds) && abs($0.frame.width - entry.bounds.width) < 20
                }) {
                    title = match.title
                }
            }
            if title.isEmpty { title = entry.appName }

            return WindowItem(
                id: entry.windowID,
                pid: entry.pid,
                appName: entry.appName,
                title: title,
                icon: IconService.shared.icon(for: entry.pid),
                isWindowless: false
            )
        }

        let windowlessItems: [WindowItem] = runningApps.windowlessApps(excludingPIDsWithWindows: pidsWithWindows)
            .map { app in
                WindowItem(
                    id: 0,
                    pid: app.pid,
                    appName: app.name,
                    title: "",
                    icon: IconService.shared.icon(for: app.pid),
                    isWindowless: true
                )
            }

        return windowItems + windowlessItems
    }

    func activateWindow(_ item: WindowItem) {
        appActivation.activate(pid: item.pid)
        axWindow.focusWindow(item)
    }
}
