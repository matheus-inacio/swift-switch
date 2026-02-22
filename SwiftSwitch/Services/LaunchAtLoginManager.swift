import Foundation
import ServiceManagement

@available(macOS 13.0, *)
class LaunchAtLoginManager {
    static let shared = LaunchAtLoginManager()
    
    private var mainAppService: SMAppService
    
    private init() {
        mainAppService = SMAppService.mainApp
    }
    
    var isEnabled: Bool {
        get {
            return mainAppService.status == .enabled
        }
        set {
            let isCurrentlyEnabled = mainAppService.status == .enabled
            guard newValue != isCurrentlyEnabled else { return }
            
            do {
                if newValue {
                    try mainAppService.register()
                } else {
                    try mainAppService.unregister()
                }
            } catch {
                print("Failed to \(newValue ? "enable" : "disable") launch at login: \(error.localizedDescription)")
            }
        }
    }
    
    func toggle() {
        isEnabled.toggle()
    }
}
