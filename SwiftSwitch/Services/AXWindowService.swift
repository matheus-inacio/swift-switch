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
        var psn = ProcessSerialNumber()
        guard GetProcessForPID(pid, &psn) == noErr else { return }
        // 1. Tell SkyLight to bring this specific window's process to front.
        let _ = _SLPSSetFrontProcessWithOptions(&psn, targetID, SLPSMode.userGenerated.rawValue)
        // 2. Synthesize the low-level events that make macOS treat the window as "key".
        self.makeKeyWindow(psn: &psn, windowID: targetID)
        // 3. Use Accessibility API to raise and focus the window (works within the same space,
        //    and reinforces focus after the space switch above).
        let appRef = AXUIElementCreateApplication(pid)
        var windowList: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appRef, kAXWindowsAttribute as CFString, &windowList) == .success,
              let windows = windowList as? [AXUIElement] else { return }
        for window in windows {
            var currentWindowID: CGWindowID = 0
            if _AXUIElementGetWindow(window, &currentWindowID) == .success, currentWindowID == targetID {
                AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
                AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                break
            }
        }

        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        app.activate()
    }

    private func makeKeyWindow(psn: inout ProcessSerialNumber, windowID: CGWindowID) {
        var wid = windowID
        var bytes = [UInt8](repeating: 0, count: 0xf8)
        bytes[0x04] = 0xf8
        bytes[0x3a] = 0x10

        let widSize = MemoryLayout<UInt32>.size
        memcpy(&bytes[0x3c], &wid, widSize)

        memset(&bytes[0x20], 0xff, 0x10)
        bytes[0x08] = 0x01
        _ = SLPSPostEventRecordTo(&psn, &bytes)
        bytes[0x08] = 0x02
        _ = SLPSPostEventRecordTo(&psn, &bytes)
    }

    private enum SLPSMode: UInt32 {
        case allWindows  = 0x01
        case userGenerated = 0x02
        case noWindows   = 0x04
    }
}

struct AXWindowSnapshot {
    let frame: CGRect
    let title: String
}

@_silgen_name("_SLPSSetFrontProcessWithOptions")
private func _SLPSSetFrontProcessWithOptions(
    _ psn: inout ProcessSerialNumber,
    _ wid: CGWindowID,
    _ mode: UInt32
) -> OSErr

@_silgen_name("SLPSPostEventRecordTo")
private func SLPSPostEventRecordTo(
    _ psn: inout ProcessSerialNumber,
    _ bytes: inout [UInt8]
) -> OSErr

@_silgen_name("GetProcessForPID")
private func GetProcessForPID(_ pid: pid_t, _ psn: inout ProcessSerialNumber) -> OSErr

@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ identifier: inout CGWindowID) -> AXError

@_silgen_name("_AXUIElementCreateWithRemoteToken") @discardableResult
func _AXUIElementCreateWithRemoteToken(_ data: CFData) -> Unmanaged<AXUIElement>?
