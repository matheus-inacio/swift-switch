//
//  SettingsViewModel.swift
//  SwiftSwitch
//
//  Created by Matheus - Trabalho  on 11/01/26.
//

import Foundation
import SwiftUI
import AppKit
import Combine

enum SettingsKey: String {
    case shortcutKeyCode = "shortcutKeyCode"
    case shortcutModifiers = "shortcutModifiers"
    case delayMilliseconds = "delayMilliseconds"
    case launchAtLogin = "launchAtLogin"
    case hideMenuBarIcon = "hideMenuBarIcon"
}

extension NSNotification.Name {
    static let shortcutChanged = NSNotification.Name("ShortcutChanged")
    static let delayChanged = NSNotification.Name("DelayChanged")
    static let launchAtLoginChanged = NSNotification.Name("LaunchAtLoginChanged")
    static let menuBarVisibilityChanged = NSNotification.Name("MenuBarVisibilityChanged")
}

class SettingsViewModel: ObservableObject {
    @Published var shortcutKeyCode: UInt16
    @Published var shortcutModifiers: NSEvent.ModifierFlags
    @Published var delayMilliseconds: Double
    @Published var launchAtLogin: Bool
    @Published var hideMenuBarIcon: Bool
    
    private let userDefaults = UserDefaults.standard
    
    // Default values
    private static let defaultShortcutKeyCode: UInt16 = 48 // Tab key
    private static let defaultShortcutModifiers: NSEvent.ModifierFlags = [.option]
    private static let defaultDelayMilliseconds: Double = 100.0
    private static let defaultLaunchAtLogin: Bool = false
    private static let defaultHideMenuBarIcon: Bool = false
    
    init() {
        let userDefaults = UserDefaults.standard
        
        shortcutKeyCode = {
            if let value = userDefaults.object(forKey: SettingsKey.shortcutKeyCode.rawValue) as? Int {
                return UInt16(value)
            }
            return Self.defaultShortcutKeyCode
        }()
        
        let shortcutModifiersRaw: Int = {
            if let value = userDefaults.object(forKey: SettingsKey.shortcutModifiers.rawValue) as? Int {
                return value
            }
            return Int(Self.defaultShortcutModifiers.rawValue)
        }()
        shortcutModifiers = NSEvent.ModifierFlags(rawValue: UInt(shortcutModifiersRaw))
        
        delayMilliseconds = {
            if let value = userDefaults.object(forKey: SettingsKey.delayMilliseconds.rawValue) as? Double {
                return value
            }
            return Self.defaultDelayMilliseconds
        }()
        
        launchAtLogin = {
            if let value = userDefaults.object(forKey: SettingsKey.launchAtLogin.rawValue) as? Bool {
                return value
            }
            return Self.defaultLaunchAtLogin
        }()
        
        hideMenuBarIcon = {
            if let value = userDefaults.object(forKey: SettingsKey.hideMenuBarIcon.rawValue) as? Bool {
                return value
            }
            return Self.defaultHideMenuBarIcon
        }()

        LaunchAtLoginManager.shared.isEnabled = launchAtLogin
    }
    
    func updateShortcut(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        shortcutKeyCode = keyCode
        shortcutModifiers = modifiers
        
        userDefaults.set(Int(keyCode), forKey: SettingsKey.shortcutKeyCode.rawValue)
        userDefaults.set(Int(modifiers.rawValue), forKey: SettingsKey.shortcutModifiers.rawValue)

        NotificationCenter.default.post(name: .shortcutChanged, object: nil)
    }
    
    func updateDelay(_ delay: Double) {
        delayMilliseconds = delay

        userDefaults.set(delay, forKey: SettingsKey.delayMilliseconds.rawValue)

        NotificationCenter.default.post(name: .delayChanged, object: nil)
    }
    
    func toggleLaunchAtLogin() {
        launchAtLogin.toggle()
        
        userDefaults.set(launchAtLogin, forKey: SettingsKey.launchAtLogin.rawValue)

        LaunchAtLoginManager.shared.isEnabled = launchAtLogin

        NotificationCenter.default.post(name: .launchAtLoginChanged, object: nil)
    }
    
    func toggleMenuBarVisibility() {
        hideMenuBarIcon.toggle()

        userDefaults.set(hideMenuBarIcon, forKey: SettingsKey.hideMenuBarIcon.rawValue)

        NotificationCenter.default.post(name: .menuBarVisibilityChanged, object: nil)
    }
}
