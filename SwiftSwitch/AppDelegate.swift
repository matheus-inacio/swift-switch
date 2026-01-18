import AppKit
import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate {
    var settingsViewModel: SettingsViewModel?
    var appSwitcherViewModel: AppSwitcherViewModel?

    var switcherWindow: AppSwitcherWindow?
    var settingsWindow: NSWindow?

    var statusItem: NSStatusItem?
    
    // Track permission requests to avoid spamming user
    private var hasShownPermissionAlert = false
    private var hasRequestedPermissions: Bool {
        get { UserDefaults.standard.bool(forKey: "SwiftSwitchHasRequestedPermissions") }
        set { UserDefaults.standard.set(newValue, forKey: "SwiftSwitchHasRequestedPermissions") }
    }
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Set activation policy to accessory so the app doesn't activate/dock icon when showing windows
        NSApp.setActivationPolicy(.accessory)
        
        let settings = SettingsViewModel()
        settingsViewModel = settings
        appSwitcherViewModel = AppSwitcherViewModel(settingsViewModel: settings)
        
        // 1. Request permissions if this is first launch
        // This shows the system prompt - we only do this once
        if !hasRequestedPermissions {
            hasRequestedPermissions = true
            print("🔐 First launch - requesting accessibility permissions")
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
            _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        }
        
        // 2. Setup Logic
        setupMenuBar()
        showSwitcherWindow() // Initialize the window (hidden)
        
        // 3. Start Hotkey Manager
        // Don't check permissions - just start monitoring
        // It will fail gracefully if permissions aren't granted
        HotkeyManager.shared.delegate = self
        HotkeyManager.shared.startMonitoring()
        
        updateMenuBarVisibility()
        
        // 4. Observers
        setupObservers()
    }
    
    private func setupObservers() {
        // Restart hotkey if user changes settings (though currently HotkeyManager uses constants)
        // If you make HotkeyManager configurable, call updateConfig() here.
        NotificationCenter.default.addObserver(forName: .shortcutChanged, object: nil, queue: .main) { _ in
            print("ℹ️ Shortcut changed notification received")
             // If HotkeyManager supports dynamic keys, update it here.
             // HotkeyManager.shared.updateConfiguration(...)
        }
        
        NotificationCenter.default.addObserver(forName: .menuBarVisibilityChanged, object: nil, queue: .main) { [weak self] _ in
            self?.updateMenuBarVisibility()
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
    
    // MARK: - Menu Bar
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
    
    private func updateMenuBarVisibility() {
        statusItem?.isVisible = !(settingsViewModel?.hideMenuBarIcon ?? false)
    }
    
    @objc private func menuBarButtonClicked() { /* Handled by menu */ }
    
    @objc private func quitApp() { NSApplication.shared.terminate(nil) }

    // MARK: - Windows
    @objc private func showSwitcher() {
        Task { @MainActor in
            appSwitcherViewModel?.showSwitcher()
            showSwitcherWindow()
        }
    }
    
    @objc func showSettings() {
        guard let settingsViewModel = settingsViewModel else { return }
        
        // Activate app so settings window gets focus
        NSApp.setActivationPolicy(.regular)
        
        if settingsWindow == nil {
            let hostingView = NSHostingView(rootView: SettingsView(viewModel: settingsViewModel))
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 500, height: 400),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.contentView = hostingView
            window.title = "SwiftSwitch Settings"
            window.center()
            window.isReleasedWhenClosed = false
            window.delegate = self
            settingsWindow = window
        }
        
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    
    @objc private func checkPermissions() {
        let working = AccessibilityManager.shared.hasAccessibilityPermissions
        let alert = NSAlert()
        alert.messageText = working ? "Permissions Working" : "Permissions Missing"
        alert.informativeText = working ? "The app has access to control windows." : "Please grant Accessibility permissions in System Settings."
        alert.runModal()
        
        if !working {
            AccessibilityManager.shared.showPermissionAlert()
        }
    }
    
    private func showSwitcherWindow() {
        // Create window if needed
        if switcherWindow == nil, let viewModel = appSwitcherViewModel {
            let contentView = AppSwitcherView(viewModel: viewModel)
            switcherWindow = AppSwitcherWindow(contentView: contentView)
            switcherWindow?.delegate = self
            
            // Wire up View Model callbacks
            viewModel.onVisibilityChanged = { [weak self] isVisible in
                DispatchQueue.main.async {
                    if isVisible {
                        // show() already handles positioning and orderFrontRegardless()
                        self?.switcherWindow?.show()
                    } else {
                        self?.switcherWindow?.hide()
                    }
                }
            }
            
            // Add local monitor for navigation keys (Arrows, Enter, Esc)
            // Note: Tab handling is now primarily done by HotkeyManager
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                return self?.handleLocalKeyDown(event)
            }
        }
    }
    
    // Handle Arrow keys, Enter, Escape when window is open
    private func handleLocalKeyDown(_ event: NSEvent) -> NSEvent? {
        guard let viewModel = appSwitcherViewModel, viewModel.isVisible else { return event }
        
        switch event.keyCode {
        case 125: // Down
            viewModel.selectNext()
            return nil
        case 126: // Up
            viewModel.selectPrevious()
            return nil
        case 36: // Return
            viewModel.activateSelected()
            return nil
        case 53: // Escape
            viewModel.hideSwitcher()
            return nil
        default:
            return event
        }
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
                viewModel.showSwitcher()
                showSwitcherWindow()
                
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

// MARK: - Window Delegate
extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window == settingsWindow {
            settingsWindow = nil
            NSApp.setActivationPolicy(.accessory)
        }
    }
    
    func windowDidResignKey(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window == switcherWindow {
            // Hide if we lose focus (e.g. user clicked elsewhere)
            appSwitcherViewModel?.hideSwitcher()
        }
    }
}
