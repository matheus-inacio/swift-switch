import AppKit

@main
class AppDelegate: NSObject, NSApplicationDelegate {
    var settingsViewModel: SettingsViewModel?
    var appSwitcherViewModel: AppSwitcherViewModel?
    
    var windowCoordinator: WindowCoordinator?
    var menuBarManager: MenuBarManager?
    
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
    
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
        
        // 6. Show Settings if launched manually
        if !isLaunchedAtLogin() {
            coordinator.showSettingsWindow()
        }
    }
    

    
    @objc private func showSettings() {
        windowCoordinator?.showSettingsWindow()
    }
    
    private func setupObservers() {
        // Restart hotkey if user changes settings
        NotificationCenter.default.addObserver(forName: .shortcutChanged, object: nil, queue: .main) { _ in
            print("ℹ️ Shortcut changed notification received")
            HotkeyManager.shared.loadConfiguration()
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
    
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windowCoordinator?.showSettingsWindow()
        return true
    }
    
    private func isLaunchedAtLogin() -> Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == AEEventID(kAEOpenApplication) &&
               event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == DescType(keyAELaunchedAsLogInItem)
    }
}

// MARK: - HotkeyManager Delegate
extension AppDelegate: HotkeyManagerDelegate {
    
    func onTabPressed() {
        Task { @MainActor in
            guard let viewModel = appSwitcherViewModel else { return }
            viewModel.handleTab()
        }
    }
    
    func onShiftPressed() {
        Task { @MainActor in
            guard let viewModel = appSwitcherViewModel else { return }
            viewModel.handleShift()
        }
    }
    
    func onModifierReleased() {
        Task { @MainActor in
            guard let viewModel = appSwitcherViewModel else { return }
            viewModel.commitSelection()
        }
    }
}

#if !DEBUG
public func print(_ items: Any..., separator: String = " ", terminator: String = "\n") {
    // Print is disabled in Release builds to avoid exposing internal logic and slightly improve performance.
}
#endif
