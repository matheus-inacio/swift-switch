import Foundation
import AppKit

class AppSwitcherViewModel {
    var windows: [WindowItem] = [] {
        didSet { onWindowsChanged?(windows) }
    }
    var selectedIndex: Int = 0 {
        didSet { onSelectedIndexChanged?(selectedIndex) }
    }
    var isVisible: Bool = false {
        didSet { onVisibilityChanged?(isVisible) }
    }
    
    // Callbacks for View Controller
    var onWindowsChanged: (([WindowItem]) -> Void)?
    var onSelectedIndexChanged: ((Int) -> Void)?
    var onVisibilityChanged: ((Bool) -> Void)?
    
    private var isRefreshing: Bool = false
    private var pendingCommit: Bool = false
    private var pendingNavigationSteps: Int = 0
    
    private let windowService = WindowService.shared
    private let settingsViewModel: SettingsViewModel
    private var refreshTask: Task<Void, Never>?
    private var lastRefreshTime: Date?
    private let minimumRefreshInterval: TimeInterval = 0.1 // Throttle refreshes to max 10/sec
    
    init(settingsViewModel: SettingsViewModel) {
        self.settingsViewModel = settingsViewModel
    }
    
    @MainActor
    func showSwitcher() {
        // If already visible or currently refreshing data, don't do anything
        if isVisible || isRefreshing {
            return
        }
        
        isRefreshing = true
        pendingCommit = false
        pendingNavigationSteps = 1 // The first Tab press is implied by opening
        
        Task { @MainActor in
            await refreshApps()
            isRefreshing = false
            
            // If the user released Alt quickly while we were refreshing, commit now
            if pendingCommit {
                pendingCommit = false
                if !windows.isEmpty {
                    selectedIndex = (pendingNavigationSteps % windows.count + windows.count) % windows.count
                    activateSelected()
                }
                return
            }
            
            // Don't open the switcher if there are no windows to show
            guard !windows.isEmpty else { return }
            
            selectedIndex = (pendingNavigationSteps % windows.count + windows.count) % windows.count
            pendingNavigationSteps = 0
            
            isVisible = true
            onVisibilityChanged?(true)
        }
    }
    
    @MainActor
    func hideSwitcher() {
        pendingCommit = false
        if isVisible {
            isVisible = false
            
            // Delay ordering out the window to the next run loop cycle.
            // This prevents the NSVisualEffectView from canceling its XPC 
            // session mid-transaction when Modifier is released extremely fast.
            DispatchQueue.main.async { [weak self] in
                self?.onVisibilityChanged?(false)
            }
        }
    }
    
    @MainActor
    func refreshApps() async {
        // Throttle refreshes to prevent overwhelming the Accessibility API
        if let lastRefresh = lastRefreshTime,
           Date().timeIntervalSince(lastRefresh) < minimumRefreshInterval {
            return
        }
        
        lastRefreshTime = Date()
        
        refreshTask?.cancel()
        
        refreshTask = Task { @MainActor in
            let enumeratedWindows = await windowService.enumerateWindowsAndApps()
            
            guard !Task.isCancelled else { return }
            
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
        if isRefreshing {
            pendingNavigationSteps += 1
            return
        }
        guard !windows.isEmpty else { return }
        selectedIndex = (selectedIndex + 1) % windows.count
    }
    
    @MainActor
    func selectPrevious() {
        if isRefreshing {
            pendingNavigationSteps -= 1
            return
        }
        guard !windows.isEmpty else { return }
        selectedIndex = (selectedIndex - 1 + windows.count) % windows.count
    }
    
    @MainActor
    func handleTab() {
        if isVisible || isRefreshing {
            selectNext()
        } else {
            showSwitcher()
        }
    }
    
    @MainActor
    func handleShift() {
        if isVisible || isRefreshing {
            selectPrevious()
        }
    }
    
    @MainActor
    func activateSelected() {
        guard selectedIndex >= 0 && selectedIndex < windows.count else { return }
        
        let selectedItem = windows[selectedIndex]
        let service = windowService
        hideSwitcher()
        Task.detached {
            await service.activateWindow(selectedItem)
        }
    }
    
    @MainActor
    func commitSelection() {
        if isVisible {
            activateSelected()
        } else if isRefreshing {
            pendingCommit = true
        }
    }
    
    @MainActor
    func selectApp(at index: Int) {
        guard index >= 0 && index < windows.count else { return }
        selectedIndex = index
    }
    
    deinit {
        refreshTask?.cancel()
    }
}
