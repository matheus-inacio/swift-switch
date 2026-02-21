import Foundation
import AppKit
import CoreGraphics
import ApplicationServices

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
        let appRef = AXUIElementCreateApplication(pid)
        var windowList: CFTypeRef?

        guard AXUIElementCopyAttributeValue(appRef, kAXWindowsAttribute as CFString, &windowList) == .success,
              let windows = windowList as? [AXUIElement] else {
            NSRunningApplication(processIdentifier: pid)?.activate()
            return
        }

        for window in windows {
            var currentWindowID: CGWindowID = 0
            if _AXUIElementGetWindow(window, &currentWindowID) == .success, currentWindowID == targetID {
                AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
                AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                break
            }
        }

        NSRunningApplication(processIdentifier: pid)?.activate()
    }
}

struct AXWindowSnapshot {
    let frame: CGRect
    let title: String
}

@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ identifier: inout CGWindowID) -> AXError
