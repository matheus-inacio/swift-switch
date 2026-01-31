import Foundation
import AppKit

final class IconService {
    static let shared = IconService()

    private let iconCache = NSCache<NSString, NSImage>()

    private init() {
        iconCache.countLimit = 50
        iconCache.totalCostLimit = 10 * 1024 * 1024 // 10MB
    }

    /// Returns a cached or freshly extracted icon for the given process ID.
    func icon(for pid: pid_t) -> NSImage? {
        guard let app = NSRunningApplication(processIdentifier: pid) else {
            return nil
        }
        return icon(for: app)
    }

    /// Returns a cached or freshly extracted icon for the given running application.
    func icon(for app: NSRunningApplication) -> NSImage? {
        guard let bundleID = app.bundleIdentifier else {
            return nil
        }

        if let cached = iconCache.object(forKey: bundleID as NSString) {
            return cached
        }

        let icon = app.icon ?? NSWorkspace.shared.icon(forFile: app.bundleURL?.path ?? "")
        icon.size = NSSize(width: 32, height: 32)

        let cost = Int(icon.size.width * icon.size.height * 4)
        iconCache.setObject(icon, forKey: bundleID as NSString, cost: cost)

        return icon
    }

    /// Clears the icon cache (e.g. when memory pressure or on demand).
    func invalidateCache() {
        iconCache.removeAllObjects()
    }
}
