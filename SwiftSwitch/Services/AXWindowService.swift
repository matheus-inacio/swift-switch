import Foundation
import AppKit
import CoreGraphics
import ApplicationServices

final class AXWindowService: @unchecked Sendable {
    nonisolated static let shared = AXWindowService()
    
    private var axElementCache: [CGWindowID: AXUIElement] = [:]
    
    private init() {}
    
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

    /// Resolve an AXUIElement for a window via remote-token brute-force.
    /// This is the ONLY way to reach windows on other Spaces — AX's `kAXWindows` only lists
    /// current-Space windows. Same technique alt-tab-macos uses in `WindowElementAcquisition`.
    /// - Parameter timeoutMs: Max time budget in milliseconds. Use 100ms for activation (user-initiated,
    ///   worth waiting), 50ms for batch attribute queries (many windows, must stay responsive).
    nonisolated func findWindowByBruteForce(windowID targetID: CGWindowID, processID pid: pid_t, timeoutMs: Int = 100) -> AXUIElement? {
        // A remoteToken for AX elements is 20 bytes: 4 bytes (PID) + 4 bytes (0) + 4 bytes ('coco') + 8 bytes (Element ID)
        var remoteToken = Data(count: 20)
        
        remoteToken.replaceSubrange(0..<4, with: withUnsafeBytes(of: pid) { Data($0) })
        remoteToken.replaceSubrange(4..<8, with: withUnsafeBytes(of: Int32(0)) { Data($0) })
        remoteToken.replaceSubrange(8..<12, with: withUnsafeBytes(of: Int32(0x636f636f)) { Data($0) }) // 'coco' in hex
        
        let timeout = DispatchTime.now() + .milliseconds(timeoutMs)
        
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

    // MARK: - AX Attribute Queries for Window Discrimination
    
    /// Read AX attributes (subrole, role, title) for a batch of windows grouped by PID.
    /// Returns a dictionary keyed by CGWindowID. Windows whose AX element can't be resolved
    /// are simply omitted — the caller treats missing entries as "not a real window".
    nonisolated func queryWindowAttributes(for windows: [(id: CGWindowID, pid: pid_t)]) -> [CGWindowID: AXWindowAttributes] {
        // Group windows by PID so we read each app's kAXWindows only once.
        var byPID = [pid_t: [CGWindowID]]()
        for w in windows {
            byPID[w.pid, default: []].append(w.id)
        }
        
        let pids = Array(byPID.keys)
        guard !pids.isEmpty else { return [:] }
        
        // Each PID's AX query is independent Mach IPC — run them all in parallel.
        // With 10 apps @ ~1.5ms each, this cuts ~15ms serial to ~1.5ms (single slowest app).
        let lock = NSLock()
        var result = [CGWindowID: AXWindowAttributes]()
        result.reserveCapacity(windows.count)
        
        DispatchQueue.concurrentPerform(iterations: pids.count) { index in
            let pid = pids[index]
            guard let wids = byPID[pid] else { return }
            
            let partial = self.queryAttributesForPID(pid: pid, wids: wids)
            
            if !partial.isEmpty {
                lock.lock()
                result.merge(partial) { _, new in new }
                lock.unlock()
            }
        }
        
        return result
    }
    
    /// Query AX attributes for all windows of a single PID. Thread-safe — no shared mutable state.
    /// Only reads from `kAXWindows` (current-Space windows). Off-Space windows are handled
    /// separately via targeted brute-force in `CGWindowListService` for known cached windows only.
    private nonisolated func queryAttributesForPID(pid: pid_t, wids: [CGWindowID]) -> [CGWindowID: AXWindowAttributes] {
        let appRef = AXUIElementCreateApplication(pid)
        
        // Build wid → AXUIElement mapping from the app's current-Space AX windows
        var axByWid = [CGWindowID: AXUIElement]()
        var windowList: CFTypeRef?
        if AXUIElementCopyAttributeValue(appRef, kAXWindowsAttribute as CFString, &windowList) == .success,
           let axWindows = windowList as? [AXUIElement] {
            for axWin in axWindows {
                var wid: CGWindowID = 0
                if _AXUIElementGetWindow(axWin, &wid) == .success, wid != 0 {
                    axByWid[wid] = axWin
                }
            }
        }
        
        // Read attributes for each resolved wid
        var partial = [CGWindowID: AXWindowAttributes]()
        
        for wid in wids {
            guard let axElement = axByWid[wid] else { continue }
            if let attrs = readAttributes(from: axElement) {
                partial[wid] = attrs
            }
        }
        
        return partial
    }
    
    /// Read subrole, role, and title from an AX element in a single batch call.
    private nonisolated func readAttributes(from element: AXUIElement) -> AXWindowAttributes? {
        let keysToRead: [String] = [kAXSubroleAttribute, kAXRoleAttribute, kAXTitleAttribute]
        var values: CFArray?
        let copyResult = AXUIElementCopyMultipleAttributeValues(element, keysToRead as CFArray, [], &values)
        guard copyResult == .success, let valArray = values as? [AnyObject] else { return nil }
        
        let subrole: String? = (valArray.count > 0) ? extractString(valArray[0]) : nil
        let role: String? = (valArray.count > 1) ? extractString(valArray[1]) : nil
        let title: String? = (valArray.count > 2) ? extractString(valArray[2]) : nil
        
        return AXWindowAttributes(subrole: subrole, role: role, title: title)
    }
    
    /// Safely extract a String from a CFTypeRef that may be an AXError placeholder.
    /// AXUIElementCopyMultipleAttributeValues returns AXValue-wrapped errors for missing attributes.
    private nonisolated func extractString(_ value: AnyObject) -> String? {
        // Check if it's an AXValue (which signals an error placeholder)
        if CFGetTypeID(value) == AXValueGetTypeID() {
            return nil
        }
        return value as? String
    }
}

/// AX attributes read for a window during discovery.
/// Used by `CGWindowListService` to discriminate real windows from phantoms.
struct AXWindowAttributes {
    let subrole: String?
    let role: String?
    let title: String?
}
@preconcurrency @_silgen_name("_AXUIElementGetWindow")
nonisolated func _AXUIElementGetWindow(_ element: AXUIElement, _ identifier: inout CGWindowID) -> AXError

@preconcurrency @_silgen_name("_AXUIElementCreateWithRemoteToken") @discardableResult
nonisolated func _AXUIElementCreateWithRemoteToken(_ data: CFData) -> Unmanaged<AXUIElement>?
