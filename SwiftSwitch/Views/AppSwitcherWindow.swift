import AppKit

class AppSwitcherWindow: NSWindow {
    
    init(viewModel: AppSwitcherViewModel) {
        // Calculate width based on primary display (50% with max limit)
        let width = AppSwitcherWindow.calculateSwitcherWidth()
        // Initial size, will adjust based on content
        let initialRect = NSRect(x: 0, y: 0, width: width, height: 200)
        
        super.init(
            contentRect: initialRect,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        
        self.contentViewController = AppSwitcherViewController(viewModel: viewModel)
        
        self.isOpaque = false
        self.backgroundColor = .clear
        // Use popUpMenu level to float above everything without activating app
        self.level = .popUpMenu
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.ignoresMouseEvents = false
        self.hasShadow = true
        self.isMovableByWindowBackground = false
        self.isRestorable = false
        
        // Disable macOS window open/close animations so it is instant
        self.animationBehavior = .none
        DispatchQueue.main.async { [weak self] in
            self?.centerOnScreen()
        }
    }
    
    func centerOnScreen() {
        // Always use the primary monitor (the one with the menu bar)
        let primaryScreen = getPrimaryScreen()
        let screenRect = primaryScreen.visibleFrame
        
        // Get the current window frame
        let windowFrame = self.frame
        
        // Center the window on the primary screen
        // macOS uses bottom-left origin, so we calculate from screenRect.origin
        let x = screenRect.origin.x + (screenRect.width - windowFrame.width) / 2
        let y = screenRect.origin.y + (screenRect.height - windowFrame.height) / 2
        
        self.setFrameOrigin(NSPoint(x: x, y: y))
    }
    
    private func getPrimaryScreen() -> NSScreen {
        // The primary screen is the one that contains the menu bar
        let screens = NSScreen.screens
        
        if let primaryScreen = screens.first {
            return primaryScreen
        }
        
        return NSScreen.main!
    }
    
    static func calculateSwitcherWidth() -> CGFloat {
        let screens = NSScreen.screens
        let primaryScreen = screens.first ?? NSScreen.main ?? NSScreen()
        let screenWidth = primaryScreen.visibleFrame.width
        
        // Calculate 50% of primary display width
        let calculatedWidth = screenWidth * 0.5
        
        // Hard limit to prevent it from getting too wide on ultrawide monitors
        let maxWidth: CGFloat = 600
        
        // Return the smaller of calculated width or max width
        return min(calculatedWidth, maxWidth)
    }
    
    func updateSizeAndCenter() {
        if let vc = self.contentViewController as? AppSwitcherViewController {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.0
                context.allowsImplicitAnimation = false
                
                let contentSize = vc.calculateDesiredSize()
                var frame = self.frame
                // Only update height and keep x constant
                frame.size = contentSize
                self.setFrame(frame, display: true)
                self.centerOnScreen()
            }
        }
    }
    
    func show() {
        if let effectView = self.contentView as? NSVisualEffectView {
            effectView.state = .active
        }
        self.updateSizeAndCenter()
        self.orderFrontRegardless()
    }
    
    func hide(completion: (() -> Void)? = nil) {
        if let effectView = self.contentView as? NSVisualEffectView {
            effectView.state = .inactive
        }
        orderOut(nil)
        completion?()
    }
    
    override var canBecomeKey: Bool {
        return true
    }
    
    override var canBecomeMain: Bool {
        return false
    }
    
    override func makeKey() {
        orderFrontRegardless()
    }
    
    override func makeKeyAndOrderFront(_ sender: Any?) {
        orderFrontRegardless()
    }
}
