import Foundation
import AppKit
import CoreGraphics

/// Resolves window titles from CG (when available) or AX, with one-to-one matching so
/// e.g. New Tab and video windows don't swap titles. Caches resolved titles as fallback when AX fails.
final class WindowTitleService {
    static let shared = WindowTitleService()

    private let axWindow = AXWindowService.shared

    /// Cache key: "\(pid)-\(windowID)". Used when AX doesn't return a match (e.g. window on another Space).
    private var titleCache: [String: String] = [:]
    private let cacheQueue = DispatchQueue(label: "WindowTitleService.cache", attributes: .concurrent)

    private init() {}

    /// Resolves a title for each entry: CG title if present, else AX (one-to-one match), else cached, else app name.
    /// Updates the internal cache when a title is resolved so it can be used as fallback next time.
    func resolveTitles(for entries: [CGWindowEntry]) -> [(entry: CGWindowEntry, title: String)] {
        guard !entries.isEmpty else { return [] }

        let pidsNeedingTitles = Set(entries.filter { $0.titleFromCG.isEmpty }.map(\.pid))
        let axCache = axWindow.fetchSnapshots(for: pidsNeedingTitles)

        var resolvedTitles: [String: String] = [:]
        let key: (CGWindowEntry) -> String = { "\($0.pid)-\($0.windowID)" }

        for entry in entries {
            resolvedTitles[key(entry)] = entry.titleFromCG.isEmpty ? "" : entry.titleFromCG
        }

        for pid in pidsNeedingTitles {
            guard let snapshots = axCache[pid] else { continue }
            let pidEntries = entries.filter { $0.pid == pid }
            resolveOneToOne(pid: pid, entries: pidEntries, snapshots: snapshots, resolvedTitles: &resolvedTitles, key: key)
            applyStripContentFallback(entries: pidEntries, resolvedTitles: &resolvedTitles, key: key)
        }

        // Use cache as fallback for entries still without a title
        for entry in entries where (resolvedTitles[key(entry)] ?? "").isEmpty {
            if let cached = cacheQueue.sync(execute: { titleCache[key(entry)] }), !cached.isEmpty {
                resolvedTitles[key(entry)] = cached
            }
        }

        // Update cache with newly resolved titles
        cacheQueue.async(flags: .barrier) { [weak self] in
            guard let self = self else { return }
            for (k, title) in resolvedTitles where !title.isEmpty {
                self.titleCache[k] = title
            }
        }

        return entries.map { entry in
            let title = (resolvedTitles[key(entry)] ?? entry.titleFromCG).isEmpty ? entry.appName : (resolvedTitles[key(entry)] ?? entry.titleFromCG)
            return (entry, title)
        }
    }

    // MARK: - Private

    /// One-to-one matching: each AX snapshot is assigned to at most one CG entry (the one it overlaps most).
    private func resolveOneToOne(
        pid: pid_t,
        entries: [CGWindowEntry],
        snapshots: [AXWindowSnapshot],
        resolvedTitles: inout [String: String],
        key: (CGWindowEntry) -> String
    ) {
        typealias Pair = (entry: CGWindowEntry, snapshotIndex: Int, area: CGFloat)
        var pairs: [Pair] = []
        for (sIdx, snapshot) in snapshots.enumerated() {
            for entry in entries where (resolvedTitles[key(entry)] ?? "").isEmpty {
                guard entry.bounds.intersects(snapshot.frame), abs(entry.bounds.width - snapshot.frame.width) < 20 else { continue }
                let inter = entry.bounds.intersection(snapshot.frame)
                let area = inter.width * inter.height
                pairs.append((entry, sIdx, area))
            }
        }
        pairs.sort(by: { $0.area > $1.area })
        var usedEntries = Set<CGWindowID>()
        var usedSnapshots = Set<Int>()
        for (entry, sIdx, _) in pairs {
            guard !usedEntries.contains(entry.windowID), !usedSnapshots.contains(sIdx) else { continue }
            resolvedTitles[key(entry)] = snapshots[sIdx].title
            usedEntries.insert(entry.windowID)
            usedSnapshots.insert(sIdx)
        }
    }

    /// Entries still empty that are contained in a titled entry (strip+content) get that title.
    private func applyStripContentFallback(
        entries: [CGWindowEntry],
        resolvedTitles: inout [String: String],
        key: (CGWindowEntry) -> String
    ) {
        for entry in entries where (resolvedTitles[key(entry)] ?? "").isEmpty {
            let entryKey = key(entry)
            for other in entries where other.windowID != entry.windowID {
                guard let otherTitle = resolvedTitles[key(other)], !otherTitle.isEmpty else { continue }
                let a = other.bounds
                let b = entry.bounds
                guard a.intersects(b) else { continue }
                let areaA = a.width * a.height
                let areaB = b.width * b.height
                if a.contains(b), areaB <= areaA / 4 {
                    resolvedTitles[entryKey] = otherTitle
                    break
                }
            }
        }
    }
}
