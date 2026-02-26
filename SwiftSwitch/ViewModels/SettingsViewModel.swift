import Foundation
import AppKit

enum SettingsKey: String {
    case shortcutModifier = "shortcutModifier"
    case launchAtLogin = "launchAtLogin"
    case showMenuBarIcon = "showMenuBarIcon"
}

extension NSNotification.Name {
    static let shortcutChanged = NSNotification.Name("ShortcutChanged")
    static let launchAtLoginChanged = NSNotification.Name("LaunchAtLoginChanged")
    static let menuBarVisibilityChanged = NSNotification.Name("MenuBarVisibilityChanged")
}

enum ModifierKey: Int, CaseIterable, Identifiable {
    case option = 524288   // NSEvent.ModifierFlags.option.rawValue
    case command = 1048576 // NSEvent.ModifierFlags.command.rawValue
    case control = 262144  // NSEvent.ModifierFlags.control.rawValue
    
    var id: Int { self.rawValue }
    
    var name: String {
        switch self {
        case .option: return "Option (⌥)"
        case .command: return "Command (⌘)"
        case .control: return "Control (⌃)"
        }
    }
    
    var cgEventFlag: CGEventFlags {
        switch self {
        case .option: return .maskAlternate
        case .command: return .maskCommand
        case .control: return .maskControl
        }
    }
}

class SettingsViewModel {
    var shortcutModifier: ModifierKey
    var launchAtLogin: Bool
    var showMenuBarIcon: Bool
    
    private let userDefaults = UserDefaults.standard
    
    // Default values
    private static let defaultShortcutModifier: ModifierKey = .option
    private static let defaultLaunchAtLogin: Bool = false
    private static let defaultShowMenuBarIcon: Bool = true
    
    init() {
        let userDefaults = UserDefaults.standard
        
        shortcutModifier = {
            if let value = userDefaults.object(forKey: SettingsKey.shortcutModifier.rawValue) as? Int,
               let modifier = ModifierKey(rawValue: value) {
                return modifier
            }
            return Self.defaultShortcutModifier
        }()
        
        launchAtLogin = {
            if let value = userDefaults.object(forKey: SettingsKey.launchAtLogin.rawValue) as? Bool {
                return value
            }
            return Self.defaultLaunchAtLogin
        }()
        
        showMenuBarIcon = {
            if let value = userDefaults.object(forKey: SettingsKey.showMenuBarIcon.rawValue) as? Bool {
                return value
            }
            return Self.defaultShowMenuBarIcon
        }()

        LaunchAtLoginManager.shared.isEnabled = launchAtLogin
    }
    
    func updateShortcutModifier(_ modifier: ModifierKey) {
        shortcutModifier = modifier
        userDefaults.set(modifier.rawValue, forKey: SettingsKey.shortcutModifier.rawValue)
        NotificationCenter.default.post(name: .shortcutChanged, object: nil)
    }
    
    func toggleLaunchAtLogin() {
        launchAtLogin.toggle()
        userDefaults.set(launchAtLogin, forKey: SettingsKey.launchAtLogin.rawValue)
        LaunchAtLoginManager.shared.isEnabled = launchAtLogin
        NotificationCenter.default.post(name: .launchAtLoginChanged, object: nil)
    }
    
    func toggleMenuBarVisibility() {
        showMenuBarIcon.toggle()
        userDefaults.set(showMenuBarIcon, forKey: SettingsKey.showMenuBarIcon.rawValue)
        NotificationCenter.default.post(name: .menuBarVisibilityChanged, object: nil)
    }
}
