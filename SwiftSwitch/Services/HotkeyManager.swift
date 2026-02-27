import Foundation
import CoreGraphics

protocol HotkeyManagerDelegate: AnyObject {
    /// Called when Modifier + Tab is pressed
    func onTabPressed()
    
    /// Called when Shift is pressed while Modifier is held
    func onShiftPressed()
    
    /// Called when the Modifier is released
    func onModifierReleased()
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
    private var wasModifierHeld = false
    private var wasShiftHeld = false
    
    private var shiftRepeatTimer: Timer?
    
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
        
        // 1. Handle FlagsChanged (Detecting Option Release and Shift Press)
        if type == .flagsChanged {
            let flags = event.flags
            let isModifierHeld = flags.contains(kTargetModifier)
            let isShiftHeld = flags.contains(.maskShift)
            
            // Detect Modifier release
            if !isModifierHeld && wasModifierHeld {
                wasModifierHeld = false
                wasShiftHeld = isShiftHeld
                
                DispatchQueue.main.async {
                    self.stopShiftRepeat()
                    self.delegate?.onModifierReleased()
                }
                return Unmanaged.passUnretained(event)
            }
            
            // Detect Shift press while Modifier is held
            if isModifierHeld {
                if isShiftHeld && !wasShiftHeld {
                    DispatchQueue.main.async {
                        self.delegate?.onShiftPressed()
                        self.startShiftRepeat()
                    }
                } else if !isShiftHeld && wasShiftHeld {
                    DispatchQueue.main.async {
                        self.stopShiftRepeat()
                    }
                }
            }
            
            wasModifierHeld = isModifierHeld
            wasShiftHeld = isShiftHeld
            
            // Never consume FlagsChanged
            return Unmanaged.passUnretained(event)
        }
        
        // 2. Handle KeyDown (Detecting Tab)
        if type == .keyDown {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let flags = event.flags
            
            // Check if it is Modifier + Tab
            if keyCode == kTabKeyCode && flags.contains(kTargetModifier) {
                
                // If Shift is also held, swallow the event completely
                if flags.contains(.maskShift) {
                    return nil
                }
                
                DispatchQueue.main.async {
                    self.delegate?.onTabPressed()
                }
                
                // Consume the event
                return nil
            }
        }
        
        // Pass all other events through
        return Unmanaged.passUnretained(event)
    }

    func restoreEventTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
            print("♻️ [HotkeyManager] Tap restored after timeout.")
        }
    }
    
    private func startShiftRepeat() {
        stopShiftRepeat()
        // Mimic standard OS key repeat: Initial delay of ~0.4s, then repeat every ~0.08s
        shiftRepeatTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.delegate?.onShiftPressed()
            self.shiftRepeatTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                self?.delegate?.onShiftPressed()
            }
        }
    }
    
    private func stopShiftRepeat() {
        shiftRepeatTimer?.invalidate()
        shiftRepeatTimer = nil
    }
    
    deinit {
        stopShiftRepeat()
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
