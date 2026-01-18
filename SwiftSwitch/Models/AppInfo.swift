//
//  AppInfo.swift
//  SwiftSwitch
//
//  Created by Matheus - Trabalho  on 11/01/26.
//

import Foundation
import AppKit

struct AppInfo: Identifiable, Equatable {
    let bundleIdentifier: String
    let name: String
    let processIdentifier: pid_t
    var windows: [WindowInfo]
    var icon: NSImage?
    
    var id: String {
        bundleIdentifier
    }
    
    var hasWindows: Bool {
        !windows.isEmpty
    }
    
    var displayName: String {
        if let window = windows.first, !window.title.isEmpty {
            return window.title
        }
        return name
    }
    
    static func == (lhs: AppInfo, rhs: AppInfo) -> Bool {
        lhs.bundleIdentifier == rhs.bundleIdentifier
    }
}
