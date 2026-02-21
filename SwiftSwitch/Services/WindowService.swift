import Foundation
import AppKit
import CoreGraphics

final class WindowService {
    static let shared = WindowService()

    private let cgWindowList = CGWindowListService.shared
    private let appActivation = AppActivationService.shared
    private let axWindow = AXWindowService.shared

    private init() {}

    func enumerateWindowsAndApps() async -> [WindowItem] {
        let items = await cgWindowList.getOnScreenWindows()
        #if DEBUG
        if items.isEmpty {
            print("⚠️ getOnScreenWindows returned empty - possible permission issue")
        }
        #endif
        return items
    }

    nonisolated func activateWindow(_ item: WindowItem) {
        if item.isWindowless || item.id == 0 {
            appActivation.activate(pid: item.pid)
            return
        }

        axWindow.bringWindowToFront(windowID: item.id, processID: item.pid)
    }
}
