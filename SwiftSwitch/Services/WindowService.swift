import Foundation
import AppKit
import CoreGraphics

final class WindowService {
    static let shared = WindowService()

    private let cgWindowList = CGWindowListService.shared
    private let titleService = WindowTitleService.shared
    private let runningApps = RunningApplicationService.shared
    private let appActivation = AppActivationService.shared
    private let axWindow = AXWindowService.shared

    /// Queue used to run window enumeration and icon loading in parallel.
    private let workQueue = DispatchQueue(label: "WindowService.work", attributes: .concurrent)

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

        let apps = self.runningApps.windowlessApps(excludingPIDsWithWindows: pidsWithWindows)
        let windowlessItemsResult = self.buildWindowlessItems(apps: apps)
        return rawEntries + windowlessItemsResult
    }

    private func buildWindowlessItems(apps: [WindowlessAppInfo]) -> [WindowItem] {
        guard !apps.isEmpty else { return [] }
        let count = apps.count
        var buffer = [WindowItem?](repeating: nil, count: count)
        let iconService = IconService.shared
        DispatchQueue.concurrentPerform(iterations: count) { i in
            let app = apps[i]
            let icon = iconService.icon(for: app.pid)
            buffer[i] = WindowItem(
                id: 0,
                pid: app.pid,
                appName: app.name,
                title: "",
                icon: icon,
                isWindowless: true,
                sameBoundsIndex: 0
            )
        }
        return buffer.compactMap { $0 }
    }

    func activateWindow(_ item: WindowItem) {
        if item.isWindowless || item.id == 0 {
            appActivation.activate(pid: item.pid)
            return
        }

        axWindow.bringWindowToFront(windowID: item.id, processID: item.pid)
        
        /*axWindow.bringWindowToFront(
            windowID: item.id,
            windowTitle: item.title, 
            ownerPID: item.pid, 
            sameBoundsIndex: item.sameBoundsIndex)*/
    }
}
