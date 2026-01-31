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

        var windowItemsResult: [WindowItem] = []
        var windowlessItemsResult: [WindowItem] = []
        let resultLock = NSLock()
        let group = DispatchGroup()

        // Branch 1: resolve titles, deduplicate, build window items (icons in parallel)
        group.enter()
        workQueue.async { [weak self] in
            guard let self else { group.leave(); return }
            let withTitles = self.titleService.resolveTitles(for: rawEntries)
            let deduped = self.deduplicateByTitleAndOverlap(withTitles)
            let items = self.buildWindowItemsParallel(deduped: deduped)
            resultLock.lock()
            windowItemsResult = items
            resultLock.unlock()
            group.leave()
        }

        // Branch 2: windowless apps and their icons (in parallel with branch 1)
        group.enter()
        workQueue.async { [weak self] in
            guard let self else { group.leave(); return }
            let apps = self.runningApps.windowlessApps(excludingPIDsWithWindows: pidsWithWindows)
            let items = self.buildWindowlessItemsParallel(apps: apps)
            resultLock.lock()
            windowlessItemsResult = items
            resultLock.unlock()
            group.leave()
        }

        group.wait()

        return windowItemsResult + windowlessItemsResult
    }

    /// Builds window items with icons loaded in parallel (one item per iteration).
    private func buildWindowItemsParallel(deduped: [(entry: CGWindowEntry, title: String)]) -> [WindowItem] {
        guard !deduped.isEmpty else { return [] }
        let count = deduped.count
        var buffer = [WindowItem?](repeating: nil, count: count)
        let iconService = IconService.shared
        DispatchQueue.concurrentPerform(iterations: count) { i in
            let item = deduped[i]
            let icon = iconService.icon(for: item.entry.pid)
            buffer[i] = WindowItem(
                id: item.entry.windowID,
                pid: item.entry.pid,
                appName: item.entry.appName,
                title: item.title,
                icon: icon,
                isWindowless: false
            )
        }
        return buffer.compactMap { $0 }
    }

    /// Builds windowless app items with icons loaded in parallel.
    private func buildWindowlessItemsParallel(apps: [WindowlessAppInfo]) -> [WindowItem] {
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
                isWindowless: true
            )
        }
        return buffer.compactMap { $0 }
    }

    /// After titles are resolved: same (pid, title) + overlapping bounds = one logical window (e.g. fullscreen strip+content).
    /// Distinct windows with the same title (e.g. two "New Tab") stay separate because their bounds don't overlap.
    private func deduplicateByTitleAndOverlap(_ items: [(entry: CGWindowEntry, title: String)]) -> [(entry: CGWindowEntry, title: String)] {
        let key: (CGWindowEntry, String) -> String = { "\($0.pid)-\($1)" }
        let grouped = Dictionary(grouping: items, by: { key($0.entry, $0.title) })
        return grouped.values.flatMap { group -> [(entry: CGWindowEntry, title: String)] in
            if group.count == 1 { return group }
            // Within same (pid, title), keep one entry per "cluster" of overlapping bounds
            let sorted = group.sorted(by: { ($0.entry.bounds.width * $0.entry.bounds.height) > ($1.entry.bounds.width * $1.entry.bounds.height) })
            var kept: [(entry: CGWindowEntry, title: String)] = []
            for item in sorted {
                let overlapsKept = kept.contains { keptItem in
                    let a = keptItem.entry.bounds
                    let b = item.entry.bounds
                    guard a.intersects(b) else { return false }
                    let areaA = a.width * a.height
                    let areaB = b.width * b.height
                    return a.contains(b) && areaB <= areaA / 4 || b.contains(a) && areaA <= areaB / 4
                }
                if !overlapsKept { kept.append(item) }
            }
            return kept
        }
    }

    func activateWindow(_ item: WindowItem) {
        if item.isWindowless || item.id == 0 {
            appActivation.activate(pid: item.pid)
            return
        }
        // Use window ID + bounds so we focus the exact window (e.g. correct Chrome window when multiple have same title)
        axWindow.bringWindowToFront(windowID: item.id, windowTitle: item.title, ownerPID: item.pid)
    }
}
