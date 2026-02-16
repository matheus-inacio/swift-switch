import AppKit
import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate {
    var settingsViewModel: SettingsViewModel?
    var appSwitcherViewModel: AppSwitcherViewModel?
    
    var windowCoordinator: WindowCoordinator?
    var menuBarManager: MenuBarManager?
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Set activation policy to accessory so the app doesn't activate/dock icon when showing windows
        NSApp.setActivationPolicy(.accessory)
        
        // 1. Initialize View Models
        let settings = SettingsViewModel()
        settingsViewModel = settings
        let appSwitcher = AppSwitcherViewModel(settingsViewModel: settings)
        appSwitcherViewModel = appSwitcher
        
        // 2. Initialize Managers/Coordinators
        let coordinator = WindowCoordinator(appSwitcherViewModel: appSwitcher, settingsViewModel: settings)
        self.windowCoordinator = coordinator
        
        self.menuBarManager = MenuBarManager(settingsViewModel: settings, windowCoordinator: coordinator)
        
        // 3. Permissions
        PermissionService.shared.checkAndRequestPermissionsOnFirstLaunch()
        
        // 4. Start Hotkey Manager
        HotkeyManager.shared.delegate = self
        HotkeyManager.shared.startMonitoring()
        
        // 5. Observers
        setupObservers()
    }
    
    private func setupObservers() {
        // Restart hotkey if user changes settings (though currently HotkeyManager uses constants)
        NotificationCenter.default.addObserver(forName: .shortcutChanged, object: nil, queue: .main) { _ in
            print("ℹ️ Shortcut changed notification received")
             // If HotkeyManager supports dynamic keys, update it here.
             // HotkeyManager.shared.updateConfiguration(...)
        }
        
        // Observe permission changes to auto-start if user grants access
        NotificationCenter.default.addObserver(forName: NSNotification.Name("AccessibilityPermissionChanged"), object: nil, queue: .main) { _ in
            print("🔐 Permission changed notification received")
            // Invalidate the cache so next check will be fresh
            AccessibilityManager.shared.invalidateCache()
            // Try to start monitoring
            HotkeyManager.shared.startMonitoring()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        HotkeyManager.shared.stopMonitoring()
    }
    
    func applicationDidBecomeActive(_ notification: Notification) {
        // No need to do anything here - hotkey monitoring is already running
    }
}

// MARK: - HotkeyManager Delegate
extension AppDelegate: HotkeyManagerDelegate {
    
    // 1. Tab (or Shift+Tab) pressed while Option held
    func onSelectionChange(backward: Bool) {
        Task { @MainActor in
            guard let viewModel = appSwitcherViewModel else { return }
            
            if !viewModel.isVisible {
                // Initial press: Show window
                // This triggers the binding in WindowCoordinator to show the window
                viewModel.showSwitcher()
                
                // IMPORTANT: The first press usually selects the *second* app (Switch to previous)
                // If you want standard Alt-Tab behavior, you select Next immediately.
                viewModel.selectNext()
            } else {
                // Subsequent press: Navigate
                if backward {
                    viewModel.selectPrevious()
                } else {
                    viewModel.selectNext()
                }
            }
        }
    }
    
    // 2. Option Released
    func onSelectionCommit() {
        Task { @MainActor in
            guard let viewModel = appSwitcherViewModel, viewModel.isVisible else { return }
            print("✅ Option released - Activating selected app")
            viewModel.activateSelected()
        }
    }
}
