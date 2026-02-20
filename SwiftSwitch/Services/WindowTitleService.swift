import Foundation
import CoreGraphics
import os

final class WindowTitleService {
    static let shared = WindowTitleService()
    private let axWindow = AXWindowService.shared

    private let cacheLock = OSAllocatedUnfairLock(initialState: [String: String]())

    private init() {}

    func resolveTitles(for entries: [CGWindowEntry]) -> [CGWindowEntry] {
        guard !entries.isEmpty else { return [] }

        var resolvedTitles: [String: String] = [:]
        var pidsNeedingTitles = Set<pid_t>()

        // 1. Populate existing titles and find missing PIDs
        for entry in entries {
            if entry.windowItem.title.isEmpty {
                pidsNeedingTitles.insert(entry.windowItem.pid)
            } else {
                resolvedTitles[entry.windowItem.id_wrapper] = entry.windowItem.title
            }
        }
        
        guard !pidsNeedingTitles.isEmpty else {
            return entries
        }

        // 2. Fetch missing titles via AX
        let axCache = axWindow.fetchSnapshots(for: pidsNeedingTitles)

        for pid in pidsNeedingTitles {
            guard let snapshots = axCache[pid] else { continue }
            
            let pidEntries = entries.filter { $0.windowItem.pid == pid }

            resolveOneToOne(
                entries: pidEntries,
                snapshots: snapshots,
                resolvedTitles: &resolvedTitles
            )

            applyStripContentFallback(
                entries: pidEntries,
                resolvedTitles: &resolvedTitles
            )
        }

        // 3. Prepare data for the lock closure
        let missingKeys = entries
            .map { $0.windowItem.id_wrapper }
            .filter { resolvedTitles[$0] == nil }
            
        let newlyResolved = resolvedTitles // Immutable copy for the closure to read

        // 4. Read/Write to the cache safely, returning matches instead of mutating
        let cachedMatches = cacheLock.withLock { cache -> [String: String] in
            var foundInCache: [String: String] = [:]
            
            // Fallback to cache for still-unresolved titles
            for key in missingKeys {
                if let cachedTitle = cache[key], !cachedTitle.isEmpty {
                    foundInCache[key] = cachedTitle
                }
            }
            
            // Update cache with newly resolved titles
            for (key, title) in newlyResolved where !title.isEmpty {
                cache[key] = title
            }
            
            return foundInCache
        }

        // 5. Apply the cached matches safely outside the closure
        for (key, title) in cachedMatches {
            resolvedTitles[key] = title
        }

        // 6. Final mapping
        return entries.map { entry in
            let key = entry.windowItem.id_wrapper
            var finalTitle = resolvedTitles[key] ?? entry.windowItem.title
            
            if finalTitle.isEmpty {
                finalTitle = entry.windowItem.appName
            }

            return CGWindowEntry(
                windowItem: entry.windowItem.with(title: finalTitle),
                bounds: entry.bounds
            )
        }
    }

    private func resolveOneToOne(
        entries: [CGWindowEntry],
        snapshots: [AXWindowSnapshot],
        resolvedTitles: inout [String: String]
    ) {
        var matches: [(entry: CGWindowEntry, snapshotIndex: Int, area: CGFloat)] = []

        for (sIdx, snapshot) in snapshots.enumerated() {
            for entry in entries where resolvedTitles[entry.windowItem.id_wrapper] == nil {
                guard entry.bounds.intersects(snapshot.frame),
                      abs(entry.bounds.width - snapshot.frame.width) < 20 else { continue }
                
                let intersection = entry.bounds.intersection(snapshot.frame)
                let area = intersection.width * intersection.height
                matches.append((entry, sIdx, area))
            }
        }

        matches.sort { $0.area > $1.area }

        var usedEntries = Set<CGWindowID>()
        var usedSnapshots = Set<Int>()

        for match in matches {
            guard !usedEntries.contains(match.entry.windowItem.id),
                  !usedSnapshots.contains(match.snapshotIndex) else { continue }

            resolvedTitles[match.entry.windowItem.id_wrapper] = snapshots[match.snapshotIndex].title
            usedEntries.insert(match.entry.windowItem.id)
            usedSnapshots.insert(match.snapshotIndex)
        }
    }

    private func applyStripContentFallback(
        entries: [CGWindowEntry],
        resolvedTitles: inout [String: String]
    ) {
        let unresolvedEntries = entries.filter { resolvedTitles[$0.windowItem.id_wrapper] == nil }
        let resolvedEntries = entries.filter { resolvedTitles[$0.windowItem.id_wrapper] != nil }

        for unresolved in unresolvedEntries {
            for resolved in resolvedEntries {
                let parentBounds = resolved.bounds
                let childBounds = unresolved.bounds
                
                guard parentBounds.intersects(childBounds) else { continue }
                
                let parentArea = parentBounds.width * parentBounds.height
                let childArea = childBounds.width * childBounds.height
                
                if parentBounds.contains(childBounds), childArea <= (parentArea / 4) {
                    resolvedTitles[unresolved.windowItem.id_wrapper] = resolvedTitles[resolved.windowItem.id_wrapper]
                    break
                }
            }
        }
    }
}
