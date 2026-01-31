import Foundation
import AppKit

struct WindowItem: Identifiable, Hashable {
    let id: CGWindowID      // Use 0 for windowless apps
    let pid: pid_t          // Short for processIdentifier
    let appName: String
    let title: String
    let icon: NSImage?
    let isWindowless: Bool  // Easy flag for UI logic
    /// Index among windows with same (pid, title, bounds) in CG z-order. Used on activation to pick the right AX window without re-querying CG.
    let sameBoundsIndex: Int

    // Helper to satisfy Identifiable
    var id_wrapper: String { "\(id)-\(pid)" }
}
