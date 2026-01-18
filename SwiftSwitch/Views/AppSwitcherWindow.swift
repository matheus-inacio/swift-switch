//
//  AppSwitcherWindow.swift
//  SwiftSwitch
//
//  Created by Matheus - Trabalho  on 11/01/26.
//

import SwiftUI
import AppKit

class AppSwitcherWindow: NSWindow {
    private var hostingView: NSHostingView<AnyView>?
    
    init(contentView: some View) {
        let hostingView = NSHostingView(rootView: AnyView(contentView))
        // Calculate width based on primary display (50% with max limit)
        let width = AppSwitcherWindow.calculateSwitcherWidth()
        // Initial size, will adjust based on content
        hostingView.frame = NSRect(x: 0, y: 0, width: width, height: 200)
        
        super.init(
            contentRect: hostingView.frame,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        
        self.hostingView = hostingView
        self.contentView = hostingView
        
        // Configure the hosting view's layer for rounded corners
        hostingView.wantsLayer = true
        hostingView.layer?.cornerRadius = 12
        hostingView.layer?.masksToBounds = true
        
        self.isOpaque = false
        self.backgroundColor = .clear
        // Use popUpMenu level to float above everything without activating app
        self.level = .popUpMenu
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.ignoresMouseEvents = false
        self.hasShadow = true
        self.isMovableByWindowBackground = false
        self.alphaValue = 0.0
        
        // Center on primary screen - defer to avoid layout recursion
        DispatchQueue.main.async { [weak self] in
            self?.centerOnScreen()
        }
    }
    
    func centerOnScreen() {
        // Always use the primary monitor (the one with the menu bar)
        let primaryScreen = getPrimaryScreen()
        let screenRect = primaryScreen.visibleFrame
        
        // Get the current window frame
        var windowFrame = self.frame
        
        // If window size is invalid, use content view size
        if windowFrame.width <= 0 || windowFrame.height <= 0,
           let contentView = self.contentView {
            let contentSize = contentView.frame.size
            if contentSize.width > 0 && contentSize.height > 0 {
                windowFrame.size = contentSize
            }
        }
        
        // Center the window on the primary screen
        // macOS uses bottom-left origin, so we calculate from screenRect.origin
        let x = screenRect.origin.x + (screenRect.width - windowFrame.width) / 2
        let y = screenRect.origin.y + (screenRect.height - windowFrame.height) / 2
        
        self.setFrameOrigin(NSPoint(x: x, y: y))
    }
    
    private func getPrimaryScreen() -> NSScreen {
        // The primary screen is the one that contains the menu bar
        // In macOS, the primary screen is typically the first screen in the array
        // which has the menu bar and is usually at the origin (0,0)
        let screens = NSScreen.screens
        
        // The primary screen is the first screen (menu bar screen)
        // This is more reliable than NSScreen.main which can change based on key window
        if let primaryScreen = screens.first {
            return primaryScreen
        }
        
        // Fallback to main screen if screens array is empty (shouldn't happen in practice)
        return NSScreen.main!
    }
    
    private static func calculateSwitcherWidth() -> CGFloat {
        // Get primary screen (the one with the menu bar)
        let screens = NSScreen.screens
        let primaryScreen = screens.first ?? NSScreen.main ?? NSScreen()
        let screenWidth = primaryScreen.visibleFrame.width
        
        // Calculate 50% of primary display width
        let calculatedWidth = screenWidth * 0.5
        
        // Hard limit to prevent it from getting too wide on ultrawide monitors
        let maxWidth: CGFloat = 800
        
        // Return the smaller of calculated width or max width
        return min(calculatedWidth, maxWidth)
    }
    
    func show() {
        // Order window (invisible) to trigger layout, then center and show
        self.alphaValue = 0.0
        self.orderFrontRegardless()
        
        // In next run loop, window will have laid out, so we can center it properly
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            
            // Update window size based on content
            if let contentView = self.contentView {
                let contentSize = contentView.fittingSize
                if contentSize.width > 0 && contentSize.height > 0 {
                    var frame = self.frame
                    frame.size = contentSize
                    self.setFrame(frame, display: false)
                }
                
                // Ensure the hosting view's layer is properly configured
                if let hostingView = self.hostingView {
                    hostingView.wantsLayer = true
                    hostingView.layer?.cornerRadius = 12
                    hostingView.layer?.masksToBounds = true
                }
            }
            
            self.centerOnScreen()
            self.alphaValue = 1.0
        }
    }
    
    func hide(completion: (() -> Void)? = nil) {
        // Hide instantly without animation
        alphaValue = 0.0
        orderOut(nil)
        completion?()
    }
    
    override var canBecomeKey: Bool {
        return true
    }
    
    override var canBecomeMain: Bool {
        return false
    }
    
    // Prevent the app from becoming active when this window becomes key
    override func makeKey() {
        // Order front but don't activate the app
        // We use global event monitoring for keyboard input, so we don't need the window to be key
        orderFrontRegardless()
    }
    
    // Override to prevent app activation when window is ordered front
    override func makeKeyAndOrderFront(_ sender: Any?) {
        // Use orderFrontRegardless instead to avoid activating the app
        orderFrontRegardless()
    }
}
