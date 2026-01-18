//
//  AppSwitcherViewModel.swift
//  SwiftSwitch
//
//  Created by Matheus - Trabalho  on 11/01/26.
//

import Foundation
import SwiftUI
import AppKit
import Combine

class AppSwitcherViewModel: ObservableObject {
    @Published var windows: [WindowItem] = []
    @Published var selectedIndex: Int = 0
    @Published var isVisible: Bool = false
    
    private let windowService = WindowService.shared
    private let settingsViewModel: SettingsViewModel
    private var delayTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var lastRefreshTime: Date?
    private let minimumRefreshInterval: TimeInterval = 0.1 // Throttle refreshes to max 10/sec
    var onVisibilityChanged: ((Bool) -> Void)?
    
    init(settingsViewModel: SettingsViewModel) {
        self.settingsViewModel = settingsViewModel
    }
    
    @MainActor
    func showSwitcher() {
        // If already visible, don't do anything (navigation is handled separately)
        if isVisible {
            return
        }
        
        // Cancel any existing delay
        delayTask?.cancel()
        
        let delay = settingsViewModel.delayMilliseconds / 1000.0
        
        // Start delay task
        delayTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            
            guard !Task.isCancelled else { return }
            
            await refreshApps()

            // Always select second item (index 1) since first is current app
            selectedIndex = windows.count > 1 ? 1 : 0
            isVisible = true
            onVisibilityChanged?(true)
        }
    }
    
    @MainActor
    func hideSwitcher() {
        delayTask?.cancel()
        if isVisible {
            isVisible = false
            onVisibilityChanged?(false)
        }
    }
    
    @MainActor
    func refreshApps() async {
        // Throttle refreshes to prevent overwhelming the Accessibility API
        if let lastRefresh = lastRefreshTime,
           Date().timeIntervalSince(lastRefresh) < minimumRefreshInterval {
            #if DEBUG
            print("⏱️ Skipping refresh - too soon after last refresh")
            #endif
            return
        }
        
        lastRefreshTime = Date()
        
        // Don't check permissions here - it causes too many AX API calls
        // Just try to enumerate and handle errors gracefully
        // The enumeration will fail gracefully if there are no permissions
        
        refreshTask?.cancel()
        
        refreshTask = Task { @MainActor in
            let enumeratedWindows = windowService.enumerateWindowsAndApps()
            
            guard !Task.isCancelled else { return }
            
            #if DEBUG
            if enumeratedWindows.isEmpty {
                print("⚠️ Refresh returned no windows")
            } else {
                print("✅ Refreshed apps - found \(enumeratedWindows.count) items")
            }
            #endif
            
            windows = enumeratedWindows
            
            // If we got an empty list, it might be a permission issue
            // Invalidate the permission cache so next app launch will check properly
            if enumeratedWindows.isEmpty {
                AccessibilityManager.shared.invalidateCache()
            }
        }
        
        await refreshTask?.value
    }
    
    @MainActor
    func selectNext() {
        guard !windows.isEmpty else { return }
        selectedIndex = (selectedIndex + 1) % windows.count
    }
    
    @MainActor
    func selectPrevious() {
        guard !windows.isEmpty else { return }
        selectedIndex = (selectedIndex - 1 + windows.count) % windows.count
    }
    
    @MainActor
    func activateSelected() {
        guard selectedIndex >= 0 && selectedIndex < windows.count else { return }
        
        let selectedItem = windows[selectedIndex]
        windowService.activateWindow(selectedItem)
        hideSwitcher()
    }
    
    @MainActor
    func selectApp(at index: Int) {
        guard index >= 0 && index < windows.count else { return }
        selectedIndex = index
    }
    
    deinit {
        delayTask?.cancel()
        refreshTask?.cancel()
    }
}
