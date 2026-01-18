//
//  WindowService.swift
//  SwiftSwitch
//
//  Created by Matheus - Trabalho  on 11/01/26.
//

import Foundation
import AppKit
import CoreGraphics
import ApplicationServices

class WindowService {
    static let shared = WindowService()
    
    private let iconCache = NSCache<NSString, NSImage>()
    
    private init() {
        iconCache.countLimit = 50 // Reduced for memory efficiency
        iconCache.totalCostLimit = 10 * 1024 * 1024 // 10MB limit
    }
    
    func enumerateWindowsAndApps() -> [WindowItem] {
        // 1. Get the Windows (The "Top" List)
        let rawWindows = getCleanWindowList()
        
        // If we got no windows at all, something is wrong (likely permissions)
        // Return empty list to signal the problem
        if rawWindows.isEmpty {
            #if DEBUG
            print("⚠️ getCleanWindowList returned empty - possible permission issue")
            #endif
            // Don't add windowless apps if we have no windows - it's confusing
            return []
        }
        
        // Create a Set of PIDs that definitively HAVE windows
        let pidsWithWindows = Set(rawWindows.map { $0.pid })
        
        // 2. Get the Windowless Apps (The "Bottom" List)
        // ------------------------------------------------
        // We get all running apps, but filter OUT the ones we already found windows for.
        let windowlessApps = NSWorkspace.shared.runningApplications
            .filter { app in
                // Filter 1: Must be a regular app
                guard app.activationPolicy == .regular else { return false }
                
                // Filter 2: Must NOT be in our "Windows" list
                guard !pidsWithWindows.contains(app.processIdentifier) else { return false }
                
                // Filter 3: Exclude current app
                guard app.bundleIdentifier != Bundle.main.bundleIdentifier else { return false }

                // Filter 4: Special case for Finder.
                // Finder is always running, but we only want to show it if it actually
                // has windows (which would be caught in Step 1).
                // If we are here (Step 2), it means Finder has NO windows, so exclude it.
                if app.bundleIdentifier == "com.apple.finder" {
                    return false
                }
                
                return true
            }
            .map { app -> WindowItem in
                // Create a "Dummy" WindowItem for the app
                return WindowItem(
                    id: 0, // No Window ID
                    pid: app.processIdentifier,
                    appName: app.localizedName ?? "Unknown",
                    title: "", // No Title
                    icon: self.getIcon(for: app.processIdentifier),
                    isWindowless: true // Flag for UI logic
                )
            }
            
        // 3. Combine: Windows First, Orphans Last
        // ------------------------------------------------
        return rawWindows + windowlessApps
    }

    // Reuse the clean efficient fetcher from before
    private func getCleanWindowList() -> [WindowItem] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }

        // --- PASS 1: Identify PIDs that are missing titles ---
        var pidsNeedingTitles = Set<pid_t>()
        
        // We filter the raw list first to avoid processing junk (menu bars, tiny windows)
        // This creates a clean array of valid dictionaries we can loop over later.
        let validEntries = list.filter { entry in
            guard let layer = entry[kCGWindowLayer as String] as? Int, layer == 0,
                  let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width > 50, bounds.height > 50 else { return false }
            
            // If the standard title is missing, mark this PID for AX fetching
            let title = entry[kCGWindowName as String] as? String ?? ""
            if title.isEmpty {
                let pid = entry[kCGWindowOwnerPID as String] as? pid_t ?? 0
                pidsNeedingTitles.insert(pid)
            }
            return true
        }

        // --- PASS 2: Batch Fetch AX Data (Only for the PIDs that need it) ---
        // This runs O(K) times (where K is number of apps), not O(N) (number of windows)
        let axCache = fetchAXSnapshots(for: pidsNeedingTitles)

        // --- PASS 3: Build Final List ---
        var items: [WindowItem] = []
        
        for entry in validEntries {
            let pid = entry[kCGWindowOwnerPID as String] as? pid_t ?? 0
            let id = entry[kCGWindowNumber as String] as? CGWindowID ?? 0
            let appName = entry[kCGWindowOwnerName as String] as? String ?? ""
            
            // 1. Try standard title
            var title = entry[kCGWindowName as String] as? String ?? ""
            
            // 2. If missing, look up in our pre-fetched cache
            if title.isEmpty, let snapshots = axCache[pid] {
                // Reconstruct the bounds for matching
                if let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                   let targetFrame = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) {
                    
                    // Find the best match in the snapshots for this PID
                    // "Fuzzy match" because AX frames and CGWindow frames can vary by a few pixels
                    if let match = snapshots.first(where: {
                        $0.frame.intersects(targetFrame) && abs($0.frame.width - targetFrame.width) < 20
                    }) {
                        title = match.title
                    }
                }
            }
            
            // 3. Fallback to App Name
            if title.isEmpty { title = appName }

            items.append(WindowItem(
                id: id,
                pid: pid,
                appName: appName,
                title: title,
                icon: self.getIcon(for: pid),
                isWindowless: false
            ))
        }

        return items
    }
    
    struct AXWindowSnapshot {
        let frame: CGRect
        let title: String
    }

    // Bulk fetcher: Takes a Set of PIDs and returns a dictionary [PID: [Windows]]
    private func fetchAXSnapshots(for pids: Set<pid_t>) -> [pid_t: [AXWindowSnapshot]] {
        var cache: [pid_t: [AXWindowSnapshot]] = [:]
        
        for pid in pids {
            let appElement = AXUIElementCreateApplication(pid)
            var windowsRef: CFTypeRef?
            
            // 1. Fetch all windows for this PID once
            guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
                  let windows = windowsRef as? [AXUIElement] else { continue }
            
            var snapshots: [AXWindowSnapshot] = []
            
            // 2. Extract Frame and Title for each window
            for window in windows {
                var positionRef: CFTypeRef?
                var sizeRef: CFTypeRef?
                var titleRef: CFTypeRef?
                
                guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionRef) == .success,
                      AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
                      AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &titleRef) == .success,
                      let title = titleRef as? String, !title.isEmpty, // Only care if it has a title
                      let posVal = positionRef as! AXValue?,
                      let sizeVal = sizeRef as! AXValue? else { continue }
                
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
    
    private func getIcon(for pid: pid_t) -> NSImage? {
        // Convert the integer PID to an App Object
        guard let app = NSRunningApplication(processIdentifier: pid) else {
            return nil
        }
        // Call your existing function to reuse the cache logic
        return getAppIcon(for: app)
    }
    
    private func getAppIcon(for app: NSRunningApplication) -> NSImage? {
        guard let bundleID = app.bundleIdentifier else {
            return nil
        }
        
        // Check cache first
        if let cachedIcon = iconCache.object(forKey: bundleID as NSString) {
            return cachedIcon
        }

        // Get icon from app (lazy loading)
        let icon = app.icon ?? NSWorkspace.shared.icon(forFile: app.bundleURL?.path ?? "")
        icon.size = NSSize(width: 32, height: 32)
        
        // Cache it with cost based on size
        if let bundleID = app.bundleIdentifier {
            let cost = Int(icon.size.width * icon.size.height * 4) // Rough estimate
            iconCache.setObject(icon, forKey: bundleID as NSString, cost: cost)
        }
        
        return icon
    }
    
    func activateWindow(_ item: WindowItem) {
        // 1. Activate the App (Brings it to front conceptually)
        if let app = NSRunningApplication(processIdentifier: item.pid) {
            app.activate()
        }	

        // 2. Locate the specific window via Accessibility (The Heavy Lift)
        let appElement = AXUIElementCreateApplication(item.pid)
        var windowsRef: CFTypeRef?
        
        // We only query THIS app, not all apps.
        if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
           let windows = windowsRef as? [AXUIElement] {
            
            for window in windows {
                // Match via Window ID (Most reliable if available) or Title
                // Note: _AXUIElementGetWindow` is a private API, so we often fallback to Titles
                if matches(window, target: item) {
                    // Raise ONLY this window
                    AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                    AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
                    return
                }
            }
        }
    }

    // Helper to match the lightweight struct to the heavy AX object
    private func matches(_ element: AXUIElement, target: WindowItem) -> Bool {
        var titleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleRef)
        let axTitle = titleRef as? String ?? ""
        return axTitle == target.title // Simple title matching is usually 99% effective
    }
    
    private func bringWindowToFront(windowID: CGWindowID, windowTitle: String, ownerPID: pid_t) {
        print("🪟 [WINDOW] bringWindowToFront called - windowID: \(windowID), title: '\(windowTitle)', ownerPID: \(ownerPID)")
        
        // Use Accessibility APIs to bring the specific window to front
        // This is more reliable than just activating the app
        guard AccessibilityManager.shared.hasAccessibilityPermissions else {
            print("⚠️ [WINDOW] No accessibility permissions - falling back to app activation only")
            // Fallback: just activate the app if we don't have permissions
            if let app = NSRunningApplication(processIdentifier: ownerPID) {
                print("🪟 [WINDOW] Activating app (no permissions): \(app.localizedName ?? "unknown")")
                app.activate(options: [])
            } else {
                print("❌ [WINDOW] Could not find app with PID: \(ownerPID)")
            }
            return
        }
        
        print("✅ [WINDOW] Accessibility permissions available")
        
        // Try to get window info from CGWindow API (optional - for better matching)
        var targetBounds: CGRect? = nil
        if let windowList = CGWindowListCopyWindowInfo(.optionIncludingWindow, windowID) as? [[String: Any]],
           let windowDict = windowList.first,
           let boundsDict = windowDict[kCGWindowBounds as String] as? [String: Any],
           let x = boundsDict["X"] as? CGFloat,
           let y = boundsDict["Y"] as? CGFloat,
           let width = boundsDict["Width"] as? CGFloat,
           let height = boundsDict["Height"] as? CGFloat {
            targetBounds = CGRect(x: x, y: y, width: width, height: height)
            print("🪟 [WINDOW] Window bounds retrieved from CGWindow API: \(targetBounds!)")
        } else {
            print("⚠️ [WINDOW] Could not get window bounds from CGWindow API (windowID may be invalid), will match by title instead")
        }			
        
        // Activate the app first
        if let app = NSRunningApplication(processIdentifier: ownerPID) {
            print("🪟 [WINDOW] Activating app: \(app.localizedName ?? "unknown") (bundleID: \(app.bundleIdentifier ?? "unknown"))")
            app.activate(options: [])
            print("🪟 [WINDOW] App activation called - isActive: \(app.isActive), isHidden: \(app.isHidden)")
        } else {
            print("❌ [WINDOW] Could not find app with PID: \(ownerPID)")
            return																				
        }
												
        // Small delay to ensure app activation completes, but make it shorter
        print("🪟 [WINDOW] Scheduling window focus after 0.03s delay")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
            print("🪟 [WINDOW] Executing window focus logic")
            // Get the application element
            let appElement = AXUIElementCreateApplication(ownerPID)
            
            // Get all windows for this application
            var windowsRef: CFTypeRef?
            let result = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef)
            
            guard result == .success,
                  let windows = windowsRef as? [AXUIElement] else {
                print("❌ [WINDOW] Failed to get windows from AX API - result: \(result.rawValue)")
                return
            }
            
            print("🪟 [WINDOW] Found \(windows.count) windows via AX API, searching for match...")
            
            // Find the window that matches by title (primary) or bounds (if available)
            for (index, window) in windows.enumerated() {
                // Get window title
                var titleRef: CFTypeRef?
                let _ = AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &titleRef)
                let axWindowTitle = (titleRef as? String) ?? ""
                
                // Get window position and size (for bounds matching if available)
                var positionRef: CFTypeRef?
                var sizeRef: CFTypeRef?
                let positionResult = AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionRef)
                let sizeResult = AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef)
                
                var matched = false
                
                // First try to match by title (most reliable if we have it)
                if !windowTitle.isEmpty && !axWindowTitle.isEmpty && axWindowTitle == windowTitle {
                    print("✅ [WINDOW] Found matching window by title: '\(axWindowTitle)'")
                    matched = true
                }
                // If we have bounds from CGWindow API, try matching by bounds
                else if let targetBounds = targetBounds,
                         positionResult == .success, sizeResult == .success,
                         let positionValue = positionRef,
                         let sizeValue = sizeRef {
                    var axPosition = CGPoint.zero
                    var axSize = CGSize.zero
                    
                    if AXValueGetValue(positionValue as! AXValue, .cgPoint, &axPosition),
                       AXValueGetValue(sizeValue as! AXValue, .cgSize, &axSize) {
                        let axBounds = CGRect(origin: axPosition, size: axSize)
                        
                        let xDiff = abs(axBounds.origin.x - targetBounds.origin.x)
                        let yDiff = abs(axBounds.origin.y - targetBounds.origin.y)
                        let widthDiff = abs(axBounds.width - targetBounds.width)
                        let heightDiff = abs(axBounds.height - targetBounds.height)
                        
                        print("🪟 [WINDOW] Window[\(index)] '\(axWindowTitle)' - bounds: \(axBounds), diff: (x:\(xDiff), y:\(yDiff), w:\(widthDiff), h:\(heightDiff))")
                        
                        // Match if bounds are very close (within 5 pixel tolerance)
                        if xDiff < 5.0 && yDiff < 5.0 && widthDiff < 5.0 && heightDiff < 5.0 {
                            print("✅ [WINDOW] Found matching window by bounds: '\(axWindowTitle)'")
                            matched = true
                        }
                    }
                }
                
                if matched {
                    // Found the window! Bring it to front
                    // Try to perform the raise action if available
                    var actionNames: CFArray?
                    if AXUIElementCopyActionNames(window, &actionNames) == .success,
                       let actions = actionNames as? [String],
                       actions.contains(kAXRaiseAction as String) {
                        print("🪟 [WINDOW] Performing raise action")
                        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                    } else {
                        print("⚠️ [WINDOW] Raise action not available")
                    }
                    
                    // Focus the window (this brings it to front)
                    let focusResult = AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                    if focusResult == .success {
                        print("✅ [WINDOW] Window focused successfully")
                    } else {
                        print("❌ [WINDOW] Failed to focus window - result: \(focusResult.rawValue)")
                    }
                    
                    return
                }
            }
            
            print("⚠️ [WINDOW] No matching window found by title or bounds, trying main window fallback...")
            
            // If we couldn't find a matching window, try to focus the main window
            var mainWindowRef: CFTypeRef?
            let mainWindowResult = AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &mainWindowRef)
            
            if mainWindowResult == .success,
               let mainWindowRef = mainWindowRef {
                print("🪟 [WINDOW] Using main window fallback")
                let mainWindow = mainWindowRef as! AXUIElement
                var actionNames: CFArray?
                if AXUIElementCopyActionNames(mainWindow, &actionNames) == .success,
                   let actions = actionNames as? [String],
                   actions.contains(kAXRaiseAction as String) {
                    print("🪟 [WINDOW] Performing raise action on main window")
                    AXUIElementPerformAction(mainWindow, kAXRaiseAction as CFString)
                }
                let focusResult = AXUIElementSetAttributeValue(mainWindow, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                if focusResult == .success {
                    print("✅ [WINDOW] Main window focused successfully")
                } else {
                    print("❌ [WINDOW] Failed to focus main window - result: \(focusResult.rawValue)")
                }
            } else {
                print("❌ [WINDOW] Could not get main window - result: \(mainWindowResult.rawValue)")
            }
        }
    }
}



/*
 func enumerateAppsAndWindows() -> [WindowItem] {
    guard AccessibilityManager.shared.hasAccessibilityPermissions else {
        print("⚠️ [WINDOW] No accessibility permissions - cannot enumerate windows")
        return []
    }
    
    let currentAppBundleID = Bundle.main.bundleIdentifier ?? ""
    let pidToAppInfo = Dictionary(uniqueKeysWithValues: NSWorkspace.shared.runningApplications
        .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != currentAppBundleID }
        .map { ($0.processIdentifier, (
            bundleID: $0.bundleIdentifier!,
            name: $0.localizedName ?? $0.bundleIdentifier!,
            icon: getAppIcon(for: $0)
        )) })
    
    let cgWindowMap = Dictionary(grouping: (CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? [])
        .compactMap { windowDict -> (pid_t, CGWindowID, CGRect, Int)? in
            guard let windowID = windowDict[kCGWindowNumber as String] as? CGWindowID,
                  let ownerPID = windowDict[kCGWindowOwnerPID as String] as? pid_t,
                  let layer = windowDict[kCGWindowLayer as String] as? Int,
                  layer != 0,
                  let boundsDict = windowDict[kCGWindowBounds as String] as? [String: Any],
                  let x = boundsDict["X"] as? CGFloat,
                  let y = boundsDict["Y"] as? CGFloat,
                  let width = boundsDict["Width"] as? CGFloat,
                  let height = boundsDict["Height"] as? CGFloat else {
                return nil
            }
            return (ownerPID, windowID, CGRect(x: x, y: y, width: width, height: height), layer)
        }, by: { $0.0 })
        .mapValues { $0.map { (id: $0.1, bounds: $0.2, layer: $0.3) } }
    
    var seenPIDs = Set<pid_t>()
    var usedWindowIDs = Set<CGWindowID>()
    var windowItems: [WindowItem] = []
    var zOrderIndex = 0
    
    for (pid, appInfo) in pidToAppInfo {
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement],
              !windows.isEmpty else {
            continue
        }
        
        let validWindows = windows.compactMap { window -> (AXUIElement, String, CGRect, Bool)? in
            var titleRef: CFTypeRef?
            let windowTitle = (AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &titleRef) == .success) ? (titleRef as? String ?? "") : ""
            
            var positionRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            var axPosition = CGPoint.zero
            var axSize = CGSize.zero
            var hasBounds = false
            
            if AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionRef) == .success,
               AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
               let positionValue = positionRef,
               let sizeValue = sizeRef {
                if AXValueGetValue(positionValue as! AXValue, .cgPoint, &axPosition),
                   AXValueGetValue(sizeValue as! AXValue, .cgSize, &axSize) {
                    hasBounds = true
                }
            }
            
            let axBounds = CGRect(origin: axPosition, size: axSize)
            
            if hasBounds && (axSize.width <= 0 || axSize.height <= 0) {
                return nil
            }
            
            if hasBounds && (axSize.width < 50 || axSize.height < 50) {
                return nil
            }
            
            return (window, windowTitle, axBounds, hasBounds)
        }
        
        let finalFilteredWindows = validWindows.filter { windowData in
            let trimmedTitle = windowData.1.trimmingCharacters(in: .whitespacesAndNewlines)
            if appInfo.bundleID == "com.apple.finder" {
                return !trimmedTitle.isEmpty && trimmedTitle != "Finder" && trimmedTitle.lowercased() != "finder"
            }
            if validWindows.count > 1 {
                let windowsWithRealTitles = validWindows.filter { $0.1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false && $0.1.trimmingCharacters(in: .whitespacesAndNewlines) != appInfo.name }
                return !windowsWithRealTitles.isEmpty ? (!trimmedTitle.isEmpty && trimmedTitle != appInfo.name) : true
            }
            return true
        }
        
        if !finalFilteredWindows.isEmpty {
            seenPIDs.insert(pid)
        }
        
        let cgWindows = cgWindowMap[pid] ?? []
        for windowData in finalFilteredWindows {
            let windowID: CGWindowID = {
                if windowData.3 {
                    if let matched = cgWindows.first(where: { !usedWindowIDs.contains($0.id) &&
                        abs($0.bounds.origin.x - windowData.2.origin.x) < 5.0 &&
                        abs($0.bounds.origin.y - windowData.2.origin.y) < 5.0 &&
                        abs($0.bounds.width - windowData.2.width) < 5.0 &&
                        abs($0.bounds.height - windowData.2.height) < 5.0 }) {
                        return matched.id
                    }
                }
                if let firstUnused = cgWindows.first(where: { !usedWindowIDs.contains($0.id) }) {
                    return firstUnused.id
                }
                if windowData.3 {
                    let combined = Int(windowData.2.origin.x * 1000) ^ Int(windowData.2.origin.y * 1000) ^ Int(windowData.2.width * 1000) ^ Int(windowData.2.height * 1000)
                    let safeValue = abs(combined) % Int(UInt32.max)
                    return CGWindowID(safeValue == 0 ? 1 : UInt32(safeValue))
                }
                return 0
            }()
            
            guard windowID != 0 else { continue }
            usedWindowIDs.insert(windowID)
            
            var minimizedRef: CFTypeRef?
            let isMinimized = AXUIElementCopyAttributeValue(windowData.0, kAXMinimizedAttribute as CFString, &minimizedRef) == .success && (minimizedRef as? Bool == true)
            
            windowItems.append(WindowItem(
                window: WindowInfo(id: windowID, title: windowData.1, ownerPID: pid, layer: isMinimized ? -1 : 1, isOnScreen: !isMinimized),
                appBundleIdentifier: appInfo.bundleID,
                appName: appInfo.name,
                appProcessIdentifier: pid,
                appIcon: appInfo.icon,
                zOrder: zOrderIndex
            ))
            zOrderIndex += 1
        }
    }
    
    windowItems.sort { $0.zOrder < $1.zOrder }
    let appsWithoutWindows = pidToAppInfo
        .filter { !seenPIDs.contains($0.key) && $0.value.bundleID != "com.apple.finder" }
        .enumerated()
        .map { WindowItem(window: nil, appBundleIdentifier: $0.element.value.bundleID, appName: $0.element.value.name, appProcessIdentifier: $0.element.key, appIcon: $0.element.value.icon, zOrder: zOrderIndex + $0.offset) }
    
    print("✅ [WINDOW] Enumerated \(windowItems.count) windows and \(appsWithoutWindows.count) apps without windows")
    return windowItems + appsWithoutWindows
}*/
