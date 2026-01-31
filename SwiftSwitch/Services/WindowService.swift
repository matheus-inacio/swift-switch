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

        // Branch 1: resolve titles, deduplicate, assign same-bounds indices, build window items (icons in parallel)
        group.enter()
        workQueue.async { [weak self] in
            guard let self else { group.leave(); return }
            let withTitles = self.titleService.resolveTitles(for: rawEntries)
            let deduped = self.deduplicateByTitleAndOverlap(withTitles)
            let withIndices = self.assignSameBoundsIndices(deduped)
            let items = self.buildWindowItemsParallel(deduped: withIndices)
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

        // Windows are already in front-to-back order (CG list + order-preserving dedup).
        // Sort windowless apps so frontmost appears first.
        let sortedWindowless = sortWindowlessByFrontmost(windowlessItemsResult)
        return windowItemsResult + sortedWindowless
    }

    /// Puts the frontmost app (if in list) first, then the rest in stable order.
    private func sortWindowlessByFrontmost(_ items: [WindowItem]) -> [WindowItem] {
        guard items.count > 1 else { return items }
        let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let frontmostPID else { return items }
        return items.sorted { a, b in
            let aFirst = a.pid == frontmostPID && b.pid != frontmostPID
            let bFirst = b.pid == frontmostPID && a.pid != frontmostPID
            if aFirst { return true }
            if bFirst { return false }
            return false // preserve original order otherwise
        }
    }

    /// Assigns sameBoundsIndex to each item: index among (pid, title, bounds) in deduped order (CG z-order).
    private func assignSameBoundsIndices(_ deduped: [(entry: CGWindowEntry, title: String)]) -> [(entry: CGWindowEntry, title: String, sameBoundsIndex: Int)] {
        var keyCount: [String: Int] = [:]
        return deduped.map { item in
            let key = "\(item.entry.pid)-\(item.title)-\(item.entry.bounds.origin.x)-\(item.entry.bounds.origin.y)-\(item.entry.bounds.width)-\(item.entry.bounds.height)"
            let index = keyCount[key, default: 0]
            keyCount[key] = index + 1
            return (entry: item.entry, title: item.title, sameBoundsIndex: index)
        }
    }

    /// Builds window items with icons loaded in parallel (one item per iteration).
    private func buildWindowItemsParallel(deduped: [(entry: CGWindowEntry, title: String, sameBoundsIndex: Int)]) -> [WindowItem] {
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
                isWindowless: false,
                sameBoundsIndex: item.sameBoundsIndex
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
                isWindowless: true,
                sameBoundsIndex: 0
            )
        }
        return buffer.compactMap { $0 }
    }

    /// After titles are resolved: same (pid, title) + overlapping bounds = one logical window (e.g. fullscreen strip+content).
    /// Distinct windows with the same title (e.g. two "New Tab") stay separate because their bounds don't overlap.
    /// Preserves input order (CG front-to-back z-order) so windows display with latest foreground first.
    private func deduplicateByTitleAndOverlap(_ items: [(entry: CGWindowEntry, title: String)]) -> [(entry: CGWindowEntry, title: String)] {
        let key: (CGWindowEntry, String) -> String = { "\($0.pid)-\($1)" }
        let indexed = items.enumerated().map { (index: $0.offset, entry: $0.element.entry, title: $0.element.title) }
        let grouped = Dictionary(grouping: indexed, by: { key($0.entry, $0.title) })

        typealias IndexedGroup = (minIndex: Int, kept: [(entry: CGWindowEntry, title: String)])
        let groupsInOrder: [IndexedGroup] = grouped.values.map { group in
            let minIndex = group.map(\.index).min() ?? 0
            let entries = group.map { (entry: $0.entry, title: $0.title) }
            let kept: [(entry: CGWindowEntry, title: String)]
            if entries.count == 1 {
                kept = entries
            } else {
                let sorted = entries.sorted(by: { ($0.entry.bounds.width * $0.entry.bounds.height) > ($1.entry.bounds.width * $1.entry.bounds.height) })
                var result: [(entry: CGWindowEntry, title: String)] = []
                for item in sorted {
                    let overlapsKept = result.contains { keptItem in
                        let a = keptItem.entry.bounds
                        let b = item.entry.bounds
                        guard a.intersects(b) else { return false }
                        let areaA = a.width * a.height
                        let areaB = b.width * b.height
                        return a.contains(b) && areaB <= areaA / 4 || b.contains(a) && areaA <= areaB / 4
                    }
                    if !overlapsKept { result.append(item) }
                }
                kept = result
            }
            return (minIndex, kept)
        }
        return groupsInOrder.sorted(by: { $0.minIndex < $1.minIndex }).flatMap(\.kept)
    }

    func activateWindow(_ item: WindowItem) {
        if item.isWindowless || item.id == 0 {
            appActivation.activate(pid: item.pid)
            return
        }
        axWindow.bringWindowToFront(
            windowID: item.id, 
            windowTitle: item.title, 
            ownerPID: item.pid, 
            sameBoundsIndex: item.sameBoundsIndex)
    }
}
