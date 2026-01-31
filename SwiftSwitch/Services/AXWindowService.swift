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

    /// Batch-fetches window snapshots for the given PIDs. O(K) AX calls, not O(N) windows.
    func fetchSnapshots(for pids: Set<pid_t>) -> [pid_t: [AXWindowSnapshot]] {
        var cache: [pid_t: [AXWindowSnapshot]] = [:]

        for pid in pids {
            let appElement = AXUIElementCreateApplication(pid)
            var windowsRef: CFTypeRef?

            guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
                  let windows = windowsRef as? [AXUIElement] else { continue }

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

    /// Brings a specific window to front by ID/title/pid (activate app, then match and focus). Used when richer matching is needed.
    func bringWindowToFront(windowID: CGWindowID, windowTitle: String, ownerPID: pid_t) {
        guard AccessibilityManager.shared.hasAccessibilityPermissions else {
            AppActivationService.shared.activate(pid: ownerPID)
            return
        }

        let targetBounds = CGWindowListService.shared.bounds(forWindowID: windowID)
        AppActivationService.shared.activate(pid: ownerPID)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            self?.performFocusAfterActivation(
                ownerPID: ownerPID,
                windowTitle: windowTitle,
                targetBounds: targetBounds
            )
        }
    }

    // MARK: - Private

    private func matchesAXElement(_ element: AXUIElement, title: String) -> Bool {
        var titleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleRef)
        let axTitle = titleRef as? String ?? ""
        return axTitle == title
    }

    private func performFocusAfterActivation(ownerPID: pid_t, windowTitle: String, targetBounds: CGRect?) {
        let appElement = AXUIElementCreateApplication(ownerPID)
        var windowsRef: CFTypeRef?

        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else { return }

        for window in windows {
            var titleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &titleRef)
            let axWindowTitle = (titleRef as? String) ?? ""

            var matched = false
            if !windowTitle.isEmpty, !axWindowTitle.isEmpty, axWindowTitle == windowTitle {
                matched = true
            } else if let targetBounds = targetBounds {
                var positionRef: CFTypeRef?
                var sizeRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionRef) == .success,
                   AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
                   let positionValue = positionRef, let sizeValue = sizeRef {
                    var axPosition = CGPoint.zero
                    var axSize = CGSize.zero
                    if AXValueGetValue(positionValue as! AXValue, .cgPoint, &axPosition),
                       AXValueGetValue(sizeValue as! AXValue, .cgSize, &axSize) {
                        let axBounds = CGRect(origin: axPosition, size: axSize)
                        if abs(axBounds.origin.x - targetBounds.origin.x) < 5,
                           abs(axBounds.origin.y - targetBounds.origin.y) < 5,
                           abs(axBounds.width - targetBounds.width) < 5,
                           abs(axBounds.height - targetBounds.height) < 5 {
                            matched = true
                        }
                    }
                }
            }

            if matched {
                var actionNames: CFArray?
                if AXUIElementCopyActionNames(window, &actionNames) == .success,
                   let actions = actionNames as? [String],
                   actions.contains(kAXRaiseAction as String) {
                    AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                }
                AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                return
            }
        }

        // Fallback: main window
        var mainWindowRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &mainWindowRef) == .success,
           let ref = mainWindowRef {
            let mainWindow = ref as! AXUIElement
            var actionNames: CFArray?
            if AXUIElementCopyActionNames(mainWindow, &actionNames) == .success,
               let actions = actionNames as? [String],
               actions.contains(kAXRaiseAction as String) {
                AXUIElementPerformAction(mainWindow, kAXRaiseAction as CFString)
            }
            AXUIElementSetAttributeValue(mainWindow, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        }
    }
}
