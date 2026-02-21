import ScreenCaptureKit

final class ScreenCaptureKitService {
    static let shared = ScreenCaptureKitService()

    private let iconShared = IconService.shared
    
    func listAllWindows() async -> [WindowItem] {
        do {
            // SCShareableContent.current is the modern entry point
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            var windowItems: [WindowItem] = []
            
            // Dictionary to track z-order index for windows with identical properties
            var boundsTracker: [pid_t: Int] = [:]
            
            for window in content.windows {
                // Only include standard windows (Layer 0)
                guard window.windowLayer == 0 else {
                    continue
                }
                
                // Valid windows have titles
                let title = window.title ?? ""
                guard !title.isEmpty else {
                    continue
                }
                
                // Check frame size
                let frame = window.frame
                guard frame.width > 50, frame.height > 50 else {
                    continue
                }
                
                // Get the running application instance
                let pid = window.owningApplication?.processID ?? 0
                guard let runningApp = NSRunningApplication(processIdentifier: pid) else {
                    continue
                }
                
                // Only include regular apps (apps that appear in the Dock)
                guard runningApp.activationPolicy == .regular else {
                    continue
                }
  
                // Order window same app
                let currentIndex = boundsTracker[pid, default: 0]
                boundsTracker[pid] = currentIndex + 1
                
                // Construct the WindowItem
                windowItems.append(WindowItem(
                    id: window.windowID,
                    pid: pid,
                    appName: window.owningApplication?.applicationName ?? "",
                    title: title,
                    icon: await iconShared.icon(for: runningApp),
                    isWindowless: false,
                    diferentWorkspace: false,
                    sameBoundsIndex: currentIndex
                ))
            }
            
            return windowItems
            
        } catch {
            print("Error fetching windows: \(error.localizedDescription)")
            return []
        }
    }
}
