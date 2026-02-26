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
        axWindow.cleanupCache(validWindowItems: items)        
        return items
    }

    func activateWindow(_ item: WindowItem) {
        if item.isWindowless || item.id == 0 {
            appActivation.activate(pid: item.pid)
            return
        }

        axWindow.bringWindowToFront(windowID: item.id, processID: item.pid)
        Task {
            await cgWindowList.updateSelectedCache(windowId: item.id)
        }
    }
}
