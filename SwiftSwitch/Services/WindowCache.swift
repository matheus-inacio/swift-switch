import Foundation
import CoreGraphics

/// Lightweight persistent cache for window metadata that must survive across Space switches.
///
/// SwiftSwitch's architecture is snapshot-based — each switcher invocation re-queries everything.
/// When the user switches Spaces, AX's `kAXWindows` only returns windows on the CURRENT Space,
/// so off-Space windows lose their titles and positions. This cache bridges that gap:
///
/// - **Title cache**: Remembers the last known non-empty title per window ID. When AX/CG both
///   return empty (off-Space window), the cached title is used instead.
///
/// - **MRU order**: Tracks Most Recently Used ordering across invocations. Unlike the transient
///   z-index from `CGWindowListCopyWindowInfo`, MRU order is stable across Space switches — a
///   window's "last focused" position doesn't change just because it moved off-screen.
final actor WindowCache {
    static let shared = WindowCache()

    // MARK: - Title Cache

    /// Last known non-empty title per CGWindowID.
    private var titleCache: [CGWindowID: String] = [:]

    /// Returns the cached title for a window, or nil if never seen.
    func cachedTitle(for id: CGWindowID) -> String? {
        titleCache[id]
    }

    /// Updates the cached title — only stores non-empty values.
    func updateTitle(for id: CGWindowID, title: String) {
        guard !title.isEmpty else { return }
        titleCache[id] = title
    }

    /// Batch-update titles from a resolved snapshot.
    func updateTitles(from entries: [(id: CGWindowID, title: String)]) {
        for entry in entries {
            if !entry.title.isEmpty {
                titleCache[entry.id] = entry.title
            }
        }
    }

    // MARK: - MRU Order

    /// Ordered list of window IDs, index 0 = most recently used.
    private var mruOrder: [CGWindowID] = []

    /// Returns the current MRU order.
    func getMRUOrder() -> [CGWindowID] {
        mruOrder
    }

    /// Returns the set of all known window IDs in the MRU cache.
    func knownWindowIDs() -> Set<CGWindowID> {
        Set(mruOrder)
    }

    /// Record the final sorted order from a snapshot as the new MRU baseline.
    func recordMRU(order: [CGWindowID]) {
        mruOrder = order
    }

    /// Promote a specific window to the front of the MRU (e.g. when the user activates it).
    func bumpToFront(windowId: CGWindowID) {
        mruOrder.removeAll { $0 == windowId }
        mruOrder.insert(windowId, at: 0)
    }

    // MARK: - Cleanup

    /// Remove entries for windows that no longer exist.
    func cleanup(validIds: Set<CGWindowID>) {
        titleCache = titleCache.filter { validIds.contains($0.key) }
        mruOrder = mruOrder.filter { validIds.contains($0) }
    }
}