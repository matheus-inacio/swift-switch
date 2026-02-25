import Foundation
import AppKit
import CoreGraphics
import ApplicationServices

final class AXWindowService {
    static let shared = AXWindowService()
    
    private var axElementCache: [CGWindowID: AXUIElement] = [:]
    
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
        NSRunningApplication(processIdentifier: pid)?.activate()
        
        let appRef = AXUIElementCreateApplication(pid)

        func focus(window: AXUIElement) {
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        }
        
        // 0. Check cache first
        if let cachedWindow = axElementCache[targetID] {
            focus(window: cachedWindow)
            return
        }
        
        // 1. Try standard current-space Windows first
        var windowList: CFTypeRef?
        if AXUIElementCopyAttributeValue(appRef, kAXWindowsAttribute as CFString, &windowList) == .success,
        let windows = windowList as? [AXUIElement] {
            
            for window in windows {
                var currentWindowID: CGWindowID = 0
                if _AXUIElementGetWindow(window, &currentWindowID) == .success, currentWindowID == targetID {
                    axElementCache[targetID] = window
                    focus(window: window)
                    return
                }
            }
        }

        // 2. Fallback to Brute-Force ONLY if normal API fails
        if let fallbackWindow = findWindowByBruteForce(windowID: targetID, processID: pid) {
            axElementCache[targetID] = fallbackWindow
            focus(window: fallbackWindow)
        }
    }

    func cleanupCache(validWindowItems: [WindowItem]) {
        var validWindowIDs = Set<CGWindowID>()
        validWindowIDs.reserveCapacity(validWindowItems.count)
        
        for item in validWindowItems {
            if item.id != 0 {
                validWindowIDs.insert(item.id)
            }
        }

        var keysToRemove = [CGWindowID]()
        for key in axElementCache.keys {
            if !validWindowIDs.contains(key) {
                keysToRemove.append(key)
            }
        }

        for key in keysToRemove {
            axElementCache[key] = nil
        }
    }

    private func findWindowByBruteForce(windowID targetID: CGWindowID, processID pid: pid_t) -> AXUIElement? {
        // A remoteToken for AX elements is 20 bytes: 4 bytes (PID) + 4 bytes (0) + 4 bytes ('coco') + 8 bytes (Element ID)
        var remoteToken = Data(count: 20)
        
        remoteToken.replaceSubrange(0..<4, with: withUnsafeBytes(of: pid) { Data($0) })
        remoteToken.replaceSubrange(4..<8, with: withUnsafeBytes(of: Int32(0)) { Data($0) })
        remoteToken.replaceSubrange(8..<12, with: withUnsafeBytes(of: Int32(0x636f636f)) { Data($0) }) // 'coco' in hex
        
        // Use standard GCD to limit execution time to 100ms
        let timeout = DispatchTime.now() + .milliseconds(100)
        
        // Iterate from element ID 0 to 1000 guessing the Accessibility Window ID
        for axUiElementId: UInt64 in 0..<1000 {
            remoteToken.replaceSubrange(12..<20, with: withUnsafeBytes(of: axUiElementId) { Data($0) })
            
            // Attempt to create the Accessibility connection via the token payload
            if let unmanagedElement = _AXUIElementCreateWithRemoteToken(remoteToken as CFData),
            let axUiElement = unmanagedElement.takeRetainedValue() as AXUIElement? {
                var currentWindowID: CGWindowID = 0
                if _AXUIElementGetWindow(axUiElement, &currentWindowID) == .success, currentWindowID == targetID {
                    return axUiElement
                }
            }
            
            if DispatchTime.now() >= timeout {
                break
            }
        }
        
        return nil
    }
}

struct AXWindowSnapshot {
    let frame: CGRect
    let title: String
}

@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ identifier: inout CGWindowID) -> AXError

@_silgen_name("_AXUIElementCreateWithRemoteToken") @discardableResult
func _AXUIElementCreateWithRemoteToken(_ data: CFData) -> Unmanaged<AXUIElement>?
