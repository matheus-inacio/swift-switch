import Foundation
import AppKit

struct WindowItem: Identifiable, Hashable {
    let id: CGWindowID      // Use 0 for windowless apps
    let pid: pid_t          // Short for processIdentifier
    let appName: String
    let title: String
    let icon: NSImage?
    let isWindowless: Bool 
    /// Index among windows with same (pid, title, bounds) in CG z-order. Used on activation to pick the right AX window without re-querying CG.
    let sameBoundsIndex: Int
    var id_wrapper: String { "\(id)-\(pid)" }

    func with(
        id: CGWindowID? = nil,
        pid: pid_t? = nil,
        appName: String? = nil,
        title: String? = nil,
        icon: NSImage?? = nil,
        isWindowless: Bool? = nil,
        sameBoundsIndex: Int? = nil
    ) -> WindowItem {
        WindowItem(
            id: id ?? self.id,
            pid: pid ?? self.pid,
            appName: appName ?? self.appName,
            title: title ?? self.title,
            icon: icon != nil ? icon! : self.icon,
            isWindowless: isWindowless ?? self.isWindowless,
            sameBoundsIndex: sameBoundsIndex ?? self.sameBoundsIndex
        )
    }
}
