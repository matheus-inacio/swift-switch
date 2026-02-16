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
        
        setupMenuBar()
        setupObservers()
        updateMenuBarVisibility()
    }
    
    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        
        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "square.stack.3d.up", accessibilityDescription: "SwiftSwitch")
            button.action = #selector(menuBarButtonClicked)
            button.target = self
        }
        
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Show Switcher", action: #selector(showSwitcher), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Settings...", action: #selector(showSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Check Permissions", action: #selector(checkPermissions), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(quitApp), keyEquivalent: "q"))
        
        statusItem?.menu = menu
    }
    
    private func setupObservers() {
        NotificationCenter.default.addObserver(forName: .menuBarVisibilityChanged, object: nil, queue: .main) { [weak self] _ in
            self?.updateMenuBarVisibility()
        }
    }
    
    private func updateMenuBarVisibility() {
        statusItem?.isVisible = !(settingsViewModel.hideMenuBarIcon)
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
