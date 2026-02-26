import Foundation
import AppKit

class MenuBarManager: NSObject {
    private var statusItem: NSStatusItem?
    private let settingsViewModel: SettingsViewModel
    private let windowCoordinator: WindowCoordinator
    
    init(settingsViewModel: SettingsViewModel, windowCoordinator: WindowCoordinator) {
        self.settingsViewModel = settingsViewModel
        self.windowCoordinator = windowCoordinator
        super.init()
        
        setupObservers()
        updateMenuBarVisibility()
    }
    
    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        
        if let button = statusItem?.button {
            let image = NSImage(named: "menubar-icon-outline")
            image?.size = NSSize(width: 18, height: 18)
            image?.isTemplate = true
            button.image = image
            button.action = #selector(menuBarButtonClicked)
            button.target = self
        }
        
        let menu = NSMenu()
        
        let showSwitcherItem = NSMenuItem(title: "Show Switcher", action: #selector(showSwitcher), keyEquivalent: "")
        showSwitcherItem.target = self
        menu.addItem(showSwitcherItem)
        
        menu.addItem(NSMenuItem.separator())
        
        let settingsItem = NSMenuItem(title: "Settings...", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        
        menu.addItem(NSMenuItem.separator())
        
        let permissionsItem = NSMenuItem(title: "Check Permissions", action: #selector(checkPermissions), keyEquivalent: "")
        permissionsItem.target = self
        menu.addItem(permissionsItem)
        
        menu.addItem(NSMenuItem.separator())
        
        let quitItem = NSMenuItem(title: "Quit", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        
        statusItem?.menu = menu
    }
    
    private func setupObservers() {
        NotificationCenter.default.addObserver(forName: .menuBarVisibilityChanged, object: nil, queue: .main) { [weak self] _ in
            self?.updateMenuBarVisibility()
        }
    }
    
    private func updateMenuBarVisibility() {
        if !settingsViewModel.showMenuBarIcon {
            statusItem?.isVisible = false
        } else {
            if statusItem == nil {
                setupMenuBar()
            }
            statusItem?.isVisible = true
        }
    }
    
    @objc private func menuBarButtonClicked() { /* Handled by menu */ }
    
    @objc private func showSwitcher() {
        Task { @MainActor in
            windowCoordinator.appSwitcherViewModel.showSwitcher()
            // windowCoordinator.showSwitcherWindow() // View model change triggers binding in coordinator
        }
    }
    
    @objc private func showSettings() {
        windowCoordinator.showSettingsWindow()
    }
    
    @objc private func checkPermissions() {
        PermissionService.shared.checkPermissionsAndShowAlert()
    }
    
    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }
}
