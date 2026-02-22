import Foundation
import AppKit
import CoreGraphics

protocol HotkeyManagerDelegate: AnyObject {
    /// Called when Tab is pressed while holding the modifier (forward) or when Shift is pressed while holding the modifier (backward)
    /// - Parameter backward: true if modifier + Shift was pressed (backward), false if modifier + Tab was pressed (forward)
    func onSelectionChange(backward: Bool)
    
    /// Called when the Modifier (Option) is released
    func onSelectionCommit()
}

class HotkeyManager {
    static let shared = HotkeyManager()
    
    weak var delegate: HotkeyManagerDelegate?
    
    // CoreGraphics Variables
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    
    // Configuration
    // 48 is the hardware key code for "Tab"
    private let kTabKeyCode: Int64 = 48
    // The modifier to watch (Option/Alt by default)
    private var kTargetModifier: CGEventFlags = .maskAlternate
    
    // State tracking
    private var isMonitoring = false
    private var wasOptionHeld = false
    
    private init() {
        loadConfiguration()
    }
    
    func loadConfiguration() {
        let userDefaults = UserDefaults.standard
        if let value = userDefaults.object(forKey: "shortcutModifier") as? Int,
           let modifierKey = ModifierKey(rawValue: value) {
            kTargetModifier = modifierKey.cgEventFlag
        } else {
            kTargetModifier = ModifierKey.option.cgEventFlag
        }
        print("⚙️ [HotkeyManager] Configuration loaded. Target modifier: \(kTargetModifier.rawValue)")
    }
    
    /// Starts the Event Tap to intercept Modifier + Tab
    func startMonitoring() {
        guard !isMonitoring else { return }
        
        // We need to listen for KeyDown (to catch Tab) and FlagsChanged (to catch Option release)
        let eventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
        
        // Create the Event Tap
        // .headInsertEventTap places us at the start of the event chain (allowing us to block events)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(eventMask),
            callback: eventTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            print("❌ [HotkeyManager] Failed to create Event Tap. Permission denied?")
            print("👉 Please ensure the app has Accessibility Permissions in System Settings.")
            return
        }
        
        self.eventTap = tap
        
        // Add the tap to the RunLoop so it effectively runs in the background
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        self.runLoopSource = source
        
        // Enable the tap
        CGEvent.tapEnable(tap: tap, enable: true)
        
        isMonitoring = true
        print("✅ [HotkeyManager] Monitoring started via CGEventTap")
    }
    
    /// Stops monitoring and cleans up resources
    func stopMonitoring() {
        guard isMonitoring else { return }
        
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes)
            runLoopSource = nil
        }
        
        isMonitoring = false
        print("🛑 [HotkeyManager] Monitoring stopped")
    }
    
    // MARK: - Internal Handling
    
    /// This method is called from the C-Function callback
    fileprivate func handleEvent(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        
        // 1. Handle FlagsChanged (Detecting Option Release and Option + Shift)
        if type == .flagsChanged {
            let flags = event.flags
            let isOptionHeld = flags.contains(kTargetModifier)
            
            // Detect when Shift is pressed while Option is already held (backward navigation)
            // We only trigger when Option was already held and now Shift is also present
            if wasOptionHeld && isOptionHeld && flags.contains(.maskShift) {
                DispatchQueue.main.async {
                    self.delegate?.onSelectionChange(backward: true)
                }
            }
            
            // If the target modifier (Option) is NO LONGER in the flags, it was released.
            // Note: We check if the bitmask does NOT contain .maskAlternate
            if !isOptionHeld {
                // Reset state
                wasOptionHeld = false
                
                // Determine if we need to commit actions.
                // You might want to add a state check here (e.g., only commit if window is visible)
                // but usually calling the delegate is safe.
                
                DispatchQueue.main.async {
                    self.delegate?.onSelectionCommit()
                }
            } else {
                wasOptionHeld = true
            }
            
            // We never consume FlagsChanged events, we just observe them.
            // If we consumed them, other apps wouldn't know modifiers changed.
            return Unmanaged.passUnretained(event)
        }
        
        // 2. Handle KeyDown (Detecting Tab)
        if type == .keyDown {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let flags = event.flags
            
            // Check if it is Option + Tab (always forward navigation)
            if keyCode == kTabKeyCode && flags.contains(kTargetModifier) {
                
                DispatchQueue.main.async {
                    self.delegate?.onSelectionChange(backward: false)
                }
                
                // CRITICAL: Return nil to CONSUME the event.
                // This stops the event from reaching the focused application.
                return nil
            }
        }
        
        // Pass all other events through untouched
        return Unmanaged.passUnretained(event)
    }

    func restoreEventTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
            print("♻️ [HotkeyManager] Tap restored after timeout.")
        }
    }
    
    deinit {
        stopMonitoring()
    }
}

// MARK: - C Callback Function
// CoreGraphics requires a C-style function, not a Swift method.

private func eventTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    
    // 1. Safety check: Ensure we have our Swift object
    guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
    let manager = Unmanaged<HotkeyManager>.fromOpaque(refcon).takeUnretainedValue()
    
    // 2. Safety check: Reactivate if the system disabled us (e.g. due to slow response)
    if type == .tapDisabledByTimeout {
        print("⚠️ [HotkeyManager] Tap disabled by timeout. Re-enabling...")
        manager.restoreEventTap()
        return Unmanaged.passUnretained(event)
    }
    
    // 3. Delegate logic back to the class
    return manager.handleEvent(proxy: proxy, type: type, event: event)
}

// Extension to expose private properties securely if needed inside the class
private extension HotkeyManager {
    var exposedEventTap: CFMachPort? { return eventTap }
}
