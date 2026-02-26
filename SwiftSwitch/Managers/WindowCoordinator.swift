import Foundation
import AppKit

class WindowCoordinator: NSObject {
    var switcherWindow: AppSwitcherWindow?
    var settingsWindow: NSWindow?
    
    let appSwitcherViewModel: AppSwitcherViewModel
    let settingsViewModel: SettingsViewModel
    
    init(appSwitcherViewModel: AppSwitcherViewModel, settingsViewModel: SettingsViewModel) {
        self.appSwitcherViewModel = appSwitcherViewModel
        self.settingsViewModel = settingsViewModel
        super.init()
        
        setupBindings()
    }
    
    private func setupBindings() {
        // Wire up View Model visibility changes to window actions
        appSwitcherViewModel.onVisibilityChanged = { [weak self] isVisible in
            if isVisible {
                self?.showSwitcherWindow()
            } else {
                self?.hideSwitcherWindow()
            }
        }
    }
    
    func showSwitcherWindow() {
        // Create window if needed
        if switcherWindow == nil {
            switcherWindow = AppSwitcherWindow(viewModel: appSwitcherViewModel)
            switcherWindow?.delegate = self
            
            // Add local monitor for navigation keys (Arrows, Enter, Esc)
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                return self?.handleLocalKeyDown(event)
            }
        }
        
        // Cancel any pending show request using RunLoop
        NSObject.cancelPreviousPerformRequests(
            withTarget: self, 
            selector: #selector(presentSwitcherWindow),
            object: nil)
        
        // Add a small delay using the RunLoop - Absolute lowest memory footprint 
        // (0 closure allocations, 0 task allocations)
        self.perform(
            #selector(presentSwitcherWindow),
            with: nil,
            afterDelay: 0.08)
    }
    
    @objc private func presentSwitcherWindow() {
        switcherWindow?.show()
    }
    
    func hideSwitcherWindow() {
        NSObject.cancelPreviousPerformRequests(
            withTarget: self,
            selector: #selector(presentSwitcherWindow),
            object: nil)
        switcherWindow?.hide()
    }
    
    func showSettingsWindow() {
        // Activate app so settings window gets focus
        NSApp.setActivationPolicy(.regular)
        
        if settingsWindow == nil {
            let settingsVC = SettingsViewController(viewModel: settingsViewModel)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 500, height: 400),
                styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.contentViewController = settingsVC
            window.title = "SwiftSwitch Settings"
            window.titlebarAppearsTransparent = true
            window.center()
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            window.delegate = self
            settingsWindow = window
        }
        
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    
    // Handle Arrow keys, Enter, Escape when window is open
    private func handleLocalKeyDown(_ event: NSEvent) -> NSEvent? {
        guard appSwitcherViewModel.isVisible else { return event }
        
        switch event.keyCode {
        case 125: // Down
            appSwitcherViewModel.selectNext()
            return nil
        case 126: // Up
            appSwitcherViewModel.selectPrevious()
            return nil
        case 36: // Return
            appSwitcherViewModel.activateSelected()
            return nil
        case 53: // Escape
            appSwitcherViewModel.hideSwitcher()
            return nil
        default:
            return event
        }
    }
}

// MARK: - Window Delegate
extension WindowCoordinator: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window == settingsWindow {
            settingsWindow = nil
            // Verify if we should hide dock icon again if specifically wanted
            // For now, mirroring original behavior:
            NSApp.setActivationPolicy(.accessory)
        }
    }
    
    func windowDidResignKey(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window == switcherWindow {
            // Hide if we lose focus (e.g. user clicked elsewhere)
            appSwitcherViewModel.hideSwitcher()
        }
    }
}
