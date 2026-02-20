import Foundation
import AppKit
import CoreGraphics
import ApplicationServices

/// Snapshot of a window from the AX API (frame + title).
struct AXWindowSnapshot {
    let frame: CGRect
    let title: String
}

final class AXWindowService {
    static let shared = AXWindowService()

    private init() {}

    func fetchSnapshots(for pids: Set<pid_t>) -> [pid_t: [AXWindowSnapshot]] {
        var cache: [pid_t: [AXWindowSnapshot]] = [:]

        for pid in pids {
            let appElement = AXUIElementCreateApplication(pid)
            var windowsRef: CFTypeRef?

            guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
                  let windows = windowsRef as? [AXUIElement] else {
                continue
            }

            var snapshots: [AXWindowSnapshot] = []

            for window in windows {
                var positionRef: CFTypeRef?
                var sizeRef: CFTypeRef?
                var titleRef: CFTypeRef?

                guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionRef) == .success,
                      AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
                      AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &titleRef) == .success,
                      let title = titleRef as? String, !title.isEmpty,
                      let posVal = positionRef as! AXValue?,
                      let sizeVal = sizeRef as! AXValue? else {
                    continue
                }

                var position = CGPoint.zero
                var size = CGSize.zero
                AXValueGetValue(posVal, .cgPoint, &position)
                AXValueGetValue(sizeVal, .cgSize, &size)

                snapshots.append(AXWindowSnapshot(frame: CGRect(origin: position, size: size), title: title))
            }

            if !snapshots.isEmpty {
                cache[pid] = snapshots
            }
        }

        return cache
    }

    func bringWindowToFront(windowID targetID: CGWindowID, processID pid: pid_t) {
        // 1. Activate the application using the modern syntax
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        
        app.activate()
        
        // 2. Create the AX application object
        let appRef = AXUIElementCreateApplication(pid)
        var windowList: CFTypeRef?
        
        // 3. Get all windows of the application
        let result = AXUIElementCopyAttributeValue(appRef, kAXWindowsAttribute as CFString, &windowList)
        
        guard result == .success, let windows = windowList as? [AXUIElement] else {
            print("Could not retrieve windows for PID \(pid)")
            return
        }
        
        // 4. Iterate to find the matching CGWindowID
        for window in windows {
            var currentWindowID: CGWindowID = 0
            
            if _AXUIElementGetWindow(window, &currentWindowID) == .success {
                if currentWindowID == targetID {
                    
                    // 5. Raise the window visually
                    AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                    
                    // 6. Force the window to be the Main window of that app
                    AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
                    
                    // 7. Force keyboard focus to this specific window
                    AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                    
                    return
                }
            }
        }
    }
    
    @_silgen_name("_AXUIElementGetWindow")
    func _AXUIElementGetWindow(_ element: AXUIElement, _ identifier: inout CGWindowID) -> AXError
}
