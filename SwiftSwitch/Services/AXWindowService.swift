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

    /// Batch-fetches window snapshots for the given PIDs.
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

    /// Finds the window matching the item (by title) and raises it, sets main. Call after activating the app.
    func focusWindow(_ item: WindowItem) {
        let appElement = AXUIElementCreateApplication(item.pid)
        var windowsRef: CFTypeRef?

        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else { return }

        for window in windows {
            if matchesAXElement(window, title: item.title) {
                AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
                return
            }
        }
    }

    /// Brings a specific window to front by ID/title/pid (activate app, then match and focus). sameBoundsIndex was computed at open so we don't re-query CG on release.
    func bringWindowToFront(windowID: CGWindowID, windowTitle: String, ownerPID: pid_t, sameBoundsIndex: Int) {        
        guard AccessibilityManager.shared.hasAccessibilityPermissions else {
            AppActivationService.shared.activate(pid: ownerPID)
            return
        }

        let targetBounds = CGWindowListService.shared.bounds(forWindowID: windowID)
        AppActivationService.shared.activate(pid: ownerPID)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.performFocusAfterActivation(
                ownerPID: ownerPID,
                windowTitle: windowTitle,
                targetBounds: targetBounds,
                sameBoundsIndex: sameBoundsIndex
            )
        }
    }

    @_silgen_name("_AXUIElementGetWindow")
    func _AXUIElementGetWindow(_ element: AXUIElement, _ identifier: inout CGWindowID) -> AXError

    func bringWindowToFront(windowID targetID: CGWindowID, processID pid: pid_t) {
        // 1. Activate the application using the modern syntax
        // For an Accessibility-privileged window switcher triggered by user input,
        // calling activate() without options is the correct macOS 14+ approach.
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

    // MARK: - Private

    private func matchesAXElement(_ element: AXUIElement, title: String) -> Bool {
        var titleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleRef)
        let axTitle = titleRef as? String ?? ""
        return axTitle == title
    }

    private func performFocusAfterActivation(ownerPID: pid_t, windowTitle: String, targetBounds: CGRect?, sameBoundsIndex: Int) {
        let appElement = AXUIElementCreateApplication(ownerPID)
        var windowsRef: CFTypeRef?

        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else { return }

        let screenHeight = NSScreen.main?.frame.height ?? 0
        let tolerance: CGFloat = 15

        // 1) When we have targetBounds, collect AX windows that match bounds (and optionally title), then pick by sameBoundsIndex (computed at open).
        if let targetBounds = targetBounds {
            let matchingAXWindows = windows.filter { window in
                guard let (axPosition, axSize) = getAXPositionAndSize(window) else { return false }
                let axTopLeftY = screenHeight - axPosition.y - axSize.height
                let matchTopLeft = abs(axPosition.x - targetBounds.origin.x) < tolerance
                    && abs(axTopLeftY - targetBounds.origin.y) < tolerance
                    && abs(axSize.width - targetBounds.width) < tolerance
                    && abs(axSize.height - targetBounds.height) < tolerance
                let matchRaw = abs(axPosition.x - targetBounds.origin.x) < tolerance
                    && abs(axPosition.y - targetBounds.origin.y) < tolerance
                    && abs(axSize.width - targetBounds.width) < tolerance
                    && abs(axSize.height - targetBounds.height) < tolerance
                if !matchTopLeft && !matchRaw { return false }
                if windowTitle.isEmpty { return true }
                var titleRef: CFTypeRef?
                AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &titleRef)
                return (titleRef as? String) ?? "" == windowTitle
            }

            if !matchingAXWindows.isEmpty {
                let index = min(sameBoundsIndex, matchingAXWindows.count - 1)
                raiseAndFocus(matchingAXWindows[index])
                return
            }

            // 2) No exact match: pick AX window whose center is closest to targetBounds center (same-title windows)
            if !windowTitle.isEmpty, let best = findClosestAXWindow(windows: windows, targetBounds: targetBounds, screenHeight: screenHeight, titleFilter: windowTitle) {
                raiseAndFocus(best)
                return
            }
        }

        // 3) Fall back to first window with matching title
        for window in windows {
            var titleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &titleRef)
            let axWindowTitle = (titleRef as? String) ?? ""
            if !windowTitle.isEmpty, !axWindowTitle.isEmpty, axWindowTitle == windowTitle {
                raiseAndFocus(window)
                return
            }
        }

        // Fallback: main window
        var mainWindowRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &mainWindowRef) == .success,
           let ref = mainWindowRef {
            let mainWindow = ref as! AXUIElement
            raiseAndFocus(mainWindow)
        }
    }

    private func getAXPositionAndSize(_ window: AXUIElement) -> (CGPoint, CGSize)? {
        var positionRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let positionValue = positionRef, let sizeValue = sizeRef else { return nil }
        var axPosition = CGPoint.zero
        var axSize = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &axPosition),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &axSize) else { return nil }
        return (axPosition, axSize)
    }

    private func raiseAndFocus(_ window: AXUIElement) {
        var actionNames: CFArray?
        if AXUIElementCopyActionNames(window, &actionNames) == .success,
           let actions = actionNames as? [String],
           actions.contains(kAXRaiseAction as String) {
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        }
        AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    }

    /// When exact bounds don't match (e.g. coord system or scaling), pick the window with same title whose center is closest to target center.
    private func findClosestAXWindow(windows: [AXUIElement], targetBounds: CGRect, screenHeight: CGFloat, titleFilter: String) -> AXUIElement? {
        let targetCenterX = targetBounds.midX
        let targetCenterYTopLeft = targetBounds.midY
        let targetCenterY = screenHeight - targetCenterYTopLeft

        var best: (element: AXUIElement, distance: CGFloat)?
        for window in windows {
            var titleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &titleRef)
            let axTitle = (titleRef as? String) ?? ""
            if titleFilter.isEmpty || axTitle != titleFilter { continue }
            guard let (pos, size) = getAXPositionAndSize(window) else { continue }
            let centerX = pos.x + size.width / 2
            let centerY = pos.y + size.height / 2
            let dx = centerX - targetCenterX
            let dy = centerY - targetCenterY
            let distance = dx * dx + dy * dy
            if best == nil || distance < best!.distance {
                best = (window, distance)
            }
        }
        return best?.element
    }
}
