//
//  AccessibilityManager.swift
//  SwiftSwitch
//
//  Created by Matheus - Trabalho  on 11/01/26.
//

import Foundation
import AppKit
import ApplicationServices

class AccessibilityManager {
    static let shared = AccessibilityManager()
    
    private var cachedPermissionCheck: (result: Bool, timestamp: Date)?
    private let cacheValiditySeconds: TimeInterval = 30.0 // Long cache - only check occasionally
    private var lastSuccessfulCheck: Date? // Track when we last had successful permissions
    private var consecutiveFailures: Int = 0 // Track consecutive failures
    private let maxConsecutiveFailures = 2 // After this many failures, don't trust recent success
    
    private init() {}
    
    /// Check if the app has accessibility permissions
    /// Uses functional check - actually tests if accessibility APIs work
    /// This is more reliable in debug mode where code signing changes each build
    var hasAccessibilityPermissions: Bool {
        // Check cache first - use cached result if it's recent
        if let cached = cachedPermissionCheck,
           Date().timeIntervalSince(cached.timestamp) < cacheValiditySeconds {
            return cached.result
        }
        
        // If we had a recent successful check, assume permissions are still OK
        // Don't keep hammering the AX API - it can cause rate limiting
        if let lastSuccess = lastSuccessfulCheck,
           Date().timeIntervalSince(lastSuccess) < 60.0 {  // Trust for 60 seconds
            #if DEBUG
            print("✅ Using cached permission success (last success \(Int(Date().timeIntervalSince(lastSuccess)))s ago)")
            #endif
            cachedPermissionCheck = (true, Date())
            return true
        }
        
        #if DEBUG
        print("🔍 Performing actual permission check...")
        #endif
        
        // Actually test if we can use accessibility APIs (functional check)
        let systemWide = AXUIElementCreateSystemWide()
        
        // Only do ONE check instead of three to minimize API calls
        var focusedUIElement: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedUIElement)
        
        let hasPermissions = (result == .success)
        
        // Track consecutive failures
        if hasPermissions {
            lastSuccessfulCheck = Date()
            consecutiveFailures = 0
            #if DEBUG
            print("✅ Permission check succeeded")
            #endif
        } else {
            consecutiveFailures += 1
            #if DEBUG
            print("⚠️ Permission check failed: error \(result.rawValue) (attempt \(consecutiveFailures))")
            #endif
        }
        
        // Cache the result
        cachedPermissionCheck = (hasPermissions, Date())
        
        return hasPermissions
    }
    
    /// Force a permission re-check (call this if you get AX errors during actual operations)
    func invalidateCache() {
        cachedPermissionCheck = nil
        consecutiveFailures = 0
    }
    
    /// Request accessibility permissions by showing a system prompt
    /// Returns true if permissions are granted, false otherwise
    func requestAccessibilityPermissions() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }
    
    /// Open System Settings to the Accessibility pane
    func openAccessibilitySettings() {
        // This URL scheme works for both System Preferences (macOS 12) and System Settings (macOS 13+)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
    
    /// Show an alert dialog explaining why accessibility permissions are needed
    func showPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = "Accessibility Permission Required"
        
        #if DEBUG
        alert.informativeText = """
        SwiftSwitch needs accessibility permissions to work properly.
        
        These permissions allow the app to:
        • Monitor global keyboard shortcuts
        • Access window information for app switching
        • Control other applications
        
        IMPORTANT FOR DEBUG MODE:
        • Make sure the app is properly code-signed (even in debug)
        • Launch the app at least once from Xcode
        • The app should appear in System Settings > Privacy & Security > Accessibility
        • If it doesn't appear, try rebuilding and relaunching
        
        Please grant accessibility permissions in System Settings.
        """
        #else
        alert.informativeText = """
        SwiftSwitch needs accessibility permissions to work properly.
        
        These permissions allow the app to:
        • Monitor global keyboard shortcuts
        • Access window information for app switching
        • Control other applications
        
        Please grant accessibility permissions in System Settings.
        """
        #endif
        
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        
        let response = alert.runModal()
        
        if response == .alertFirstButtonReturn {
            openAccessibilitySettings()
        }
    }
    
    /// Check permissions and show alert if needed
    /// Returns true if permissions are granted, false otherwise
    func checkAndRequestPermissions() -> Bool {
        if hasAccessibilityPermissions {
            return true
        }
        
        // Try to request permissions (this will show system prompt)
        if requestAccessibilityPermissions() {
            return true
        }
        
        // If still not granted, show our custom alert
        DispatchQueue.main.async {
            self.showPermissionAlert()
        }
        
        return false
    }
}
