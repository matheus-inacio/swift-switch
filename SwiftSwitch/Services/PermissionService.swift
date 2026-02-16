import Foundation
import ApplicationServices
import AppKit

class PermissionService {
    static let shared = PermissionService()
    
    // Track permission requests to avoid spamming user
    private var hasRequestedPermissions: Bool {
        get { UserDefaults.standard.bool(forKey: "SwiftSwitchHasRequestedPermissions") }
        set { UserDefaults.standard.set(newValue, forKey: "SwiftSwitchHasRequestedPermissions") }
    }
    
    func checkAndRequestPermissionsOnFirstLaunch() {
        // This shows the system prompt - we only do this once
        if !hasRequestedPermissions {
            hasRequestedPermissions = true
            print("🔐 First launch - requesting accessibility permissions")
            
            // Use AccessibilityManager or call directly if simple
            // Using AccessibilityManager for consistency
            _ = AccessibilityManager.shared.requestAccessibilityPermissions()
        }
    }
    
    func checkPermissionsAndShowAlert() {
        let working = AccessibilityManager.shared.hasAccessibilityPermissions
        let alert = NSAlert()
        alert.messageText = working ? "Permissions Working" : "Permissions Missing"
        alert.informativeText = working ? "The app has access to control windows." : "Please grant Accessibility permissions in System Settings."
        alert.runModal()
        
        if !working {
            AccessibilityManager.shared.showPermissionAlert()
        }
    }
}
